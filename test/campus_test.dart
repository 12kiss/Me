import 'package:colombe/screens/campus_page.dart';
import 'package:colombe/services/campus.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Line _lesson(String id, String title, {bool published = true}) => {
  'id': id,
  'title': title,
  'body': 'Une variable garde une valeur.',
  'resource_url': null,
  'object_path': null,
  'minutes': 12,
  'position': 0,
  'published': published,
  'school_lesson_progress': <Line>[],
};

class _Campus extends Campus {
  _Campus() : super('e');
  final lessons = [
    _lesson('l1', 'Les variables'),
    _lesson('l2', 'Les boucles'),
    _lesson('l3', 'Les fonctions', published: false),
  ];
  final calls = <String>[];
  bool refuse = false;

  @override
  String get me => 'moi';
  @override
  Future<List<Line>> courses() async => [
    {
      'id': 'c',
      'title': 'Algorithmique et structures de données',
      'about': 'Penser comme un programme.',
      'credits': 6,
      'published': true,
      'class_id': 'k',
      'subject_id': 's',
      'lessons': 2,
      'done': 0,
      'unread': 3,
    },
  ];
  @override
  Future<List<Line>> rows(String table) async => switch (table) {
    'school_classes' => [
      {'id': 'k', 'name': 'L1 Informatique', 'faculty_id': 'f'},
    ],
    'school_subjects' => [
      {'id': 's', 'name': 'Informatique'},
    ],
    'school_faculties' => [
      {'id': 'f', 'name': 'Faculté des sciences'},
    ],
    'school_library' => [
      {
        'id': 'b',
        'title': 'Introduction aux algorithmes',
        'author': 'Exemple',
        'kind': 'book',
        'published': true,
      },
    ],
    _ => <Line>[],
  };
  @override
  Future<List<Line>> modules(String course) async => [
    {'id': 'm', 'title': 'Les bases', 'position': 0, 'school_lessons': lessons},
  ];
  @override
  Future<List<Line>> homework(String course) async => [
    {
      'id': 'd',
      'title': 'TP 1',
      'published': true,
      'max_attempts': 2,
      'due_at': '2026-12-30T10:00:00Z',
    },
  ];
  @override
  Future<List<Line>> people(String course) async => [
    {'id': 'p', 'role': 'teacher', 'name': 'Prof Exemple', 'seen': null},
    {'id': 'moi', 'role': 'student', 'name': 'Amina', 'seen': null},
    {
      'id': 'x',
      'role': 'student',
      'name': 'Samuel',
      'seen': '2026-12-28T12:00:00Z',
    },
  ];
  @override
  Future<List<Line>> members() async => [
    {'user_id': 'p', 'role': 'teacher', 'name': 'Prof Exemple'},
    {'user_id': 'x', 'role': 'student', 'name': 'Samuel'},
    {'user_id': 'a', 'role': 'admin', 'name': 'Direction'},
  ];
  @override
  Future<void> done(String lesson, bool value) async {
    if (refuse) throw Exception('new row violates row-level security policy');
    calls.add('$lesson $value');
  }

  @override
  Future<void> permit(
    String user,
    String permission,
    String effect, {
    String? classId,
    String? faculty,
  }) async => calls.add('$user $permission $effect $classId $faculty');
  @override
  Stream<List<Line>> messages(String course) => Stream.value([
    {
      'id': 'g2',
      'sender_id': 'moi',
      'body': 'Merci',
      'created_at': '2026-12-28T11:00:00Z',
    },
    {
      'id': 'g1',
      'sender_id': 'p',
      'body': 'Bienvenue au cours',
      'created_at': '2026-12-28T10:00:00Z',
    },
  ]);
  @override
  Future<void> read(String course) async => calls.add('lu');
  @override
  Future<Line> journal() async => {
    'intact': true,
    'rows': [
      {
        'action': 'courses.insert',
        'who': 'Prof Exemple',
        'at': '2026-12-28T10:00:00Z',
      },
      {'action': 'chose.inconnue', 'who': '', 'at': null},
    ],
  };
}

void main() {
  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(key: UniqueKey(), theme: colombeTheme(), home: page),
    );
    await tester.pumpAndSettle();
  }

  test('les erreurs de la base deviennent des phrases', () {
    expect(campusError(Exception('attempts_reached')), contains('remises'));
    expect(campusError(Exception('row-level security')), contains('rôle'));
    expect(campusError(Exception('?')), isNot(contains('?')));
    expect(courseProgress({'lessons': 0, 'done': 0}), 0);
    expect(courseProgress({'lessons': 4, 'done': 1}), .25);
  });

  testWidgets('un étudiant suit un cours et termine une leçon', (tester) async {
    final campus = _Campus();
    await show(tester, CampusPage(campus: campus, role: 'student'));
    expect(find.text('Ma progression'), findsOneWidget);
    expect(find.text('Faculté des sciences'), findsOneWidget);
    expect(find.text('Permissions'), findsNothing);
    await tester.tap(find.text('Algorithmique et structures de données'));
    await tester.pumpAndSettle();
    expect(find.text('Ajouter un module'), findsNothing);
    expect(find.text('Suivi'), findsNothing);
    await tester.tap(find.text('Les variables'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('J’ai terminé cette leçon'));
    await tester.pumpAndSettle();
    expect(campus.calls, ['l1 true']);
    expect(find.text('Leçon terminée'), findsOneWidget);
    campus.refuse = true;
    await tester.tap(find.text('Leçon suivante'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('J’ai terminé cette leçon'));
    await tester.pumpAndSettle();
    expect(find.text('Leçon terminée'), findsNothing);
    expect(find.textContaining('rôle'), findsOneWidget);
  });

  testWidgets('le canal montre qui parle et qui a lu', (tester) async {
    final campus = _Campus();
    final course = (await campus.courses()).first;
    await show(
      tester,
      CampusCoursePage(campus: campus, role: 'student', course: course),
    );
    await tester.ensureVisible(find.text('Canal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Canal'));
    await tester.pumpAndSettle();
    expect(find.text('Prof Exemple'), findsOneWidget);
    expect(find.textContaining('Vu par 1'), findsOneWidget);
    expect(campus.calls, ['lu']);
    await tester.ensureVisible(find.text('Devoirs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Devoirs'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Remises possibles : 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('la direction règle les permissions et lit le journal', (
    tester,
  ) async {
    final campus = _Campus();
    await show(tester, CampusPage(campus: campus, role: 'admin'));
    await tester.tap(find.text('Permissions'));
    await tester.pumpAndSettle();
    expect(find.text('Direction'), findsNothing);
    await tester.tap(find.text('Prof Exemple'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refusé').first);
    await tester.pumpAndSettle();
    expect(campus.calls, ['p content.publish deny null null']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Samuel'));
    await tester.pumpAndSettle();
    // Un élève ne reçoit jamais un pouvoir du personnel.
    expect(find.text('Autorisé'), findsNothing);
    expect(find.text('Corriger et noter'), findsNothing);
    await show(tester, JournalPage(campus: campus));
    expect(find.text('Journal intact'), findsOneWidget);
    expect(find.text('Cours : ajout'), findsOneWidget);
    for (final page in [
      LibraryPage(campus: campus, role: 'admin'),
      FacultiesPage(campus: campus),
      CampusCoursePage(
        campus: campus,
        role: 'teacher',
        course: (await campus.courses()).first,
      ),
    ]) {
      await show(tester, page);
      expect(tester.takeException(), isNull);
    }
    await tester.drag(find.text('Leçons'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suivi'));
    await tester.pumpAndSettle();
    expect(find.text('0 / 2'), findsNWidgets(2));
  });
}
