import 'package:colombe/screens/lesson_page.dart';
import 'package:colombe/screens/themes_page.dart';
import 'package:colombe/services/call_history.dart';
import 'package:colombe/services/lesson.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/widgets/nuit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NuitTheme.choice.value = NuitTheme.all.first;
  });

  test('les couleurs suivent le thème choisi, et le choix est gardé', () async {
    expect(Nuit.ink.toARGB32(), 0xFF090D18);
    final neon = NuitTheme.find('neon');
    await NuitTheme.choose(neon);
    expect(Nuit.ink.toARGB32(), neon.ink.toARGB32());
    expect(Nuit.aqua.withValues(alpha: .5).r, neon.accent.r);
    expect(
      colombeTheme().colorScheme.primary.toARGB32(),
      neon.accent.toARGB32(),
    );
    NuitTheme.choice.value = NuitTheme.all.first;
    await NuitTheme.load();
    expect(NuitTheme.now.id, 'neon');
    expect(NuitTheme.find('disparu').id, 'nuit');
  });

  test('le texte reste lisible dans chaque thème', () {
    for (final p in NuitTheme.all) {
      NuitTheme.choice.value = p;
      for (final ground in [p.ink, p.panel, p.card, p.raised]) {
        expect(_contrast(Nuit.fort, ground), greaterThan(10), reason: p.id);
        for (final color in [Nuit.alerte, Nuit.attention, Nuit.bon]) {
          expect(_contrast(color, ground), greaterThan(4.5), reason: p.id);
        }
        for (final color in Nuit.cycle) {
          expect(
            _contrast(Nuit.tint(color, .4), ground),
            greaterThan(p.light ? 4.5 : 3),
            reason: '${p.id} $color',
          );
        }
        expect(_contrast(p.soft, ground), greaterThan(4.5), reason: p.id);
        expect(_contrast(p.accent, ground), greaterThan(4.5), reason: p.id);
      }
      expect(_contrast(Colors.white, p.main), greaterThan(4.4), reason: p.id);
      expect(_contrast(Colors.white, p.main2), greaterThan(4.4), reason: p.id);
      expect(_contrast(p.ink, p.accent), greaterThan(6.5), reason: p.id);
    }
    NuitTheme.choice.value = NuitTheme.all.first;
  });

  testWidgets('la galerie montre les thèmes et applique celui touché', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: colombeTheme(), home: const ThemesPage()),
    );
    expect(find.text('C’est ton thème actuel'), findsOneWidget);
    await tester.ensureVisible(find.text('Galaxie'));
    await tester.pump();
    await tester.tap(find.text('Galaxie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appliquer ce thème'));
    await tester.pumpAndSettle();
    expect(NuitTheme.now.id, 'galaxie');
    expect(tester.takeException(), isNull);
  });

  Map<String, dynamic> lesson(List<String> kinds) => {
    'title': 'Le cycle de l’eau',
    'intro': 'L’eau voyage.',
    'screens': [
      for (final kind in kinds)
        {
          'title': 'Écran $kind',
          'text': 'Une phrase.',
          'kind': kind,
          'items': [
            for (var i = 1; i <= 5; i++)
              {
                'label': 'Évaporation $i',
                'detail': 'Le soleil chauffe l’eau du fleuve.',
                'value': i * 10,
              },
          ],
        },
    ],
    'question': {
      'ask': 'Qui chauffe l’eau ?',
      'choices': ['La lune', 'Le soleil', 'Le vent'],
      'right': 1,
      'why': 'Le soleil donne la chaleur.',
    },
  };

  testWidgets('chaque dessin tient sur un petit téléphone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const kinds = [
      'etapes',
      'cycle',
      'schema',
      'barres',
      'comparaison',
      'formule',
      'frise',
      'inconnu',
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: colombeTheme(),
        home: LessonView(Lesson.read('Géographie', lesson(kinds))),
      ),
    );
    for (final kind in kinds) {
      await tester.pumpAndSettle();
      expect(find.text('Écran $kind'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: kind);
      await tester.tap(find.text('Suivant'));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Le soleil'));
    await tester.pumpAndSettle();
    expect(find.text('Bravo, c’est juste !'), findsOneWidget);
  });

  test('une leçon est gardée, une leçon vide est refusée', () async {
    await Lesson.read('Géographie', lesson(['cycle'])).keep('u');
    await Lesson.read('Géographie', lesson(['cycle'])).keep('u');
    expect((await Lesson.saved('u')).single.title, 'Le cycle de l’eau');
    expect(await Lesson.saved('autre'), isEmpty);
    expect(() => Lesson.read('Maths', {'title': 'X'}), throwsFormatException);
  });

  test('les appels qui se suivent sont regroupés', () {
    CallEntry call(String talk, String status, int minute) => CallHistory.read({
      'conversation': talk,
      'title': 'Rose',
      'status': status,
      'mine': false,
      'video': false,
      'group': false,
      'at': DateTime(2026, 12, 27, 10, minute).toIso8601String(),
    });
    final rows = CallHistory.grouped([
      call('a', 'missed', 9),
      call('a', 'missed', 8),
      call('a', 'answered', 7),
      call('b', 'missed', 6),
    ]);
    expect(rows.map((r) => r.times), [2, 1, 1]);
  });
}
