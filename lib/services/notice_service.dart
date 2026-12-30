import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import 'language_service.dart';
import '../config/supabase_config.dart';

typedef NoticeMap = Map<String, dynamic>;

/// Types de notification, dans l'ordre des réglages.
const noticeKinds = {
  'messages': 'Messages privés',
  'groups': 'Groupes, classes et réunions',
  'courses': 'Cours et documents',
  'homework': 'Devoirs et corrections',
  'bells': 'Début, récréation et fin des cours',
  'school': 'Absences, bulletins et annonces',
  'agenda': 'Agenda',
  'fees': 'Frais scolaires',
  'requests': 'Demandes et validations',
  'calls': 'Appels manqués',
};

class LocalNotice {
  const LocalNotice({
    required this.key,
    required this.stamp,
    required this.kind,
    required this.title,
    required this.body,
    required this.target,
    this.at,
  });
  final String key, stamp, kind, title, body;
  final NoticeMap target;
  final DateTime? at;

  int get id => noticeId(key);
  String get payload => jsonEncode(target);
}

/// Numéro stable : le même sujet remplace sa notification, même après un redémarrage.
int noticeId(String key) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(key)) {
    hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// Ce qu'il faut afficher maintenant. [shown] se souvient de ce qui l'a déjà été.
List<LocalNotice> noticesToShow(
  NoticeMap feed,
  Map<String, String> shown, {
  String? openChat,
}) {
  final result = <LocalNotice>[];
  void add(LocalNotice notice, {bool silent = false}) {
    if (shown[notice.key] == notice.stamp) return;
    shown[notice.key] = notice.stamp;
    if (!silent) result.add(notice);
  }

  for (final raw in (feed['chats'] as List?) ?? const []) {
    final chat = Map<String, dynamic>.from(raw as Map);
    final key = chat['key'].toString();
    final count = (chat['count'] as num?)?.toInt() ?? 1;
    final classroom = key.startsWith('class:');
    add(
      LocalNotice(
        key: key,
        stamp: chat['last_at'].toString(),
        kind: chat['group'] == true ? 'groups' : 'messages',
        title: count > 1
            ? '${chat['title']} · $count messages'
            : chat['title'].toString(),
        body: chat['body'].toString(),
        target: {
          'page': classroom ? 'class' : 'chat',
          'conversation': chat['conversation'],
          'group': chat['group'] == true,
          'title': chat['title'],
          if (classroom) 'school': chat['school'],
          if (chat['group'] != true) 'person': chat['sender'],
        },
      ),
      silent: key == openChat,
    );
  }
  for (final raw in (feed['notices'] as List?) ?? const []) {
    final notice = Map<String, dynamic>.from(raw as Map);
    add(
      LocalNotice(
        key: 'notice:${notice['id']}',
        stamp: '1',
        kind: notice['kind'].toString(),
        title: notice['title'].toString(),
        body: notice['body'].toString(),
        target: Map<String, dynamic>.from((notice['target'] as Map?) ?? {}),
      ),
    );
  }
  while (shown.length > 300) {
    shown.remove(shown.keys.first);
  }
  return result;
}

List<LocalNotice> remindersOf(NoticeMap feed, DateTime now) => [
  for (final raw in (feed['reminders'] as List?) ?? const [])
    if (DateTime.tryParse((raw as Map)['at'].toString()) case final at?
        when at.isAfter(now))
      LocalNotice(
        key: 'rappel:${raw['key']}',
        stamp: '${at.toUtc().toIso8601String()}|${raw['title']}|${raw['body']}',
        kind: raw['kind'].toString(),
        title: raw['title'].toString(),
        body: raw['body'].toString(),
        target: Map<String, dynamic>.from((raw['target'] as Map?) ?? {}),
        at: at,
      ),
];

/// Appels qui sonnent encore.
List<({String id, String title, bool group, bool? video, Duration left})>
callsOf(NoticeMap feed) => [
  for (final raw in (feed['calls'] as List?) ?? const [])
    if (raw is Map && ((raw['left'] as num?) ?? 0) > 0)
      (
        id: raw['id'].toString(),
        title: raw['title'].toString(),
        group: raw['group'] == true,
        // Null : le serveur ne le dit pas.
        video: raw['video'] as bool?,
        left: Duration(seconds: (raw['left'] as num).ceil()),
      ),
];

/// Réveil par Firebase, application fermée. Le message ne contient aucun texte.
@pragma('vm:entry-point')
Future<void> pushBackground(RemoteMessage message) async {
  try {
    await NoticeService.sync();
  } catch (_) {
    // La vérification régulière prendra le relais.
  }
}

/// Point d'entrée d'Android quand l'application est fermée.
@pragma('vm:entry-point')
void noticeBackground() {
  Workmanager().executeTask((task, data) async {
    try {
      await NoticeService.sync();
    } catch (_) {
      // Prochain essai dans un quart d'heure.
    }
    return true;
  });
}

/// Notifications de l'appareil. L'appareil demande au serveur ce qui est nouveau
/// avec un jeton à lui : la session de la personne n'est jamais touchée en arrière-plan.
abstract final class NoticeService {
  static final unread = ValueNotifier<int>(0);

  /// Notification touchée par la personne, à ouvrir dans l'application.
  static final opened = ValueNotifier<NoticeMap?>(null);

  /// Appel déjà accepté sur l'écran verrouillé : COLOMBE répond sans redemander.
  static final answer = ValueNotifier<String?>(null);

  /// Discussion affichée en ce moment, par exemple « chat:… ».
  static String? openChat;

  static const _tokenKey = 'notice_token', _userKey = 'notice_user';
  static const _seenKey = 'notice_seen', _shownKey = 'notice_shown';
  static const _plannedKey = 'notice_planned', _askedKey = 'notice_asked';
  static const _callsKey = 'notice_calls';
  static const _task = 'colombe-notifications';

  /// L'écran d'appel d'Android, dans packages/colombe_appel.
  static const _screen = MethodChannel('colombe/sonnerie');
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false, _resumed = false;
  static Future<void>? _running;
  static bool _again = false;
  static RealtimeChannel? _channel;
  static Timer? _debounce, _periodic;
  static final _timers = <Timer>[];
  static AppLifecycleListener? _lifecycle;
  static StreamSubscription<RemoteMessage>? _pushes;
  static StreamSubscription<String>? _pushTokens;

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _windows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// Dans un navigateur, seul le centre de notifications de l'application existe.
  static bool get supported => _android || _windows;

  static AndroidFlutterLocalNotificationsPlugin? get _androidPlugin => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  static Future<void> _prepare() async {
    if (_ready || !supported) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        windows: WindowsInitializationSettings(
          appName: 'COLOMBE',
          appUserModelId: 'Colombe.Colombe.App',
          guid: '6f1d1c0e-3a57-4c1b-9a52-7c0be7a2d931',
          groupName: 'COLOMBE',
        ),
      ),
      onDidReceiveNotificationResponse: (response) => _open(response.payload),
    );
    _ready = true;
  }

  static void _open(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      opened.value = Map<String, dynamic>.from(jsonDecode(payload) as Map);
    } catch (_) {
      // Une notification illisible ouvre simplement l'application.
    }
  }

  /// À l'ouverture de l'espace personnel.
  static Future<void> start() async {
    final user = supabase.auth.currentUser?.id;
    if (user == null) return;
    stop();
    _resumed = true;
    unawaited(_answered());
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _resumed = state == AppLifecycleState.resumed;
        if (_resumed) unawaited(_answered());
        if (_resumed || state == AppLifecycleState.paused) soon();
      },
    );
    void changed(PostgresChangePayload _) => soon();
    _channel = supabase
        .channel('colombe_notices_$user')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notices',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: user,
          ),
          callback: changed,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: changed,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'school_messages',
          callback: changed,
        )
        .subscribe();
    _periodic = Timer.periodic(const Duration(minutes: 5), (_) => soon());
    try {
      await _register(user);
      if (_android) {
        unawaited(_startPush());
        final launch = await _plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp == true) {
          _open(launch!.notificationResponse?.payload);
        }
        await Workmanager().initialize(noticeBackground);
        await Workmanager().registerPeriodicTask(
          _task,
          _task,
          frequency: const Duration(minutes: 15),
          constraints: Constraints(networkType: NetworkType.connected),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        );
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool(_askedKey) != true) {
          await prefs.setBool(_askedKey, true);
          await _androidPlugin?.requestNotificationsPermission();
        }
      }
    } catch (_) {
      // Sans réseau ou sans autorisation, l'application fonctionne quand même.
    }
    soon();
  }

  /// Réveil immédiat. Sans services Google sur le téléphone, la vérification
  /// tous les quarts d'heure continue seule.
  static Future<void> _startPush() async {
    try {
      await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      FirebaseMessaging.onBackgroundMessage(pushBackground);
      Future<void> save(String push) async {
        final prefs = await SharedPreferences.getInstance();
        final token = prefs.getString(_tokenKey);
        if (token == null || supabase.auth.currentUser == null) return;
        await supabase.rpc(
          'colombe_register_push',
          params: {'p_token': token, 'p_push': push},
        );
      }

      await _pushes?.cancel();
      await _pushTokens?.cancel();
      _pushes = FirebaseMessaging.onMessage.listen(
        (_) => unawaited(sync().then((_) {}, onError: (Object _) {})),
      );
      // ignore: deprecated_member_use
      _pushTokens = messaging.onTokenRefresh.listen(
        (push) => unawaited(save(push).then((_) {}, onError: (Object _) {})),
      );
      // ignore: deprecated_member_use
      final push = await messaging.getToken();
      if (push != null) await save(push);
    } catch (_) {
      // Voir plus haut : rien n'est bloqué.
    }
  }

  /// L'espace personnel se ferme : les vérifications en arrière-plan continuent.
  static void stop() {
    _debounce?.cancel();
    _periodic?.cancel();
    _lifecycle?.dispose();
    _lifecycle = null;
    unawaited(_pushes?.cancel());
    unawaited(_pushTokens?.cancel());
    _pushes = null;
    _pushTokens = null;
    _resumed = false;
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    final channel = _channel;
    _channel = null;
    if (channel != null) unawaited(supabase.removeChannel(channel));
  }

  /// Déconnexion : cet appareil ne reçoit plus rien pour ce compte.
  static Future<void> forget() async {
    stop();
    unread.value = 0;
    opened.value = null;
    if (!supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_tokenKey);
      for (final key in [
        _tokenKey,
        _userKey,
        _seenKey,
        _shownKey,
        _plannedKey,
        _callsKey,
      ]) {
        await prefs.remove(key);
      }
      await _prepare();
      await _plugin.cancelAll();
      if (_android) {
        await Workmanager().cancelByUniqueName(_task);
        if (Firebase.apps.isNotEmpty) {
          // ignore: deprecated_member_use
          await FirebaseMessaging.instance.deleteToken();
        }
      }
      if (token != null) {
        await _call('colombe_forget_device', {'p_token': token});
      }
    } catch (_) {
      // Le jeton meurt aussi avec la session.
    }
  }

  static Future<void> _register(String user) async {
    if (!supported) return;
    await _prepare();
    final prefs = await SharedPreferences.getInstance();
    var token = prefs.getString(_tokenKey);
    if (token == null || prefs.getString(_userKey) != user) {
      final random = Random.secure();
      token = List.generate(
        32,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await _plugin.cancelAll();
      for (final key in [_seenKey, _shownKey, _plannedKey]) {
        await prefs.remove(key);
      }
    }
    await supabase.rpc('colombe_register_device', params: {'p_token': token});
    await prefs.setString(_tokenKey, token);
    await prefs.setString(_userKey, user);
  }

  static Future<dynamic> _call(String name, NoticeMap params) async {
    final response = await http
        .post(
          Uri.parse('$supabaseUrl/rest/v1/rpc/$name'),
          headers: const {
            'apikey': supabasePublishableKey,
            'content-type': 'application/json',
          },
          body: jsonEncode(params),
        )
        .timeout(const Duration(seconds: 25));
    if (response.statusCode >= 300) {
      throw StateError('notifications ${response.statusCode}');
    }
    return response.body.isEmpty
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
  }

  /// Vérifie bientôt : plusieurs messages d'un coup font une seule demande.
  static void soon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 900), () {
      unawaited(refreshUnread());
      unawaited(sync().then((_) {}, onError: (Object _) {}));
    });
  }

  static Future<void> refreshUnread() async {
    if (supabase.auth.currentUser == null) return;
    try {
      unread.value = await supabase
          .from('notices')
          .count()
          .isFilter('read_at', null);
    } catch (_) {
      // Le nombre se corrige à la prochaine connexion.
    }
  }

  /// Une seule vérification à la fois, avec une dernière si du nouveau arrive pendant.
  static Future<void> sync() async {
    if (!supported) return;
    if (_running != null) {
      _again = true;
      return _running;
    }
    // Application fermée : la langue n'a pas encore été lue.
    final run = LanguageService.load().then((_) => _sync());
    _running = run;
    try {
      await run;
    } finally {
      _running = null;
    }
    if (_again) {
      _again = false;
      await sync();
    }
  }

  static Future<void> _sync() async {
    final prefs = await SharedPreferences.getInstance();
    // L'autre moitié de l'application a pu écrire entre-temps.
    await prefs.reload();
    final token = prefs.getString(_tokenKey);
    if (token == null) return;
    final answer = await _call('colombe_device_sync', {
      'p_token': token,
      'p_seen': prefs.getString(_seenKey),
    });
    await prefs.reload();
    if (prefs.getString(_tokenKey) != token) return;
    await _prepare();
    final feed = Map<String, dynamic>.from(answer as Map);
    if (feed['stop'] == true) {
      // Session fermée, compte en pause ou supprimé.
      await _plugin.cancelAll();
      await prefs.remove(_plannedKey);
      return;
    }
    await _ring(prefs, callsOf(feed), token);
    final shown = _read(prefs, _shownKey);
    for (final notice in noticesToShow(
      feed,
      shown,
      openChat: _resumed ? openChat : null,
    )) {
      await _show(notice);
    }
    await prefs.setString(_shownKey, jsonEncode(shown));
    await prefs.setString(_seenKey, feed['now'].toString());
    await _plan(prefs, remindersOf(feed, DateTime.now()));
  }

  /// Fait sonner les nouveaux appels et arrête ceux qui sont finis.
  static Future<void> _ring(
    SharedPreferences prefs,
    List<({String id, String title, bool group, bool? video, Duration left})>
    calls,
    String token,
  ) async {
    final ringing = (prefs.getStringList(_callsKey) ?? const []).toSet();
    final active = {for (final call in calls) call.id};
    for (final id in ringing.difference(active)) {
      await _stopRing(id);
    }
    await prefs.setStringList(_callsKey, active.toList());
    final fresh = <String>[];
    for (final call in calls) {
      if (ringing.contains(call.id)) continue;
      fresh.add(call.id);
      if (await _fullRing(call, token)) continue;
      await _plugin.show(
        id: noticeId('call:${call.id}'),
        title: call.title,
        body: tr(call.group ? 'Réunion entrante' : 'Appel entrant'),
        payload: jsonEncode({'page': 'call', 'call': call.id}),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'colombe_appels',
            'Appels entrants',
            importance: Importance.max,
            priority: Priority.max,
            color: const Color(0xFF5CE1F2),
            category: AndroidNotificationCategory.call,
            visibility: NotificationVisibility.public,
            fullScreenIntent: true,
            ongoing: true,
            sound: const UriAndroidNotificationSound(
              'content://settings/system/ringtone',
            ),
            audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
            // La sonnerie se répète jusqu'à la réponse.
            additionalFlags: Int32List.fromList(const [4]),
            timeoutAfter: call.left.inMilliseconds,
            actions: [
              AndroidNotificationAction(
                'ignorer',
                tr('Ignorer'),
                cancelNotification: true,
              ),
              AndroidNotificationAction(
                'repondre',
                tr('Répondre'),
                showsUserInterface: true,
                cancelNotification: true,
              ),
            ],
          ),
          windows: const WindowsNotificationDetails(),
        ),
      );
    }
    if (fresh.isEmpty) return;
    try {
      // L'appelant saura que ce téléphone sonne vraiment.
      if ((await permissions()).allowed) {
        await _call('colombe_device_rang', {
          'p_token': token,
          'p_calls': fresh,
        });
      }
    } catch (_) {
      // Le téléphone sonne quand même.
    }
  }

  /// Réponse ou refus dans l'application : la sonnerie s'arrête tout de suite.
  static void silence(String callId) {
    if (!_ready) return;
    unawaited(_stopRing(callId).then((_) {}, onError: (Object _) {}));
  }

  static Future<void> _stopRing(String callId) async {
    final number = noticeId('call:$callId');
    await _plugin.cancel(id: number);
    if (!_android) return;
    try {
      await _screen.invokeMethod<void>('stop', {
        'id': callId,
        'number': number,
      });
    } catch (_) {
      // L'écran d'appel se ferme seul à la fin de la sonnerie.
    }
  }

  /// Le vrai écran d'appel : le nom, « Refuser » et « Répondre », téléphone
  /// verrouillé compris. Faux si ce téléphone n'en a pas.
  static Future<bool> _fullRing(
    ({String id, String title, bool group, bool? video, Duration left}) call,
    String token,
  ) async {
    if (!_android) return false;
    try {
      await _screen.invokeMethod<void>('ring', {
        'id': call.id,
        'number': noticeId('call:${call.id}'),
        'title': call.title,
        'words': tr(
          call.group
              ? 'Réunion entrante'
              : switch (call.video) {
                  true => 'Appel vidéo entrant',
                  false => 'Appel audio entrant',
                  null => 'Appel entrant',
                },
        ),
        'answer': tr('Répondre'),
        'refuse': tr('Refuser'),
        'video': call.video == true,
        'left': call.left.inMilliseconds,
        'url': '$supabaseUrl/rest/v1/rpc/colombe_device_refuse',
        'key': supabasePublishableKey,
        'token': token,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// La personne a touché « Répondre » sur l'écran d'appel.
  static Future<void> _answered() async {
    if (!_android) return;
    try {
      final id = await _screen.invokeMethod<String>('answered');
      if (id == null) return;
      answer.value = id;
      opened.value = {'page': 'call', 'call': id};
    } catch (_) {
      // Rien n'attend.
    }
  }

  /// Vrai une seule fois, si Android empêche l'écran d'appel (Android 14 et plus).
  static Future<bool> askFullScreen() async {
    if (!_android) return false;
    try {
      if (await _screen.invokeMethod<bool>('canFullScreen') != false) {
        return false;
      }
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('notice_full_asked') == true) return false;
      return await prefs.setBool('notice_full_asked', true);
    } catch (_) {
      return false;
    }
  }

  static Map<String, String> _read(SharedPreferences prefs, String key) {
    try {
      return Map<String, String>.from(
        jsonDecode(prefs.getString(key) ?? '{}') as Map,
      );
    } catch (_) {
      return {};
    }
  }

  static NotificationDetails _details(LocalNotice notice) {
    final chat = notice.kind == 'messages' || notice.kind == 'groups';
    return NotificationDetails(
      android: AndroidNotificationDetails(
        'colombe_${notice.kind}',
        noticeKinds[notice.kind] ?? 'COLOMBE',
        importance: Importance.high,
        priority: Priority.high,
        color: const Color(0xFF5CE1F2),
        styleInformation: BigTextStyleInformation(notice.body),
        // Sur l'écran verrouillé, le contenu reste caché.
        visibility: NotificationVisibility.private,
        category: chat
            ? AndroidNotificationCategory.message
            : AndroidNotificationCategory.reminder,
      ),
      windows: const WindowsNotificationDetails(),
    );
  }

  /// Nos mots dans la langue choisie. Dans une discussion, le titre est un nom
  /// et le texte appartient à la personne.
  static String _said(LocalNotice notice, String text) =>
      const {'messages', 'groups'}.contains(notice.kind) &&
          !const {
            'Nouveau message',
            '📷 Photo',
            '🎤 Message vocal',
          }.contains(text)
      ? text
      : tr(text);

  static Future<void> _show(LocalNotice notice) => _plugin.show(
    id: notice.id,
    title: _said(notice, notice.title),
    body: _said(notice, notice.body),
    notificationDetails: _details(notice),
    payload: notice.payload,
  );

  /// Les rappels partent à l'heure, même sans réseau. Un devoir rendu ou un cours
  /// annulé retire son rappel.
  static Future<void> _plan(
    SharedPreferences prefs,
    List<LocalNotice> reminders,
  ) async {
    if (!_android) {
      for (final timer in _timers) {
        timer.cancel();
      }
      _timers.clear();
      for (final reminder in reminders) {
        final wait = reminder.at!.difference(DateTime.now());
        if (wait > const Duration(hours: 24)) continue;
        _timers.add(Timer(wait, () => unawaited(_show(reminder))));
      }
      return;
    }
    final planned = _read(prefs, _plannedKey);
    final exact =
        await _androidPlugin?.canScheduleExactNotifications() ?? false;
    final mode = exact ? '1' : '0';
    final wanted = {for (final r in reminders) r.key: r};
    for (final key in planned.keys.toList()) {
      if (wanted.containsKey(key)) continue;
      final at = DateTime.tryParse(planned[key]!.split('|')[1]);
      // Un rappel déjà affiché reste visible ; un rappel devenu inutile s'annule.
      if (at == null || at.isAfter(DateTime.now())) {
        await _plugin.cancel(id: noticeId(key));
      }
      planned.remove(key);
    }
    for (final reminder in reminders) {
      final stamp = '$mode|${reminder.stamp}|${LanguageService.code.value}';
      if (planned[reminder.key] == stamp) continue;
      await _plugin.zonedSchedule(
        id: reminder.id,
        title: _said(reminder, reminder.title),
        body: _said(reminder, reminder.body),
        scheduledDate: tz.TZDateTime.from(reminder.at!, tz.UTC),
        notificationDetails: _details(reminder),
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: reminder.payload,
      );
      planned[reminder.key] = stamp;
    }
    await prefs.setString(_plannedKey, jsonEncode(planned));
  }

  /// La discussion est ouverte : sa notification n'a plus de raison d'être.
  static void entered(String chat) {
    openChat = chat;
    if (_ready) {
      unawaited(
        _plugin.cancel(id: noticeId(chat)).then((_) {}, onError: (Object _) {}),
      );
    }
  }

  static void left(String chat) {
    if (openChat == chat) openChat = null;
  }

  // Centre de notifications et réglages ------------------------------------------

  static Future<List<NoticeMap>> list() async => List<NoticeMap>.from(
    await supabase
        .from('notices')
        .select()
        .order('id', ascending: false)
        .limit(100),
  );

  static Future<void> markRead([List<int>? ids]) async {
    await supabase.rpc('colombe_read_notices', params: {'p_ids': ids});
    await refreshUnread();
  }

  static Future<({Set<String> off, Set<String> muted})> settings() async {
    final row = Map<String, dynamic>.from(
      await supabase.rpc('colombe_notice_prefs') as Map,
    );
    return (
      off: {for (final x in row['off'] as List) x.toString()},
      muted: {for (final x in row['muted'] as List) x.toString()},
    );
  }

  static Future<void> save(Set<String> off) async {
    await supabase.rpc(
      'colombe_set_notice_prefs',
      params: {'p_off': off.toList()},
    );
    soon();
  }

  static Future<void> mute(String conversation, bool on) => supabase.rpc(
    'colombe_mute_conversation',
    params: {'p_conversation': conversation, 'p_mute': on},
  );

  static Future<({bool allowed, bool exact})> permissions() async {
    if (!_android) return (allowed: supported, exact: true);
    await _prepare();
    return (
      allowed: await _androidPlugin?.areNotificationsEnabled() ?? false,
      exact: await _androidPlugin?.canScheduleExactNotifications() ?? false,
    );
  }

  static Future<void> allow() async {
    if (!_android) return;
    final granted = await _androidPlugin?.requestNotificationsPermission();
    if (granted != true) await _plugin.openAppNotificationSettings();
  }

  static Future<void> allowExact() async {
    await _androidPlugin?.requestExactAlarmsPermission();
    soon();
  }

  static Future<void> allowFullScreen() async {
    await _androidPlugin?.requestFullScreenIntentPermission();
  }

  static Future<void> test() async {
    await _prepare();
    await _show(
      const LocalNotice(
        key: 'essai',
        stamp: '',
        kind: 'messages',
        title: 'COLOMBE fonctionne',
        body: 'Les notifications arrivent bien sur cet appareil.',
        target: {},
      ),
    );
  }
}
