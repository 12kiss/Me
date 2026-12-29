import 'package:colombe/screens/campus_page.dart';
import 'package:colombe/screens/forum_page.dart';
import 'package:colombe/screens/live_room_page.dart';
import 'package:colombe/screens/replay_page.dart';
import 'package:colombe/services/campus.dart';
import 'package:colombe/services/live_class.dart';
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
  bool host = false, open = true;
  final door = <String>[];
  int here = 0;
  @override
  Future<String> knock(String session) async =>
      door.isEmpty ? 'in' : door.removeAt(0);
  @override
  Future<void> waiting(String session, bool on) async => calls.add('porte $on');
  @override
  Future<void> admit(String session, [String? user]) async =>
      calls.add('entre ${user ?? 'tous'}');
  @override
  Future<void> groups(String session, int count) async =>
      calls.add('groupes $count');
  @override
  Future<List<Line>> captions(String session, String lang, int after) async => [
    {
      'id': 1,
      'body': 'Bonjour la classe',
      'words': lang == 'fr' ? null : 'Habari darasa',
      'same': lang == 'fr',
    },
  ];
  @override
  Future<List<Line>> forum(String course, String query, int offset) async => [
    {
      'id': 'q',
      'title': 'Comment trier une liste ?',
      'author': 'Amina Exemple',
      'answers': 1,
      'solved': true,
      'created_at': '2026-12-28T10:00:00Z',
    },
  ];
  @override
  Future<Line> question(String id) async => {
    'id': id,
    'title': 'Comment trier une liste ?',
    'body': '',
    'author': 'Amina Exemple',
    'mine': true,
    'guide': false,
    'solved_by': 'a',
    'created_at': '2026-12-28T10:00:00Z',
    'answers': [
      {
        'id': 'a',
        'body': 'Avec sort.',
        'author': 'Prof Exemple',
        'teacher': true,
        'mine': false,
        'thanks': 2,
        'thanked': false,
        'created_at': '2026-12-28T10:00:00Z',
      },
    ],
  };
  @override
  Future<void> forumAct(String act, String question, [String? answer]) async =>
      calls.add('$act $answer');
  @override
  Future<void> answer(String id, String question, String body) async =>
      calls.add('réponse $body');
  List<Line> sessions = [];
  @override
  Future<List<Line>> lives(String course) async => sessions;
  @override
  Future<Line> live(String session, String act, [String? user]) async {
    calls.add('$act ${user ?? ''}'.trim());
    return {'url': 'wss://exemple', 'token': 't', 'host': host, 'group': here};
  }

  @override
  Future<Line> beat(String session) async => {
    'open': open,
    'hand': false,
    'talking': false,
    'here': 2,
    'group': here,
    'groups': 2,
  };
  @override
  Future<void> hand(String session, bool up) async => calls.add('main $up');
  @override
  Future<List<Line>> livePeople(String session) async => [
    {
      'id': 'x',
      'name': 'Samuel',
      'minutes': 12,
      'hand': true,
      'talking': false,
      'came': true,
      'here': true,
    },
    {
      'id': 'y',
      'name': 'Nadia',
      'minutes': 0,
      'came': false,
      'here': false,
      'waiting': door.isNotEmpty,
    },
  ];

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

class _Room extends LiveClass {
  @override
  LiveState state = LiveState.joining;
  @override
  bool canTalk = false, mic = false, camera = false, screen = false;
  @override
  bool get silent => false;
  @override
  Widget? view() => null;
  void tell() => notifyListeners();
  @override
  Future<void> join(String url, String token) async {
    state = LiveState.open;
    notifyListeners();
  }

  @override
  Future<void> setMic(bool on) async {
    mic = on;
    notifyListeners();
  }

  @override
  Future<void> setCamera(bool on) async => camera = on;
  @override
  Future<bool> setScreen(BuildContext context, bool on) async => screen = on;
  @override
  Future<void> hear() async {}
  @override
  Future<void> leave() async {}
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
    await tester.drag(find.text('Leçons'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suivi'));
    await tester.pumpAndSettle();
    expect(find.text('0 / 2'), findsNWidgets(2));
  });

  testWidgets('un élève regarde le direct et demande la parole', (
    tester,
  ) async {
    final campus = _Campus(), room = _Room();
    await show(
      tester,
      LiveRoomPage(campus: campus, session: 'v', title: 'Boucles', room: room),
    );
    expect(find.text('En direct'), findsOneWidget);
    expect(find.byTooltip('Ouvrir mon micro'), findsNothing);
    expect(find.byTooltip('Ouvrir ma caméra'), findsNothing);
    expect(find.byTooltip('Terminer le direct'), findsNothing);
    await tester.tap(find.byTooltip('Lever la main'));
    await tester.pumpAndSettle();
    expect(campus.calls, ['join', 'main true']);
    // Le professeur donne le micro : il s'ouvre seulement si l'élève le veut.
    room.canTalk = true;
    room.tell();
    await tester.pumpAndSettle();
    expect(room.mic, isFalse);
    await tester.tap(find.byTooltip('Ouvrir mon micro'));
    await tester.pumpAndSettle();
    expect(room.mic, isTrue);
    campus.open = false;
    await tester.pump(const Duration(seconds: 26));
    await tester.pumpAndSettle();
    expect(find.text('Le direct est terminé'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('le professeur donne le micro, puis termine', (tester) async {
    final campus = _Campus()..host = true, room = _Room()..canTalk = true;
    await show(
      tester,
      LiveRoomPage(campus: campus, session: 'v', title: 'Boucles', room: room),
    );
    expect(room.mic, isTrue);
    expect(room.camera, isFalse);
    await tester.tap(find.byTooltip('La classe'));
    await tester.pumpAndSettle();
    expect(find.text('Demande la parole'), findsOneWidget);
    expect(find.text('Nadia'), findsNothing);
    await tester.tap(find.byTooltip('Donner le micro'));
    await tester.pumpAndSettle();
    expect(campus.calls, ['join', 'talk x']);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Terminer le direct'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terminer'));
    await tester.pumpAndSettle();
    expect(campus.calls.last, 'end');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('le cours montre le direct, et la présence après', (
    tester,
  ) async {
    final campus = _Campus()
      ..sessions = [
        {
          'id': 'v',
          'title': 'Les boucles',
          'starts_at': '2026-12-28T10:00:00Z',
          'started_at': '2026-12-28T10:00:00Z',
          'ended_at': null,
        },
        {
          'id': 'w',
          'title': 'Révision',
          'starts_at': '2026-12-20T10:00:00Z',
          'started_at': '2026-12-20T10:00:00Z',
          'ended_at': '2026-12-20T11:00:00Z',
        },
      ];
    final course = (await campus.courses()).first;
    await show(
      tester,
      CampusCoursePage(campus: campus, role: 'student', course: course),
    );
    expect(find.text('Entrer dans le cours'), findsOneWidget);
    await tester.tap(find.text('Direct'));
    await tester.pumpAndSettle();
    expect(find.text('Révision'), findsOneWidget);
    expect(find.text('Programmer'), findsNothing);
    await show(tester, LivePresencePage(campus: campus, session: 'w'));
    expect(find.text('1 / 2 présents'), findsOneWidget);
    expect(find.text('12 min'), findsOneWidget);
    expect(find.text('Absent'), findsOneWidget);
  });

  testWidgets('à la porte, l’élève attend puis entre, et suit son groupe', (
    tester,
  ) async {
    final campus = _Campus()..door.addAll(['soon', 'waiting']), room = _Room();
    await tester.pumpWidget(
      MaterialApp(
        home: LiveRoomPage(
          campus: campus,
          session: 'v',
          title: 'Boucles',
          room: room,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Le cours va commencer'), findsOneWidget);
    expect(campus.calls, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('Tu es à la porte'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(campus.calls, ['join']);
    // Le professeur fait des groupes : l'élève change de salle tout seul.
    campus.here = 2;
    room.canTalk = true;
    await tester.pump(const Duration(seconds: 26));
    await tester.pumpAndSettle();
    expect(campus.calls, ['join', 'join']);
    expect(find.text('Groupe 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Sous-titres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kiswahili'));
    await tester.pumpAndSettle();
    expect(find.text('Habari darasa'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('le professeur garde la porte et fait des groupes', (
    tester,
  ) async {
    final campus = _Campus()..host = true, room = _Room()..canTalk = true;
    await show(
      tester,
      LiveRoomPage(campus: campus, session: 'v', title: 'Boucles', room: room),
    );
    campus.door.add('waiting');
    await tester.pump(const Duration(seconds: 6));
    await tester.tap(find.byTooltip('La classe'));
    await tester.pumpAndSettle();
    expect(find.text('1 personne(s) à la porte'), findsOneWidget);
    await tester.tap(find.text('Faire entrer'));
    await tester.pumpAndSettle();
    expect(campus.calls.last, 'entre y');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Petits groupes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(campus.calls.last, startsWith('groupes'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('les questions du cours, et le replay après un direct', (
    tester,
  ) async {
    final campus = _Campus();
    await show(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: ForumView(campus: campus, course: 'c'),
        ),
      ),
    );
    await tester.tap(find.text('Comment trier une liste ?'));
    await tester.pumpAndSettle();
    expect(find.text('Bonne réponse'), findsOneWidget);
    await tester.tap(find.text('Merci (2)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Merci à tous');
    await tester.ensureVisible(find.text('Répondre'));
    await tester.tap(find.text('Répondre'));
    await tester.pumpAndSettle();
    expect(campus.calls, ['thank a', 'réponse Merci à tous']);
    await show(
      tester,
      ReplayPage(
        campus: campus,
        live: const {
          'id': 'w',
          'title': 'Révision',
          'replay_url': 'https://exemple.com/v',
        },
        staff: false,
      ),
    );
    expect(find.text('Revoir le cours'), findsOneWidget);
    expect(find.text('Bonjour la classe'), findsOneWidget);
    expect(find.text('Ajouter un lien'), findsNothing);
    await tester.tap(find.text('Kiswahili'));
    await tester.pumpAndSettle();
    expect(find.text('Habari darasa'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
