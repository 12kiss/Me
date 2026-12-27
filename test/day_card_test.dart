import 'package:colombe/screens/school_hours_page.dart';
import 'package:colombe/services/calendar.dart';
import 'package:colombe/services/language_service.dart';
import 'package:colombe/services/school_day.dart';
import 'package:colombe/services/school_hours.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/services/weather.dart';
import 'package:colombe/widgets/day_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

var _now = DateTime(2026, 12, 28, 9, 35);
String _at(int day, int hour, [int minute = 0]) =>
    DateTime(2026, 12, day, hour, minute).toUtc().toIso8601String();

Map<String, dynamic> _school({String? off, String? child}) => {
  'school_id': 'e',
  'school': 'Institut Exemple',
  'klass': '6e A',
  'child': child,
  'day': '2026-12-28',
  'off': off,
  'starts': _at(28, 7, 30),
  'break_starts': _at(28, 10),
  'break_ends': _at(28, 10, 30),
  'ends': _at(28, 12, 30),
};

class _Agenda extends CalendarService {
  _Agenda(this.raw);
  Map<String, dynamic> raw;
  final checked = <String>[];
  @override
  Future<CalendarData> load(DateTime month) async => CalendarData(raw);
  @override
  Future<void> check(MyTask task, DateTime at, bool done) async =>
      checked.add('${task.id} $done');
}

class _Sky extends WeatherService {
  const _Sky({this.off = false});
  final bool off;

  @override
  Future<String?> place() async => 'bunia';
  @override
  Future<({bool off, Weather? weather})> load(String place) async => off
      ? (off: true, weather: null)
      : (
          off: false,
          weather: Weather('bunia', 'Bunia', [
            for (var i = 0; i < 12; i++)
              (
                at: DateTime(2026, 12, 28, 9 + i),
                degrees: 23.6 + i,
                sky: 'fair_day',
                rain: i == 5 ? 1.0 : 0.0,
              ),
          ]),
        );
}

Map<String, dynamic> _full() => {
  'me': 'moi',
  'roles': [
    {'school_id': 'e', 'role': 'student'},
  ],
  'days': [_school()],
  'items': [
    {
      'id': 'c',
      'kind': 'lesson',
      'title': 'Les fractions',
      'school_id': 'e',
      'starts_at': _at(28, 11),
    },
    {
      'id': 'd',
      'kind': 'assignment',
      'title': 'Page 12',
      'school_id': 'e',
      'due_at': _at(30, 18),
    },
  ],
  'events': [
    {
      'id': 'f',
      'title': 'Fête',
      'starts_at': _at(28, 15),
      'ends_at': _at(28, 17),
      'is_shared': true,
    },
  ],
  'tasks': [
    for (final (id, title, hour) in [
      ('t1', 'Appeler maman', 18),
      ('t2', 'Acheter un cahier', 19),
      ('t3', 'Ranger', 20),
    ])
      {'id': id, 'title': title, 'due_at': _at(28, hour)},
  ],
};

Future<DayCardState> _show(
  WidgetTester tester,
  CalendarService agenda, {
  WeatherService sky = const _Sky(),
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final key = GlobalKey<DayCardState>();
  await tester.pumpWidget(
    LanguageScope(
      code: 'fr',
      child: MaterialApp(
        theme: colombeTheme(),
        home: Scaffold(
          body: ListView(
            children: [
              DayCard(
                key: key,
                user: 'moi',
                name: 'David',
                service: agenda,
                weather: sky,
                now: () => _now,
                onCalendar: () {},
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
  return key.currentState!;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _now = DateTime(2026, 12, 28, 9, 35);
  });

  test('la journée d’école dit où l’on en est', () {
    final day = SchoolDay.fromMap(_school());
    SchoolMoment at(int hour, int minute) =>
        day.moment(DateTime(2026, 12, 28, hour, minute));
    expect(at(6, 0).now, 'Début des cours à 07:30');
    expect(at(6, 0).next, 'Dans 1 h 30');
    expect(at(9, 35).next, 'Récréation dans 25 min');
    expect(at(10, 0).now, 'C’est la récréation');
    expect(at(10, 5).next, 'Reprise dans 25 min');
    expect(at(12, 0).next, 'Fin des cours dans 30 min');
    expect(at(12, 30).now, 'Les cours sont finis');
    expect(
      SchoolDay.fromMap(_school(off: 'Noël')).moment(_now).now,
      'Pas de cours',
    );
  });

  test('les heures impossibles sont refusées avec des mots simples', () {
    SchoolHours rule(int starts, int ends, [List<(int, int)> p = const []]) =>
        SchoolHours(weekdays: {1, 2, 3}, starts: starts, ends: ends, pauses: p);
    expect(rule(450, 750, [(600, 630)]).problem, isNull);
    expect(rule(750, 450).problem, contains('fin des cours'));
    expect(rule(450, 750, [(740, 760)]).problem, contains('récréation'));
    expect(rule(450, 750, [(600, 630), (620, 640)]).problem, isNotNull);
    expect(rule(450, 750).daysText, 'Lun à Mer');
    final back = SchoolHours.fromMap({
      'id': 'x',
      ...rule(450, 750, [(600, 630)]).toMap('e'),
    });
    expect((back.starts, back.pauses.single), (450, (600, 630)));
  });

  test('une vieille copie de la météo n’est jamais montrée', () {
    final weather = Weather('bunia', 'Bunia', [
      (at: _now, degrees: 24, sky: 'rain', rain: 0),
    ]);
    expect(weather.at(_now)?.degrees, 24);
    expect(weather.at(_now.add(const Duration(hours: 3))), isNull);
    expect(skyOf('heavyrainshowersandthunder_day').words, 'Orage');
    expect(skyOf(null).words, 'Dehors');
  });

  for (final width in [320.0, 390.0, 700.0]) {
    testWidgets('tout le calendrier est dans Belle journée ($width)', (
      tester,
    ) async {
      final agenda = _Agenda(_full());
      await _show(tester, agenda, width: width);
      expect(find.text('Bonjour David'), findsOneWidget);
      expect(find.text('24°'), findsOneWidget);
      expect(find.textContaining('Pluie possible vers 14 h'), findsOneWidget);
      expect(find.textContaining('MET Norway'), findsOneWidget);
      expect(find.text('Récréation dans 25 min'), findsOneWidget);
      for (final title in ['Les fractions', 'Fête', 'Appeler maman']) {
        expect(find.textContaining(title), findsOneWidget);
      }
      expect(find.text('Page 12'), findsOneWidget);
      expect(find.text('Ranger'), findsNothing);
      await tester.tap(find.text('Tout voir'));
      await tester.pump();
      expect(find.text('Ranger'), findsOneWidget);
      await tester.tap(find.byTooltip('C’est fait').first);
      await tester.pump();
      expect(agenda.checked, ['t1 true']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('un événement à venir montre sa date', (tester) async {
    Map<String, dynamic> event(String id, String title, String at) => {
      'id': id,
      'title': title,
      'starts_at': at,
      'ends_at': at,
      'user_id': 'moi',
    };
    final agenda = _Agenda({
      'me': 'moi',
      'events': [
        event('b', 'Mariage', DateTime(2027, 1, 9, 14).toIso8601String()),
        event('a', 'Réunion', _at(29, 8, 30)),
        event('c', 'Trop loin', DateTime(2027, 3, 1).toIso8601String()),
      ],
      'tasks': [
        {'id': 't', 'title': 'Prier', 'due_at': _at(27, 6), 'repeat': 'daily'},
      ],
    });
    await _show(tester, agenda, sky: const _Sky(off: true), width: 320);
    expect(find.text('Lun 28/12'), findsOneWidget);
    expect(find.text('Mar\n29/12'), findsOneWidget);
    expect(find.text('Demain · 08:30'), findsOneWidget);
    expect(find.text('Sam\n09/01'), findsOneWidget);
    expect(find.text('Dans 12 jours · 14:00'), findsOneWidget);
    expect(find.text('Trop loin'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('un ajout au calendrier apparaît aussitôt', (tester) async {
    final agenda = _Agenda({});
    await _show(tester, agenda, sky: const _Sky(off: true));
    expect(find.text('Belle journée à toi.'), findsNothing);
    agenda.raw = _full();
    CalendarService.changes.value++;
    await tester.pump();
    await tester.pump();
    expect(find.text('Fête'), findsOneWidget);
    expect(find.textContaining('°'), findsNothing);
    expect(find.textContaining('MET'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('fermée jusqu’au lendemain, puis elle revient', (tester) async {
    final state = await _show(tester, _Agenda(_full()));
    await tester.tap(find.byTooltip('Fermer jusqu’à demain'));
    await tester.pump();
    expect(find.text('Fête'), findsNothing);
    state.toggle();
    await tester.pump();
    expect(find.text('Fête'), findsOneWidget);
    state.toggle();
    await tester.pump();
    _now = DateTime(2026, 12, 29, 7);
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(find.text('Page 12'), findsNothing);
    _now = DateTime(2026, 12, 30, 7);
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(find.textContaining('Page 12'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('la direction enregistre les horaires', (tester) async {
    tester.view.physicalSize = const Size(320, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SchoolHours? saved;
    await tester.pumpWidget(
      LanguageScope(
        code: 'fr',
        child: MaterialApp(
          theme: colombeTheme(),
          home: HoursEditorPage(
            classes: const {'c': '6e A'},
            save: (value) async => saved = value,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Sam'));
    await tester.tap(find.text('Ajouter une deuxième pause'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Enregistrer'));
    await tester.pump();
    expect(saved!.weekdays, {1, 2, 3, 4, 5, 6});
    expect(saved!.pauses.length, 2);
    expect(saved!.problem, isNull);
  });
}
