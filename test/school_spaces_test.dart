import 'package:colombe/screens/call_pages.dart';
import 'package:colombe/screens/help_page.dart';
import 'package:colombe/services/lock_service.dart';
import 'package:colombe/services/status_service.dart';
import 'package:colombe/widgets/school_spaces.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime(2026, 12, 24, 10);
  const items = [
    {
      'id': 'a',
      'kind': 'assignment',
      'title': 'Fractions',
      'subject_id': 'm',
      'max_points': 20,
      'due_at': '2026-12-28T10:00:00',
    },
    {
      'id': 'b',
      'kind': 'assignment',
      'title': 'Rédaction',
      'subject_id': 'f',
      'max_points': 10,
      'due_at': '2026-12-20T10:00:00',
    },
    {
      'id': 'c',
      'kind': 'assignment',
      'title': 'Page 12',
      'subject_id': 'm',
      'max_points': 10,
      'due_at': '2026-12-20T10:00:00',
    },
    {
      'id': 'd',
      'kind': 'timetable',
      'title': 'Leçon',
      'subject_id': 'm',
      'starts_at': '2026-12-25T08:30:00',
      'created_by': 'prof',
    },
  ];
  const subjects = [
    {'id': 'm', 'name': 'Maths'},
    {'id': 'f', 'name': 'Français'},
  ];
  const answers = [
    {'item_id': 'c', 'student_id': 'e', 'score': 7, 'graded_at': '2026-12-21'},
  ];
  const attendance = [
    {'day': '2026-12-01', 'status': 'present'},
    {'day': '2026-12-02', 'status': 'absent'},
    {'day': '2026-12-03', 'status': 'late'},
    {'day': '2026-12-04', 'status': 'present'},
  ];

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SpacePage(title: 'Essai', child: child),
      ),
    );
  }

  test('les chiffres viennent des vraies notes', () {
    expect(averageOf(answers, items), 14);
    expect(averageOf(const [], items), isNull);
    expect(presenceOf(attendance), .75);
    expect(presenceOf(const []), isNull);
    expect(homeworkState(items[0], null, now), HomeworkState.todo);
    expect(homeworkState(items[1], null, now), HomeworkState.late);
    expect(homeworkState(items[2], answers[0], now), HomeworkState.graded);
  });

  testWidgets('tableau de bord', (tester) async {
    await show(
      tester,
      StudentDashboard(
        items: items,
        submissions: answers,
        attendance: attendance,
        subjects: subjects,
        now: now,
      ),
    );
    expect(find.text('14/20'), findsNWidgets(2));
    expect(find.text('75 %'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('devoirs : les filtres trient', (tester) async {
    Object? opened;
    await show(
      tester,
      HomeworkView(
        items: items,
        submissions: answers,
        subjects: subjects,
        now: now,
        onOpen: (row) => opened = row['id'],
      ),
    );
    expect(find.text('Tous 3'), findsOneWidget);
    await tester.tap(find.text('En retard 1'));
    await tester.pumpAndSettle();
    expect(find.text('Français · Rédaction'), findsOneWidget);
    expect(find.text('Maths · Fractions'), findsNothing);
    await tester.tap(find.text('Français · Rédaction'));
    expect(opened, 'b');
  });

  testWidgets('présences et cours', (tester) async {
    await show(tester, AttendanceView(attendance: attendance, now: now));
    expect(find.text('décembre 2026'), findsOneWidget);
    await tester.tap(find.byTooltip('Mois suivant'));
    await tester.pumpAndSettle();
    expect(find.text('janvier 2027'), findsOneWidget);
    await show(
      tester,
      CoursesView(items: items, subjects: subjects, now: now, onOpen: (_) {}),
    );
    expect(find.text('📚 Maths · Leçon'), findsOneWidget);
    await tester.tap(find.text('24'));
    await tester.pumpAndSettle();
    expect(find.text('📅 Aucun cours programmé.'), findsOneWidget);
  });

  testWidgets('aide et rôles s’affichent', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: HelpPage()));
    await tester.tap(find.text('Les rôles'));
    await tester.pumpAndSettle();
    expect(find.text('5. 👪 Le parent'), findsOneWidget);
  });

  test('verrou : bon code, mauvais code, trop d’essais', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await LockService.enabled('u'), isFalse);
    await expectLater(LockService.set('u', '12a'), throwsArgumentError);
    await LockService.set('u', '123456');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('colombe_lock_u'), isNot(contains('123456')));
    expect(await LockService.check('u', '123456'), isTrue);
    for (var i = 0; i < LockService.attempts; i++) {
      expect(await LockService.check('u', '000000'), isFalse);
    }
    expect(await LockService.blocked('u'), isTrue);
    expect(await LockService.enabled('autre'), isFalse);
  });

  test('un appel sans image est reconnu', () {
    expect(isAudioOffer({'sdp': 'v=0\r\nm=audio 9'}), isTrue);
    expect(isAudioOffer({'sdp': 'm=audio 9\r\nm=video 9'}), isFalse);
    expect(isAudioOffer(null), isFalse);
  });

  test('statuts : les miens, puis les nouveaux, puis les vus', () {
    StatusItem item(String user, int hour, {bool seen = false}) => StatusItem(
      id: '$user$hour',
      userId: user,
      name: user,
      kind: 'text',
      body: 'x',
      createdAt: DateTime(2026, 12, 24, hour),
      mine: user == 'moi',
      seen: seen,
    );
    final threads = groupStatuses([
      item('vu', 9, seen: true),
      item('neuf', 8),
      item('neuf', 7, seen: true),
      item('moi', 6, seen: true),
    ]);
    expect(threads.map((t) => t.last.userId), ['moi', 'neuf', 'vu']);
    expect(threads[1].firstUnseen, 1);
  });
}
