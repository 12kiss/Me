import 'package:colombe/screens/quiz_pages.dart';
import 'package:colombe/screens/timetable_page.dart';
import 'package:colombe/screens/year_end_page.dart';
import 'package:colombe/services/campus.dart';
import 'package:colombe/services/quiz.dart';
import 'package:colombe/services/school_day.dart';
import 'package:colombe/services/school_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Plan extends SchoolPlan {
  _Plan({this.manage = true}) : super('e');
  final bool manage;
  final sent = <Object?>[];
  bool busy = false, published = false;

  @override
  Future<Line> timetable([String? klass]) async => {
    'manage': manage,
    'today': 2,
    'classes': [
      {'id': 'k', 'name': '7e éducation de base'},
      if (manage) {'id': 'l', 'name': '8e'},
    ],
    'slots': manage && klass == null
        ? <Line>[]
        : [
            {
              'id': 's1',
              'class_id': 'k',
              'class': '7e',
              'subject_id': 'm',
              'subject': 'Maths',
              'teacher_id': 'p',
              'teacher': 'Prof Exemple',
              'weekday': 2,
              'starts': '07:30',
              'ends': '08:20',
              'room': 'Salle 1',
            },
          ],
    'choices': [
      {
        'subject_id': 'm',
        'subject': 'Maths',
        'teacher_id': 'p',
        'teacher': 'Prof Exemple',
      },
    ],
  };
  @override
  Future<void> saveSlot(Line slot) async {
    if (busy) {
      throw const PostgrestException(
        message: 'teacher_busy',
        details: '8e · Maths · 08:20 – 09:10',
      );
    }
    sent.add((slot['p_day'], slot['p_starts'], slot['p_ends'], slot['p_room']));
  }

  @override
  Future<Line> yearEnd(String klass) async => {
    'class': '7e',
    'admin': true,
    'decide': true,
    'published': published,
    'terms': [
      {'id': 't', 'name': 'T1'},
    ],
    'next': [
      {'id': 'n7', 'name': '7e · 2027'},
      {'id': 'n8', 'name': '8e · 2027'},
    ],
    'pupils': [
      for (final (id, name, percent) in [
        ('a', 'Amani Exemple', 62.5),
        ('b', 'Baraka Exemple', 41),
      ])
        {
          'id': id,
          'name': name,
          'percent': percent,
          'rank': 1,
          'class_size': 2,
          'terms': {'t': percent},
          'note': '',
          'decision': sent.isEmpty && !published ? null : 'passed',
        },
    ],
  };
  @override
  Future<void> decide(String klass, List<Line> rows) async =>
      sent.add([for (final r in rows) '${r['student']} ${r['decision']}']);
  @override
  Future<void> publish(String klass, {bool reopen = false}) async {
    published = !reopen;
  }

  @override
  Future<Line> promote(String klass, String? next, String? again) async {
    sent.add((next, again));
    return {'passed': 1, 'repeat': 1};
  }
}

class _Quizzes extends Quizzes {
  _Quizzes({this.teacher = false});
  final bool teacher;
  final sent = <Object?>[];
  bool done = false;

  @override
  Future<Line> open(String item, [String? student]) async => {
    'id': item,
    'title': 'Quiz de géographie',
    'body': '',
    'teacher': teacher,
    'max': 3,
    'count': 2,
    'left': done ? 0 : 1,
    'over': done,
    'done': done,
    'score': done ? 1 : null,
    'locked': true,
    'now': DateTime.now().toUtc().toIso8601String(),
    'questions': [
      {
        'id': 'q1',
        'kind': 'one',
        'body': 'Où est Bunia ?',
        'choices': ['Ituri', 'Kasaï'],
        'points': 1,
        if (done || teacher) ...{
          'answer': [0],
          'why': 'Bunia est le chef-lieu.',
        },
        if (done) ...{
          'given': [0],
          'right': true,
        },
        if (teacher) 'good': 1,
      },
      {
        'id': 'q2',
        'kind': 'text',
        'body': 'Quel grand lac est à l’est ?',
        'choices': <String>[],
        'points': 2,
        if (done || teacher) 'answer': ['Albert'],
        if (done) ...{
          'given': ['Kivu'],
          'right': false,
        },
        if (teacher) 'good': 0,
      },
    ],
    'copies': teacher
        ? [
            {'id': 'a', 'name': 'Amani Exemple', 'score': 1},
            {'id': 'b', 'name': 'Baraka Exemple'},
          ]
        : <Line>[],
  };
  @override
  Future<Line> submit(String item, Line answers) async {
    sent.add(answers);
    done = true;
    return {'score': 1, 'max': 3, 'best': 1};
  }

  @override
  Future<void> save(Line values) async => sent.add(values);
  @override
  Future<void> again(String item, String student) async =>
      sent.add('encore $student');
  @override
  Future<void> fix(String question, List<Object> answer) async =>
      sent.add((question, answer.single));
}

Future<void> _open(WidgetTester tester, Widget page, double width) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: page));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}

void main() {
  test('les petites règles', () {
    expect(proposed(50), 'passed');
    expect(proposed('49.99'), 'repeat');
    expect(proposed(null), null);
    expect(clock(const Duration(seconds: 245)), '4:05');
    expect(clock(const Duration(seconds: -3)), '0:00');
    expect(
      questionProblem({
        'kind': 'one',
        'body': 'x',
        'choices': ['a', 'b'],
      }),
      'Touchez la bonne réponse.',
    );
    expect(
      questionProblem({
        'kind': 'text',
        'body': 'x',
        'answer': ['a'],
      }),
      null,
    );
    final day = SchoolDay.fromMap({
      'day': '2026-12-29',
      'lessons': [
        {
          'starts': '2026-12-29T05:30:00Z',
          'ends': '2026-12-29T06:20:00Z',
          'title': 'Maths',
          'with': 'Prof',
          'room': '',
        },
      ],
    });
    expect(day.lessons.single.title, 'Maths');
  });

  testWidgets('la direction remplit la semaine et voit un conflit', (
    tester,
  ) async {
    for (final width in [320.0, 1400.0]) {
      final plan = _Plan();
      await _open(tester, TimetablePage(plan: plan), width);
      expect(find.text('Maths'), findsOneWidget);
      expect(find.textContaining('Salle 1'), findsOneWidget);
      await _tap(tester, find.text('Ajouter un cours').at(width > 900 ? 1 : 0));
      await tester.tap(find.byType(DropdownButtonFormField<String>).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Maths · Prof Exemple').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(plan.sent, [(2, '08:20', '09:10', '')]);
      plan.busy = true;
      await _tap(tester, find.text('Maths'));
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Ce professeur a déjà un cours'),
        findsOneWidget,
      );
    }
  });

  testWidgets('l’élève lit son emploi du temps sans pouvoir le changer', (
    tester,
  ) async {
    await _open(tester, TimetablePage(plan: _Plan(manage: false)), 390);
    expect(find.text('Maths'), findsOneWidget);
    expect(find.text('Ajouter un cours'), findsNothing);
    await _tap(tester, find.text('Lun'));
    expect(find.text('Pas de cours ce jour-là.'), findsOneWidget);
  });

  testWidgets('la délibération : proposer, publier, faire passer', (
    tester,
  ) async {
    for (final width in [320.0, 1100.0]) {
      final plan = _Plan();
      await _open(
        tester,
        YearEndPage(
          plan: plan,
          classes: const [
            {'id': 'k', 'name': '7e'},
          ],
          years: const [
            {
              'id': 'y',
              'name': '2026-2027',
              'starts_on': '2026-09-01',
              'ends_on': '2027-07-02',
            },
          ],
        ),
        width,
      );
      expect(find.text('62,5 %'), findsOneWidget);
      expect(find.text('Publier les décisions'), findsNothing);
      await _tap(tester, find.text('Proposer selon les points'));
      expect(find.text('Reprend l’année'), findsOneWidget);
      await _tap(tester, find.text('Enregistrer les décisions'));
      expect(plan.sent.single, ['a passed', 'b repeat']);
      await _tap(tester, find.text('Publier les décisions'));
      await tester.tap(find.text('Publier'));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Faire passer la classe'));
      await tester.tap(find.byType(DropdownButtonFormField<String>).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('8e · 2027').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(plan.sent.last, ('n8', 'n7'));
    }
  });

  testWidgets('l’élève répond au quiz puis lit la correction', (tester) async {
    for (final width in [320.0, 1000.0]) {
      final quizzes = _Quizzes();
      await _open(tester, QuizPage(item: 'i', quizzes: quizzes), width);
      expect(find.text('Bunia est le chef-lieu.'), findsNothing);
      await _tap(tester, find.text('Ituri'));
      await tester.enterText(find.byType(TextField), 'Kivu');
      await _tap(tester, find.text('Rendre le quiz'));
      expect(
        find.text('Tu as répondu à toutes les questions.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Rendre'));
      await tester.pumpAndSettle();
      expect(quizzes.sent.single, {
        'q1': [0],
        'q2': ['Kivu'],
      });
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('Juste'), findsOneWidget);
      expect(find.text('Faux'), findsOneWidget);
      expect(find.text('Bunia est le chef-lieu.'), findsOneWidget);
    }
  });

  testWidgets('le professeur lit les résultats et redonne un essai', (
    tester,
  ) async {
    final quizzes = _Quizzes(teacher: true);
    await _open(tester, QuizPage(item: 'i', quizzes: quizzes), 390);
    expect(find.text('1 copie(s) sur 2'), findsOneWidget);
    expect(find.text('Réussie par 1 sur 1'), findsOneWidget);
    await _tap(tester, find.byIcon(Icons.replay_rounded).first);
    await tester.tap(find.text('Donner'));
    await tester.pumpAndSettle();
    expect(quizzes.sent, ['encore a']);
    await _tap(tester, find.text('Corriger la bonne réponse').first);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Kasaï'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(quizzes.sent.last, ('q1', 1));
  });

  testWidgets('le professeur écrit une question et envoie le quiz', (
    tester,
  ) async {
    final quizzes = _Quizzes();
    await _open(
      tester,
      QuizEditorPage(
        quizzes: quizzes,
        classes: const [
          {
            'id': 'k',
            'name': '7e',
            'subjects': [
              {'id': 'm', 'name': 'Maths'},
            ],
          },
        ],
      ),
      320,
    );
    await tester.enterText(find.byType(TextField), 'Calcul');
    await _tap(tester, find.text('Ajouter une question'));
    await tester.enterText(find.byType(TextField).first, '2 + 2 ?');
    await tester.enterText(find.byType(TextField).at(1), '3');
    await tester.enterText(find.byType(TextField).at(2), '4');
    await _tap(tester, find.text('Garder la question'));
    expect(find.text('Touchez la bonne réponse.'), findsOneWidget);
    await _tap(tester, find.byTooltip('Bonne réponse').at(1));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Garder la question'));
    await _tap(tester, find.text('Envoyer à la classe'));
    final sent = quizzes.sent.single! as Line;
    expect(sent['p_title'], 'Calcul');
    expect(sent['p_publish'], true);
    expect((sent['p_questions'] as List).single, {
      'kind': 'one',
      'body': '2 + 2 ?',
      'choices': ['3', '4'],
      'answer': [1],
      'points': 1,
      'why': '',
    });
  });
}
