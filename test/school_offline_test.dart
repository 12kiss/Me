import 'dart:async';
import 'dart:convert';

import 'package:colombe/screens/roll_page.dart';
import 'package:colombe/services/grades.dart';
import 'package:colombe/services/school_offline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Une petite école en mémoire, dont on coupe Internet.
class _Server {
  bool cut = false;
  String? closed;
  int sent = 0;
  final rolls = <String, Map<String, dynamic>>{};
  final marks = <String, Map<String, dynamic>>{
    'a1': {
      'x': {'status': 'graded', 'score': 5, 'comment': ''},
    },
  };

  Future<dynamic> call(String name, Map<String, dynamic> p) async {
    if (cut) throw TimeoutException('coupé');
    return jsonDecode(jsonEncode(_answer(name, p)));
  }

  Object? _answer(String name, Map<String, dynamic> p) {
    final rows = (p['p_rows'] as List?) ?? const [];
    switch (name) {
      case 'colombe_school_desk':
        return {
          'admin': false,
          'today': '2026-12-29',
          'terms': <Object>[],
          'classes': [
            {
              'id': 'k',
              'name': '7e A',
              'year_id': 'y',
              'year': '2026-2027',
              'current': true,
              'roll': true,
              'called': false,
              'subjects': <Object>[],
            },
          ],
        };
      case 'colombe_roll':
        final r = rolls[p['p_day']];
        return {
          'taken_at': r?['at'],
          'updated_at': r?['at'],
          'taken_by': 'Sifa',
          'pupils': [
            for (final id in ['x', 'z'])
              {'id': id, 'name': 'Élève $id', 'status': r?['rows'][id]},
          ],
        };
      case 'colombe_save_roll':
        sent++;
        rolls[p['p_day'] as String] = {
          'at': 'vu $sent',
          'rows': {for (final r in rows) r['student']: r['status']},
        };
      case 'colombe_gradebook':
        return {
          'open': true,
          'pupils': [
            {'id': 'x', 'name': 'X'},
            {'id': 'z', 'name': 'Z'},
          ],
          'assessments': [
            for (final e in marks.entries)
              {
                'id': e.key,
                'title': e.key,
                'marks': e.value,
                'handed': <Object>[],
              },
          ],
        };
      case 'colombe_save_assessment':
        marks[p['p_id'] as String] = {};
      case 'colombe_save_marks':
        if (closed != null) throw Exception(closed);
        sent++;
        for (final r in rows) {
          marks[p['p_assessment']]![r['student'] as String] = {
            'status': r['status'],
            'score': r['score'],
            'comment': r['comment'],
          };
        }
    }
    return null;
  }
}

Map<String, dynamic> _note(String id, num score) => {
  'student': id,
  'status': 'graded',
  'score': score,
  'comment': '',
};

void main() {
  late _Server server;
  const grades = Grades('e');
  const day = '2026-12-29', next = '2026-12-30';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    SchoolOffline.caller = server.call;
    SchoolOffline.person = 'prof';
    SchoolOffline.offline.value = false;
    await SchoolOffline.flush();
  });
  tearDown(() {
    SchoolOffline.caller = null;
    SchoolOffline.person = null;
  });

  test('l’appel sans Internet part au retour, une seule fois', () async {
    await grades.roll('k', day);
    server.cut = true;
    // Un jour jamais ouvert : la liste de la classe est déjà connue.
    expect((await grades.roll('k', next))['pupils'], hasLength(2));
    await grades.saveRoll('k', next, [
      {'student': 'x', 'status': 'absent'},
      {'student': 'z', 'status': 'present'},
    ]);
    expect(SchoolOffline.waiting.value, 1);
    final seen = await grades.roll('k', next);
    expect(seen['kept'], true);
    expect((seen['pupils'] as List).first['status'], 'absent');
    // Une correction remplace la première, sans envoi de plus.
    await grades.saveRoll('k', next, [
      {'student': 'x', 'status': 'late'},
      {'student': 'z', 'status': 'present'},
    ]);
    expect(SchoolOffline.waiting.value, 1);
    server.cut = false;
    await SchoolOffline.flush();
    await SchoolOffline.flush();
    expect(server.sent, 1);
    expect(server.rolls[next]!['rows'], {'x': 'late', 'z': 'present'});
    expect(SchoolOffline.waiting.value, 0);
    expect(SchoolOffline.offline.value, false);
  });

  test('l’appel d’un collègue n’est jamais écrasé sans demander', () async {
    await grades.roll('k', day);
    server.cut = true;
    await grades.saveRoll('k', day, [
      {'student': 'x', 'status': 'absent'},
    ], 'Appel 7e A');
    server
      ..cut = false
      ..rolls[day] = {
        'at': 'collègue',
        'rows': {'x': 'present', 'z': 'present'},
      };
    await SchoolOffline.flush();
    expect(server.rolls[day]!['rows']['x'], 'present');
    final wait = SchoolOffline.refused.value.single;
    expect(wait['label'], 'Appel 7e A');
    await SchoolOffline.decide(wait['id'] as String, send: true);
    expect(server.rolls[day]!['rows']['x'], 'absent');
    expect(SchoolOffline.refused.value, isEmpty);
  });

  test('les notes : la bonne part, celle d’un collègue attend', () async {
    await grades.book('k', 'm', 't');
    server.cut = true;
    await grades.saveMarks('a1', [_note('x', 8), _note('z', 9)]);
    server
      ..cut = false
      ..marks['a1']!['x'] = {'status': 'graded', 'score': 6, 'comment': ''};
    await SchoolOffline.flush();
    expect(server.marks['a1']!['x']['score'], 6);
    expect(server.marks['a1']!['z']['score'], 9);
    await SchoolOffline.decide(
      SchoolOffline.refused.value.single['id'] as String,
      send: false,
    );
    expect(SchoolOffline.refused.value, isEmpty);
    expect(server.marks['a1']!['x']['score'], 6);
  });

  test('une épreuve créée sans Internet arrive avec ses notes', () async {
    await grades.book('k', 'm', 't');
    server.cut = true;
    await grades.saveAssessment({
      'p_id': 'neuve',
      'p_class': 'k',
      'p_subject': 'm',
      'p_term': 't',
      'p_kind': 'quiz',
      'p_title': 'Interro',
      'p_held': day,
      'p_max': 10,
      'p_published': true,
    });
    await grades.saveMarks('neuve', [_note('x', 7)]);
    final book = await grades.book('k', 'm', 't');
    expect((book['assessments'] as List).first['marks']['x']['score'], 7);
    server.cut = false;
    await SchoolOffline.flush();
    expect(server.marks['neuve']!['x']['score'], 7);
  });

  test('un refus de l’école reste visible, rien ne se perd', () async {
    await grades.book('k', 'm', 't');
    server.cut = true;
    await grades.saveMarks('a1', [_note('x', 8)]);
    server
      ..cut = false
      ..closed = 'term_closed';
    await SchoolOffline.flush();
    expect(SchoolOffline.refused.value.single['refused'], contains('clôturée'));
    // Avec Internet, un refus se dit tout de suite.
    await expectLater(grades.saveMarks('a1', [_note('x', 9)]), throwsException);
  });

  test('à la déconnexion, les noms partent et le travail reste', () async {
    await grades.roll('k', day);
    server.cut = true;
    await grades.saveRoll('k', day, [
      {'student': 'x', 'status': 'absent'},
    ]);
    await SchoolOffline.forget();
    final kept = (await SharedPreferences.getInstance()).getKeys();
    expect(kept, {'school_off_queue_prof'});
    await expectLater(grades.roll('k', day), throwsException);
    SchoolOffline.person = 'autre';
    server.cut = false;
    await SchoolOffline.flush();
    expect(server.sent, 0);
    SchoolOffline.person = 'prof';
    await SchoolOffline.flush();
    expect(server.sent, 1);
  });

  testWidgets('la page dit que l’appel est gardé ici', (tester) async {
    await grades.desk();
    await grades.roll('k', day);
    server.cut = true;
    await tester.pumpWidget(const MaterialApp(home: RollPage(grades: grades)));
    await tester.pumpAndSettle();
    expect(find.text('Sans Internet : continuez'), findsOne);
    await tester.tap(find.byKey(const ValueKey('absent x')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer l’appel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gardé sur cet appareil'), findsOne);
    expect(find.text('Appel gardé sur cet appareil'), findsOne);
  });
}
