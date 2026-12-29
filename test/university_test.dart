import 'package:colombe/screens/audio_lessons_page.dart';
import 'package:colombe/screens/university_page.dart';
import 'package:colombe/services/campus.dart';
import 'package:colombe/services/registry.dart';
import 'package:colombe/services/university.dart';
import 'package:colombe/widgets/lesson_audio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _University extends University {
  _University() : super('e');
  final sent = <Object?>[];
  String state = 'proposed', role = 'guide';

  @override
  Future<List<Line>> catalog() async => [
    {
      'id': 'c',
      'title': 'Réseaux informatiques',
      'about': '',
      'credits': 6,
      'class': 'L2 Informatique',
      'faculty': 'Sciences',
      'teacher': 'Prof Exemple',
      'seats': 30,
      'taken': 12,
      'status': null,
    },
    {
      'id': 'd',
      'title': 'Statistique',
      'about': '',
      'class': 'L1',
      'seats': 5,
      'taken': 5,
      'status': null,
    },
  ];
  @override
  Future<void> register(String course, bool on) async =>
      sent.add('$course $on');
  @override
  Future<Line> record(String student) async => {
    'name': 'Amani Exemple',
    'credits': 12,
    'validated': 6,
    'average': 11.25,
    'rows': [
      {
        'title': 'Algorithmique',
        'year': '2026-2027',
        'credits': 6,
        'score': 14,
        'validated': true,
        'session': 'first',
      },
      {
        'title': 'Analyse',
        'year': '2026-2027',
        'credits': 6,
        'score': 8.5,
        'validated': false,
        'session': 'second',
      },
    ],
  };
  @override
  Future<Line> desk(String course) async => {
    'open': true,
    'seats': 30,
    'credits': 6,
    'grades': true,
    'requests': [
      {'id': 'x', 'name': 'Baraka Exemple', 'status': 'pending'},
    ],
    'students': [
      {'id': 'a', 'name': 'Amani Exemple', 'idea': 12.5, 'published': false},
      {'id': 'b', 'name': 'Chance Exemple', 'published': false},
    ],
  };
  @override
  Future<void> decide(String course, String student, bool yes) async =>
      sent.add('$student $yes');
  @override
  Future<void> saveResults(
    String course,
    List<Line> rows,
    bool publish,
  ) async => sent.add((rows.single['student'], rows.single['score'], publish));
  @override
  Future<Line> theses() async => {
    'chief': false,
    'student': true,
    'teachers': [
      {'id': 'p', 'name': 'Prof Exemple'},
    ],
    'theses': <Line>[],
  };
  @override
  Future<void> saveThesis(
    String id,
    String title,
    String about,
    String? supervisor,
  ) async => sent.add((title, supervisor));
  @override
  Future<Line> thesis(String id) async => {
    'id': id,
    'title': 'Les réseaux en Ituri',
    'about': '',
    'state': state,
    'role': role,
    'student': 'Amani Exemple',
    'supervisor': 'Prof Exemple',
    'notes': [
      {
        'author': 'Amani Exemple',
        'body': 'Voici le chapitre 1',
        'path': 'e/t/a/123_chapitre.pdf',
        'created_at': '2026-12-28T10:00:00Z',
      },
    ],
  };
  @override
  Future<void> thesisState(
    String id,
    String state, {
    String? day,
    num? score,
  }) async {
    sent.add((state, score));
    this.state = state;
  }

  @override
  Future<void> thesisNote(
    String id,
    String thesis,
    String body,
    String? path,
  ) async => sent.add(body);
}

Future<void> _open(WidgetTester tester, Widget page, double width) async {
  tester.view.physicalSize = Size(width, 1500);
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
  test('le son d’une leçon change de nom avec chaque version', () {
    final sound = lessonSound({
      'id': 'l',
      'audio_path': 'e/l/p/1700_lecon.m4a',
      'audio_ms': 60000,
    }, 'audio_path')!;
    expect(sound['id'], 'lecon_l_1700');
    expect((sound['media'] as Map)['bucket'], 'school-files');
    expect(lessonSound({'id': 'l'}, 'audio_path'), null);
  });

  testWidgets('un étudiant choisit un cours et lit ses crédits', (
    tester,
  ) async {
    for (final width in [320.0, 1000.0]) {
      final university = _University();
      await _open(
        tester,
        PathPage(
          university: university,
          registry: const Registry('e'),
          student: 'a',
        ),
        width,
      );
      expect(find.text('Complet'), findsOneWidget);
      await _tap(tester, find.text('M’inscrire'));
      expect(university.sent, ['c true']);
      await _tap(tester, find.text('Mes crédits'));
      expect(find.text('6 / 12'), findsOneWidget);
      expect(find.textContaining('deuxième session'), findsOneWidget);
    }
  });

  testWidgets('le professeur accepte une demande et publie les notes', (
    tester,
  ) async {
    for (final width in [320.0, 1000.0]) {
      final university = _University();
      await _open(
        tester,
        CourseDeskPage(university: university, course: 'c', title: 'Réseaux'),
        width,
      );
      await _tap(tester, find.byTooltip('Accepter'));
      expect(university.sent, ['x true']);
      await _tap(tester, find.text('Prendre 12,5'));
      await _tap(tester, find.text('Publier les résultats'));
      await tester.tap(find.text('Publier'));
      await tester.pumpAndSettle();
      expect(university.sent.last, ('a', 12.5, true));
    }
  });

  testWidgets('un mémoire : proposer, suivre, noter', (tester) async {
    final university = _University();
    await _open(
      tester,
      ThesesPage(university: university, campus: const Campus('e')),
      320,
    );
    await _tap(tester, find.text('Proposer un sujet'));
    await tester.enterText(find.byType(TextFormField).first, 'Les réseaux');
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(university.sent.single, ('Les réseaux', null));
    await _open(
      tester,
      ThesisPage(university: university, campus: const Campus('e'), id: 't'),
      320,
    );
    expect(find.text('chapitre.pdf'), findsOneWidget);
    expect(find.text('Déposer le mémoire'), findsNothing);
    await _tap(tester, find.text('Accepter le sujet'));
    expect(university.sent.last, ('accepted', null));
    await tester.enterText(find.byType(TextField), 'Très bien');
    await _tap(tester, find.text('Envoyer'));
    expect(university.sent.last, 'Très bien');
    university
      ..role = 'chef'
      ..state = 'submitted';
    await _open(
      tester,
      ThesisPage(university: university, campus: const Campus('e'), id: 't'),
      1000,
    );
    await _tap(tester, find.text('Noter la défense'));
    await tester.enterText(find.byType(TextFormField).last, '15');
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(university.sent.last, ('defended', 15));
  });

  testWidgets('les leçons audio s’ouvrent aussi sans Internet', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await _open(
      tester,
      AudioLessonsPage(
        fetch: () async => [
          {
            'id': 'l',
            'title': 'Les fractions',
            'course': 'Maths',
            'audio_path': 'e/l/p/1_lecon.m4a',
            'audio_ms': 60000,
          },
        ],
      ),
      320,
    );
    expect(find.text('Maths · Les fractions'), findsOneWidget);
    await _open(
      tester,
      AudioLessonsPage(fetch: () async => throw Exception('réseau')),
      320,
    );
    expect(find.text('Sans Internet'), findsOneWidget);
    expect(find.text('Maths · Les fractions'), findsOneWidget);
  });
}
