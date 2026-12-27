import 'package:colombe/screens/calendar_page.dart';
import 'package:colombe/services/calendar.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/services/language_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _now = DateTime(2026, 12, 27, 9);

Map<String, dynamic> _raw() {
  String at(int day, int hour) =>
      DateTime(2026, 12, day, hour).toUtc().toIso8601String();
  return {
    'me': 'moi',
    'roles': [
      {'school_id': 'e', 'role': 'student'},
    ],
    'subjects': [
      {'id': 'm', 'name': 'Maths'},
    ],
    'classes': [
      {'id': 'c', 'name': '6e A'},
    ],
    'submissions': [
      {'item_id': 'rendu', 'score': 16},
    ],
    'items': [
      for (final (id, kind, title, day, hour, school) in [
        ('cours', 'timetable', 'Les fractions', 27, 10, 'e'),
        ('devoir', 'assignment', 'Page 12', 27, 18, 'e'),
        ('rendu', 'assignment', 'Rédaction', 26, 18, 'e'),
        ('oublie', 'assignment', 'Dessin', 25, 8, 'e'),
        ('enfant', 'assignment', 'Devoir de mon enfant', 25, 9, 'autre'),
        ('annonce', 'announcement', 'Annonce', 27, 9, 'e'),
      ])
        {
          'id': id,
          'kind': kind,
          'title': title,
          'school_id': school,
          'subject_id': 'm',
          'class_id': 'c',
          'starts_at': at(day, hour),
          'due_at': at(day, hour),
          'max_points': 20,
          'body': 'Apporte ton cahier.',
        },
    ],
    'events': [
      {
        'id': 'fete',
        'title': 'Fête',
        'starts_at': at(26, 9),
        'ends_at': at(28, 9),
        'is_shared': true,
      },
    ],
    'tasks': [
      {
        'id': 't',
        'title': 'Boire de l’eau',
        'due_at': at(20, 7),
        'repeat': 'daily',
        'remind_minutes': 0,
        'done': [at(27, 7)],
      },
    ],
  };
}

class _Fake extends CalendarService {
  _Fake();
  final raw = _raw();
  final saved = <MyTask>[];
  final checked = <(DateTime, bool)>[];

  @override
  Future<CalendarData> load(DateTime month) async => CalendarData(raw);
  @override
  Future<void> save(MyTask task) async => saved.add(task);
  @override
  Future<void> check(MyTask task, DateTime at, bool done) async =>
      checked.add((at, done));
}

void main() {
  test('chaque jour montre ses cours, devoirs, événements et tâches', () {
    final data = CalendarData(_raw());
    final day = data.on(_now);
    expect(day.map((e) => e.title), [
      'Fête',
      'Boire de l’eau',
      'Les fractions',
      'Page 12',
    ]);
    expect(day[1].done, isTrue);
    expect(day[2].subject, 'Maths');
    expect(day[2].group, '6e A');
    expect(data.on(DateTime(2026, 12, 28)).map((e) => e.done), [false, false]);
    final before = data.on(DateTime(2026, 12, 25));
    expect(before.firstWhere((e) => e.id == 'oublie').late(_now), isTrue);
    expect(before.firstWhere((e) => e.id == 'enfant').late(_now), isFalse);
    final work = data
        .on(DateTime(2026, 12, 26))
        .firstWhere((e) => e.id == 'rendu');
    expect(entryState(work, work.late(_now))?.text, 'Note 16/20');
  });

  test('une tâche qui revient tombe les bons jours', () {
    MyTask task(String repeat, DateTime due) =>
        MyTask(title: 'x', due: due, repeat: repeat);
    final month = task(
      'monthly',
      DateTime.utc(2026, 1, 31, 12).toLocal(),
    ).times(DateTime.utc(2026, 2), DateTime.utc(2026, 5));
    expect(month.map((d) => d.toUtc().day), [28, 31, 30]);
    final week = task(
      'weekly',
      DateTime.utc(2020, 1, 1, 12).toLocal(),
    ).times(DateTime.utc(2026, 12), DateTime.utc(2027));
    expect(week.length, 5);
    expect(week.every((d) => d.toUtc().weekday == 3), isTrue);
    expect(
      task(
        'daily',
        DateTime.utc(2026, 12, 30, 12).toLocal(),
      ).times(DateTime.utc(2026, 12), DateTime.utc(2027)).length,
      2,
    );
    expect(
      task(
        'none',
        DateTime.utc(2026, 12, 30).toLocal(),
      ).times(DateTime.utc(2027), DateTime.utc(2028)),
      isEmpty,
    );
  });

  Future<_Fake> open(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fake = _Fake();
    await tester.pumpWidget(
      MaterialApp(
        theme: colombeTheme(),
        locale: const Locale('fr'),
        supportedLocales: LanguageService.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: CalendarPage(service: fake, now: () => _now),
      ),
    );
    await tester.pumpAndSettle();
    return fake;
  }

  for (final size in const [Size(320, 700), Size(1280, 800)]) {
    testWidgets('le calendrier tient sur un écran de ${size.width}', (
      tester,
    ) async {
      await open(tester, size);
      expect(find.text('Décembre 2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('détails d’un cours, puis une nouvelle tâche', (tester) async {
    final fake = await open(tester, const Size(430, 1400));
    await tester.tap(find.text('Les fractions'));
    await tester.pumpAndSettle();
    expect(find.text('Maths · 6e A'), findsOneWidget);
    expect(find.text('Apporte ton cahier.'), findsOneWidget);
    expect(find.text('Ouvrir dans l’école'), findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Remettre à faire').first);
    await tester.pumpAndSettle();
    expect(fake.checked.single.$2, isFalse);

    await tester.tap(find.text('Ajouter une tâche'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Acheter un cahier');
    await tester.tap(find.text('Chaque semaine'));
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(fake.saved.single.title, 'Acheter un cahier');
    expect(fake.saved.single.repeat, 'weekly');
    expect(fake.saved.single.remind, 30);
    expect(fake.saved.single.due, DateTime(2026, 12, 27, 10));
    expect(tester.takeException(), isNull);
  });
}
