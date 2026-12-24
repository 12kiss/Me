import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

enum AccountState { active, paused, deleting }

class AccountInfo {
  final AccountState state;
  final DateTime? deleteAfter;
  final bool showPresence;
  final bool readReceipts;
  final bool acceptRequests;
  final String? username;
  final String? countryCode;

  const AccountInfo({
    this.state = AccountState.active,
    this.deleteAfter,
    this.showPresence = true,
    this.readReceipts = true,
    this.acceptRequests = true,
    this.username,
    this.countryCode,
  });

  factory AccountInfo.fromMap(Map<String, dynamic> row) => AccountInfo(
    state: switch (row['state']) {
      'paused' => AccountState.paused,
      'deleting' || 'deleted' => AccountState.deleting,
      _ => AccountState.active,
    },
    deleteAfter: DateTime.tryParse(row['delete_after']?.toString() ?? '')
        ?.toLocal(),
    showPresence: row['show_presence'] != false,
    readReceipts: row['read_receipts'] != false,
    acceptRequests: row['accept_requests'] != false,
    username: row['username']?.toString(),
    countryCode: row['country_code']?.toString(),
  );
}

class DeviceSession {
  final String id;
  final String agent;
  final bool current;
  final DateTime? lastUsed;

  const DeviceSession({
    required this.id,
    required this.agent,
    required this.current,
    this.lastUsed,
  });

  factory DeviceSession.fromMap(Map<String, dynamic> row) => DeviceSession(
    id: row['id'].toString(),
    agent: row['agent']?.toString() ?? '',
    current: row['current'] == true,
    lastUsed: DateTime.tryParse(row['last_used']?.toString() ?? '')?.toLocal(),
  );

  String get label {
    final value = agent.toLowerCase();
    if (value.contains('android')) return 'Téléphone Android';
    if (value.contains('iphone') || value.contains('ipad')) {
      return 'iPhone ou iPad';
    }
    if (value.contains('windows')) return 'Ordinateur Windows';
    if (value.contains('macintosh')) return 'Mac';
    if (value.contains('linux')) return 'Ordinateur Linux';
    return 'Appareil COLOMBE';
  }
}

/// Ce que la page du compte demande au serveur. Une fausse version sert aux tests.
abstract class AccountApi {
  String get email;
  bool get hasTwoStep;
  Future<AccountInfo> load();
  Future<void> setDisplayName(String name);
  Future<void> setUsername(String username);
  Future<void> changeEmail(String email);
  Future<void> changePassword(String password);
  Future<void> confirmIdentity(String secret);
  Future<void> setPrivacy({bool? showPresence, bool? readReceipts});
  Future<void> setAcceptRequests(bool accept);
  Future<List<Map<String, dynamic>>> countries();
  Future<void> setCountry(String? code);
  Future<void> pause(bool paused);
  Future<DateTime> requestDeletion(String reason);
  Future<void> cancelDeletion();
  Future<List<DeviceSession>> sessions();
  Future<void> revokeSession(String id);
  Future<void> signOutOthers();
  Future<List<Map<String, dynamic>>> blocked();
  Future<void> unblock(String userId);
  Future<Map<String, dynamic>> exportData();
  Future<void> signOut();
}

class SupabaseAccountApi implements AccountApi {
  const SupabaseAccountApi();

  String get _id => supabase.auth.currentUser!.id;
  Factor? get _totp => supabase.auth.currentUser?.factors
      ?.where(
        (f) =>
            f.status == FactorStatus.verified &&
            f.factorType == FactorType.totp,
      )
      .firstOrNull;

  @override
  String get email => supabase.auth.currentUser?.email ?? '';

  @override
  bool get hasTwoStep => _totp != null;

  @override
  Future<AccountInfo> load() async => AccountInfo.fromMap(
    Map<String, dynamic>.from(await supabase.rpc('colombe_my_account') as Map),
  );

  @override
  Future<void> setDisplayName(String name) =>
      supabase.from('profiles').update({'display_name': name}).eq('id', _id);

  @override
  Future<void> setUsername(String username) =>
      supabase.rpc('colombe_set_username', params: {'p_username': username});

  @override
  Future<void> changeEmail(String email) =>
      supabase.auth.updateUser(UserAttributes(email: email));

  @override
  Future<void> changePassword(String password) =>
      supabase.auth.updateUser(UserAttributes(password: password));

  /// Mot de passe, ou code de l'application d'authentification si elle est active.
  @override
  Future<void> confirmIdentity(String secret) async {
    final factor = _totp;
    if (factor != null) {
      await supabase.auth.mfa.challengeAndVerify(
        factorId: factor.id,
        code: secret,
      );
    } else {
      await supabase.auth.signInWithPassword(email: email, password: secret);
    }
  }

  @override
  Future<void> setPrivacy({bool? showPresence, bool? readReceipts}) =>
      supabase.rpc(
        'colombe_set_privacy',
        params: {
          'p_show_presence': showPresence,
          'p_read_receipts': readReceipts,
        },
      );

  @override
  Future<void> setAcceptRequests(bool accept) => supabase.rpc(
    'colombe_set_contact_requests',
    params: {'p_accept': accept},
  );

  @override
  Future<List<Map<String, dynamic>>> countries() =>
      supabase.from('countries').select('code, name').order('name');

  @override
  Future<void> setCountry(String? code) =>
      supabase.rpc('colombe_set_country', params: {'p_code': code});

  @override
  Future<void> pause(bool paused) =>
      supabase.rpc('colombe_pause_account', params: {'p_pause': paused});

  @override
  Future<DateTime> requestDeletion(String reason) async => DateTime.parse(
    (await supabase.rpc(
      'colombe_request_deletion',
      params: {'p_reason': reason},
    )).toString(),
  ).toLocal();

  @override
  Future<void> cancelDeletion() => supabase.rpc('colombe_cancel_deletion');

  @override
  Future<List<DeviceSession>> sessions() async => [
    for (final row in await supabase.rpc('colombe_my_sessions') as List)
      DeviceSession.fromMap(Map<String, dynamic>.from(row as Map)),
  ];

  @override
  Future<void> revokeSession(String id) =>
      supabase.rpc('colombe_revoke_session', params: {'p_session': id});

  @override
  Future<void> signOutOthers() =>
      supabase.auth.signOut(scope: SignOutScope.others);

  @override
  Future<List<Map<String, dynamic>>> blocked() async {
    final rows = await supabase
        .from('user_blocks')
        .select('blocked_id')
        .eq('blocker_id', _id);
    final ids = [for (final row in rows) row['blocked_id'].toString()];
    if (ids.isEmpty) return const [];
    return supabase
        .from('profiles')
        .select('id, display_name')
        .inFilter('id', ids)
        .order('display_name');
  }

  @override
  Future<void> unblock(String userId) => supabase
      .from('user_blocks')
      .delete()
      .eq('blocker_id', _id)
      .eq('blocked_id', userId);

  @override
  Future<Map<String, dynamic>> exportData() async => Map<String, dynamic>.from(
    await supabase.rpc('colombe_export_my_data') as Map,
  );

  @override
  Future<void> signOut() => supabase.auth.signOut();
}

/// État partagé : l'application se ferme dès que le compte est en pause ou en suppression.
class AccountService {
  static final info = ValueNotifier<AccountInfo?>(null);

  static Future<void> refresh([
    AccountApi api = const SupabaseAccountApi(),
  ]) async {
    try {
      info.value = await api.load();
    } catch (_) {
      // Hors connexion : on garde le dernier état connu. Le serveur, lui, refuse
      // toujours les messages d'un compte arrêté.
    }
  }

  static String? nameError(String value) {
    final name = value.trim();
    if (name.length < 2) return 'Écrivez un nom d’au moins 2 caractères.';
    if (name.length > 60) return 'Le nom est trop long.';
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(name)) {
      return 'Le nom doit contenir des lettres.';
    }
    return null;
  }

  static String cleanUsername(String value) =>
      value.trim().toLowerCase().replaceFirst(RegExp('^@'), '');

  static String? usernameError(String value) {
    final name = cleanUsername(value);
    return RegExp(r'^[a-z0-9]([a-z0-9.]{3,28})[a-z0-9]$').hasMatch(name) &&
            !name.contains('..')
        ? null
        : 'Utilisez 5 à 30 lettres sans accent, chiffres ou points.';
  }

  static String? emailError(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(value.trim())
      ? null
      : 'Écrivez une adresse complète, comme nom@exemple.com.';

  static String? passwordError(String value) =>
      value.length < 8 ? 'Choisissez au moins 8 caractères.' : null;

  static String friendlyError(Object error) {
    final text = error.toString().toLowerCase();
    const messages = {
      'username_taken': 'Ce nom d’utilisateur est déjà pris.',
      'username_invalid':
          'Utilisez 5 à 30 lettres sans accent, chiffres ou points.',
      'invalid login credentials': 'Mot de passe incorrect.',
      'invalid totp': 'Code incorrect ou expiré.',
      'mfa_verification_failed': 'Code incorrect ou expiré.',
      'reauthentication_needed':
          'Confirmez d’abord votre identité, puis recommencez.',
      'last_school_admin': 'Vous êtes le seul administrateur d’une école. Nommez d’abord une autre personne.',
      'platform_admin':
          'Le compte administrateur de COLOMBE ne peut pas être supprimé ici.',
      'email_exists': 'Cette adresse est déjà utilisée par un autre compte.',
      'already been registered':
          'Cette adresse est déjà utilisée par un autre compte.',
      'same_password': 'Choisissez un mot de passe différent de l’ancien.',
      'should be different':
          'Choisissez un mot de passe différent de l’ancien.',
      'rate limit': 'Trop d’essais. Attendez quelques minutes.',
    };
    for (final entry in messages.entries) {
      if (text.contains(entry.key)) return entry.value;
    }
    return 'Action impossible pour le moment. Vérifiez votre connexion.';
  }
}

/// Signale au serveur que la personne utilise l'application, seulement quand elle est à l'écran.
class PresenceService with WidgetsBindingObserver {
  PresenceService({this.interval = const Duration(seconds: 60)});
  final Duration interval;
  Timer? _timer;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _resume();
  }

  void stop() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _timer = null;
  }

  void _resume() {
    unawaited(_ping());
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => unawaited(_ping()));
  }

  Future<void> _ping() async {
    try {
      if (supabase.auth.currentSession != null) {
        await supabase.rpc('colombe_ping');
      }
    } catch (_) {
      // La présence n'est jamais bloquante.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _timer?.cancel();
    }
  }
}
