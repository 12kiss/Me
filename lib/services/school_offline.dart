import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import 'campus.dart';

typedef SchoolCall = Future<dynamic> Function(
  String name,
  Map<String, dynamic> params,
);

String _t(Object? value) => value?.toString() ?? '';

/// L'appel et les cotes sans Internet : tout reste sur l'appareil, puis part
/// au retour du réseau. La base vérifie chaque envoi comme d'habitude.
///
/// Rien n'écrase le travail d'un collègue : si la base a changé entre-temps,
/// l'envoi attend une décision.
class SchoolOffline {
  static final waiting = ValueNotifier<int>(0);
  static final offline = ValueNotifier<bool>(false);
  static final refused = ValueNotifier<List<Line>>(const []);

  @visibleForTesting
  static SchoolCall? caller;
  @visibleForTesting
  static String? person;

  static const _patience = Duration(seconds: 15);
  static Timer? _timer;
  static Future<void>? _sending;

  static String? get _user => person ?? supabase.auth.currentUser?.id;
  static Future<dynamic> _call(String name, Map<String, dynamic> params) =>
      (caller?.call(name, params) ?? supabase.rpc(name, params: params))
          .timeout(_patience);

  static final _network = RegExp(
    r'SocketException|ClientException|TimeoutException|HandshakeException|AuthRetryableFetch|Failed to fetch|Load failed|XMLHttpRequest|Failed host lookup|Connection (closed|reset|refused)',
  );
  static bool isNetwork(Object error) =>
      error is TimeoutException ||
      _network.hasMatch('${error.runtimeType} $error');

  // Rangement ----------------------------------------------------------------
  static String _reads(String user) => 'school_off_read_$user';
  static String _box(String user) => 'school_off_queue_$user';

  static Future<Line> _load(String key) async {
    final text = (await SharedPreferences.getInstance()).getString(key);
    if (text == null) return {};
    try {
      return Line.from(jsonDecode(text) as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<List<Line>> _queue(String user) async => [
    for (final row in ((await _load(_box(user)))['rows'] as List?) ?? const [])
      Line.from(row as Map),
  ];

  static Future<void> _keepQueue(String user, List<Line> rows) async {
    final prefs = await SharedPreferences.getInstance();
    final kept = await prefs.setString(_box(user), jsonEncode({'rows': rows}));
    if (!kept) throw StateError('school_offline_full');
    _count(rows);
  }

  static void _count(List<Line> rows) {
    waiting.value = rows.where((r) => r['refused'] == null).length;
    refused.value = [
      for (final r in rows)
        if (r['refused'] != null) r,
    ];
  }

  static String _key(String name, Map<String, dynamic> params) =>
      '$name ${jsonEncode(params)}';

  static Future<void> _remember(
    String user,
    String name,
    Map<String, dynamic> params,
    dynamic data,
  ) async {
    try {
      final all = await _load(_reads(user)), now = DateTime.now();
      all[_key(name, params)] = {'at': now.toIso8601String(), 'data': data};
      // Un mois au plus, et les soixante dernières lectures.
      all.removeWhere(
        (_, v) =>
            now.difference(DateTime.parse(_t((v as Map)['at']))).inDays > 30,
      );
      if (all.length > 60) {
        final old = all.keys.toList()
          ..sort((a, b) => _t(all[a]['at']).compareTo(_t(all[b]['at'])));
        old.take(all.length - 60).forEach(all.remove);
      }
      await (await SharedPreferences.getInstance()).setString(
        _reads(user),
        jsonEncode(all),
      );
    } catch (_) {
      // La mémoire est pleine : la page reste utilisable avec Internet.
    }
  }

  // Lire ---------------------------------------------------------------------
  static Future<Line> read(String name, Map<String, dynamic> params) async {
    final user = _user;
    if (user == null) return Line.from(await _call(name, params) as Map);
    await flush();
    Object? problem;
    if (waiting.value == 0 || !offline.value) {
      try {
        final data = await _call(name, params);
        offline.value = false;
        await _remember(user, name, params, data);
        return Line.from(data as Map);
      } catch (error) {
        if (!isNetwork(error)) rethrow;
        problem = error;
        offline.value = true;
      }
    }
    final kept = await _kept(user, name, params);
    if (kept == null) throw problem ?? TimeoutException('offline');
    return _withPending(kept, name, params, await _queue(user));
  }

  static Future<Line?> _kept(
    String user,
    String name,
    Map<String, dynamic> params,
  ) async {
    final all = await _load(_reads(user));
    Line? data(Object? row) => row == null
        ? null
        : Line.from(jsonDecode(jsonEncode((row as Map)['data'])) as Map);
    final found = data(all[_key(name, params)]);
    if (name == 'colombe_school_desk' && found != null) {
      final now = DateTime.now(),
          today =
              '${now.year}-${'${now.month}'.padLeft(2, '0')}-${'${now.day}'.padLeft(2, '0')}';
      if (found['today'] != today) {
        found['today'] = today;
        for (final c in found['classes'] as List) {
          (c as Map)['called'] = false;
        }
      }
    }
    if (found != null || name != 'colombe_roll') return found;
    // Un nouveau jour : la dernière liste connue de la classe suffit.
    final same = [
      for (final key in all.keys)
        if (key.startsWith('$name ') &&
            (jsonDecode(key.substring(name.length + 1)) as Map)['p_class'] ==
                params['p_class'])
          key,
    ]..sort((a, b) => _t(all[a]['at']).compareTo(_t(all[b]['at'])));
    if (same.isEmpty) return null;
    return {
      'taken_at': null,
      'updated_at': null,
      'pupils': [
        for (final p in data(all[same.last])!['pupils'] as List)
          {'id': (p as Map)['id'], 'name': p['name'], 'status': null},
      ],
    };
  }

  /// Ce qui attend encore se voit déjà à l'écran.
  static Line _withPending(
    Line data,
    String name,
    Map<String, dynamic> params,
    List<Line> queue,
  ) {
    for (final op in queue.where((o) => o['refused'] == null)) {
      final p = op['params'] as Map, rows = (p['p_rows'] as List?) ?? const [];
      switch ((name, op['name'])) {
        case ('colombe_school_desk', 'colombe_save_roll'):
          for (final c in data['classes'] as List) {
            if ((c as Map)['id'] == p['p_class'] &&
                p['p_day'] == data['today']) {
              c['called'] = true;
            }
          }
        case ('colombe_roll', 'colombe_save_roll')
            when p['p_class'] == params['p_class'] &&
                p['p_day'] == params['p_day']:
          final said = {for (final r in rows) r['student']: r['status']};
          for (final x in data['pupils'] as List) {
            (x as Map)['status'] = said[x['id']] ?? x['status'];
          }
          data['taken_at'] = op['at'];
          data['kept'] = true;
        case ('colombe_gradebook', 'colombe_save_assessment')
            when p['p_class'] == params['p_class'] &&
                p['p_subject'] == params['p_subject'] &&
                p['p_term'] == params['p_term']:
          final list = data['assessments'] as List,
              old =
                  list.where((a) => (a as Map)['id'] == p['p_id']).firstOrNull
                      as Map?;
          list.remove(old);
          list.insert(0, {
            'homework': false,
            'marks': <String, dynamic>{},
            'handed': <String>[],
            ...?old?.cast<String, dynamic>(),
            'id': p['p_id'],
            'kind': p['p_kind'],
            'title': p['p_title'],
            'held_on': p['p_held'],
            'max_points': p['p_max'],
            'published': p['p_published'],
          });
        case ('colombe_gradebook', 'colombe_save_marks'):
          for (final a in data['assessments'] as List) {
            if ((a as Map)['id'] != p['p_assessment']) continue;
            final marks = a['marks'] as Map;
            for (final r in rows) {
              r['status'] == null
                  ? marks.remove(r['student'])
                  : marks[r['student']] = {
                      'status': r['status'],
                      'score': r['score'],
                      'comment': r['comment'] ?? '',
                    };
            }
          }
      }
    }
    return data;
  }

  // Écrire -------------------------------------------------------------------
  static Future<void> write(
    String name,
    Map<String, dynamic> params,
    String label,
  ) async {
    final user = _user;
    if (user == null) {
      await _call(name, params);
      return;
    }
    await flush();
    if (waiting.value == 0) {
      try {
        await _call(name, params);
        offline.value = false;
        return;
      } catch (error) {
        if (!isNetwork(error)) rethrow;
        offline.value = true;
      }
    }
    final queue = await _queue(user);
    final known = await _load(_reads(user));
    final op = <String, dynamic>{
      'id':
          '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(9999)}',
      'name': name,
      'params': params,
      'label': label,
      'at': DateTime.now().toIso8601String(),
    };
    bool twin(Line o) =>
        o['refused'] == null &&
        o['name'] == name &&
        switch (name) {
          'colombe_save_roll' =>
            o['params']['p_class'] == params['p_class'] &&
                o['params']['p_day'] == params['p_day'],
          'colombe_save_marks' =>
            o['params']['p_assessment'] == params['p_assessment'],
          _ => o['params']['p_id'] == params['p_id'],
        };
    final old = queue.where(twin).firstOrNull;
    if (name == 'colombe_save_roll') {
      final seen =
          known[_key('colombe_roll', {
            'p_class': params['p_class'],
            'p_day': params['p_day'],
          })];
      op['base'] = old != null
          ? old['base']
          : ((seen as Map?)?['data'] as Map?)?['updated_at'];
    } else if (name == 'colombe_save_marks') {
      final (place, marks) = _bookOf(known, queue, params['p_assessment']);
      op['place'] = place;
      op['base'] = {
        for (final r in params['p_rows'] as List)
          r['student']: marks[r['student']],
        ...?(old?['base'] as Map?),
      };
      op['params'] = {
        'p_assessment': params['p_assessment'],
        'p_rows': [
          for (final r in (old?['params']['p_rows'] as List?) ?? const [])
            if (!(params['p_rows'] as List).any(
              (n) => n['student'] == r['student'],
            ))
              r,
          ...params['p_rows'] as List,
        ],
      };
    }
    if (old == null) {
      queue.add(op);
    } else {
      queue[queue.indexOf(old)] = op;
    }
    await _keepQueue(user, queue);
  }

  /// Le cahier où se trouve une épreuve, et les notes connues avant de changer.
  static (Line?, Map) _bookOf(Line known, List<Line> queue, Object? id) {
    const name = 'colombe_gradebook ';
    for (final key in known.keys.where((k) => k.startsWith(name))) {
      for (final a in known[key]['data']['assessments'] as List) {
        if (a['id'] == id) {
          return (
            Line.from(jsonDecode(key.substring(name.length)) as Map),
            a['marks'] as Map,
          );
        }
      }
    }
    for (final op in queue) {
      final p = op['params'] as Map;
      if (op['name'] == 'colombe_save_assessment' && p['p_id'] == id) {
        return (
          {
            'p_class': p['p_class'],
            'p_subject': p['p_subject'],
            'p_term': p['p_term'],
          },
          const {},
        );
      }
    }
    return (null, const {});
  }

  // Envoyer ------------------------------------------------------------------
  static Future<void> flush() =>
      _sending ??= _flush().whenComplete(() => _sending = null);

  static Future<void> _flush() async {
    final user = _user;
    if (user == null) return;
    final queue = await _queue(user);
    _count(queue);
    for (final op in [...queue]) {
      if (op['refused'] != null) continue;
      try {
        final late = await _send(op);
        // La personne a pu changer de compte pendant l'envoi.
        if (_user != user) return;
        queue.remove(op);
        if (late != null) queue.add(late);
        offline.value = false;
      } catch (error) {
        if (isNetwork(error)) {
          offline.value = true;
          return;
        }
        op['refused'] = campusError(error);
      }
      await _keepQueue(user, queue);
    }
  }

  static bool _same(Object? a, Object? b) {
    final x = a as Map?, y = b as Map?;
    if ((x?['status']) != (y?['status'])) return false;
    return num.tryParse(_t(x?['score'])) == num.tryParse(_t(y?['score'])) &&
        _t(x?['comment']) == _t(y?['comment']);
  }

  /// Envoie. Rend ce qui doit attendre une décision, ou rien.
  static Future<Line?> _send(Line op) async {
    final name = _t(op['name']), params = Line.from(op['params'] as Map);
    final force = op['force'] == true;
    if (name == 'colombe_save_roll') {
      final now = await _call('colombe_roll', {
        'p_class': params['p_class'],
        'p_day': params['p_day'],
      }) as Map;
      final there = {
        for (final p in now['pupils'] as List) p['id']: p['status'],
      };
      final rows = [
        for (final r in params['p_rows'] as List)
          if (there.containsKey(r['student'])) r,
      ];
      if (rows.isEmpty) {
        return {...op, 'refused': 'Cet élève n’est plus dans la classe.'};
      }
      if (now['taken_at'] != null &&
          rows.every((r) => there[r['student']] == r['status'])) {
        return null;
      }
      if (!force &&
          now['taken_at'] != null &&
          now['updated_at'] != op['base']) {
        return {
          ...op,
          'changed': true,
          'refused': 'Un collègue a déjà enregistré un autre appel ce jour-là.',
        };
      }
      await _call(name, {...params, 'p_rows': rows});
      return null;
    }
    if (name == 'colombe_save_marks' && op['place'] != null) {
      final book = await _call(
        'colombe_gradebook',
        Line.from(op['place'] as Map),
      ) as Map;
      final a =
          (book['assessments'] as List)
                  .where((x) => x['id'] == params['p_assessment'])
                  .firstOrNull
              as Map?;
      if (a != null) {
        final marks = a['marks'] as Map, base = op['base'] as Map;
        final ids = {for (final p in book['pupils'] as List) p['id']};
        final good = <Object?>[], bad = <Object?>[];
        for (final r in params['p_rows'] as List) {
          final id = r['student'], now = marks[id];
          if (_same(now, r['status'] == null ? null : r)) continue;
          (ids.contains(id) && (force || _same(now, base[id])) ? good : bad)
              .add(r);
        }
        if (good.isNotEmpty) await _call(name, {...params, 'p_rows': good});
        if (bad.isEmpty) return null;
        return {
          ...op,
          'params': {...params, 'p_rows': bad},
          'changed': true,
          'refused':
              'Un collègue a changé ces notes entre-temps : ${bad.length}.',
        };
      }
    }
    await _call(name, params);
    return null;
  }

  /// La personne décide : envoyer quand même, ou abandonner.
  static Future<void> decide(String id, {required bool send}) async {
    final user = _user;
    if (user == null) return;
    await flush();
    final queue = await _queue(user);
    final op = queue.where((o) => o['id'] == id).firstOrNull;
    if (op == null) return;
    if (send) {
      op
        ..remove('refused')
        ..remove('changed')
        ..['force'] = true;
    } else {
      queue.remove(op);
    }
    await _keepQueue(user, queue);
    await flush();
  }

  // Préparer -----------------------------------------------------------------
  /// Lit d'avance les listes et les cahiers du professeur, quatre fois par jour au plus.
  static Future<void> prepare(String school, String name) async {
    final user = _user;
    if (user == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'school_off_ready_$user $school';
      final last = DateTime.tryParse(prefs.getString(key) ?? '');
      if (last != null && DateTime.now().difference(last).inHours < 6) return;
      final desk = await read('colombe_school_desk', {'p_school': school});
      if (offline.value) return;
      final classes = [
        for (final c in desk['classes'] as List)
          if (c['current'] == true) c as Map,
      ];
      if (classes.isEmpty) return;
      for (final c in classes.where((c) => c['roll'] == true).take(12)) {
        await read('colombe_roll', {
          'p_class': c['id'],
          'p_day': desk['today'],
        });
      }
      var books = 0;
      for (final c in classes) {
        final terms = [
          for (final t in desk['terms'] as List)
            if (t['year_id'] == c['year_id'] &&
                _t(t['starts_on']).compareTo(_t(desk['today'])) <= 0)
              t,
        ];
        if (terms.isEmpty) continue;
        for (final s in c['subjects'] as List) {
          if (++books > 15) break;
          await read('colombe_gradebook', {
            'p_class': c['id'],
            'p_subject': s['id'],
            'p_term': terms.last['id'],
          });
        }
      }
      await prefs.setString(key, DateTime.now().toIso8601String());
      final schools = await _load('school_off_names_$user');
      await prefs.setString(
        'school_off_names_$user',
        jsonEncode({...schools, school: name}),
      );
    } catch (_) {
      // On réessaiera à la prochaine ouverture.
    }
  }

  /// Les écoles prêtes à servir sans Internet.
  static Future<Map<String, String>> ready() async {
    final user = _user;
    if (user == null) return const {};
    return {
      for (final e in (await _load('school_off_names_$user')).entries)
        e.key: _t(e.value),
    };
  }

  static void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 45), (_) {
      if (waiting.value > 0) unawaited(flush());
    });
    unawaited(flush().catchError((_) {}));
  }

  /// À la déconnexion, les listes d'élèves quittent l'appareil. Ce qui n'est pas
  /// encore envoyé reste, pour la même personne.
  static Future<void> forget() async {
    waiting.value = 0;
    refused.value = const [];
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith('school_off_') &&
          !key.startsWith('school_off_queue_')) {
        await prefs.remove(key);
      }
    }
  }
}
