import 'package:colombe/services/language_service.dart';
import 'package:colombe/services/translations.dart';
import 'package:colombe/widgets/nuit.dart';
import 'package:colombe/widgets/school_orbit.dart';
import 'package:colombe/widgets/school_spaces.dart';
import 'package:colombe/widgets/voice_orb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('chaque langue proposée a ses menus', () {
    expect(LanguageService.languages.length, 20);
    for (final code in LanguageService.languages.keys) {
      if (code == 'fr') continue;
      expect(translations[code]?['Messages'], isNotEmpty, reason: code);
      expect(translations[code]?['École'], isNotEmpty, reason: code);
    }
  });

  testWidgets('chaque langue s’ouvre sans erreur', (t) async {
    for (final code in LanguageService.languages.keys) {
      await t.pumpWidget(
        MaterialApp(
          key: ValueKey(code),
          locale: LanguageService.systemLocale(code),
          supportedLocales: LanguageService.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (_, child) => LanguageScope(code: code, child: child!),
          home: Scaffold(
            appBar: AppBar(title: const GlowTitle('Messages')),
            body: const TextField(),
          ),
        ),
      );
      await t.pump();
      expect(t.takeException(), isNull, reason: code);
      expect(
        find.text(translations[code]?['Messages'] ?? 'Messages'),
        findsOneWidget,
        reason: code,
      );
    }
  });

  testWidgets('les décors animés s’affichent et s’arrêtent', (t) async {
    final level = ValueNotifier<double>(.6);
    var opened = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              SchoolOrbit(title: 'École', subtitle: 'x', onTap: () => opened++),
              VoiceOrb(mood: VoiceMood.speaking, level: level),
            ],
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('École'));
    expect(opened, 1);
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });

  testWidgets('le tableau de bord vide reste lisible', (t) async {
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SchoolView? opened;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StudentDashboard(
              items: const [],
              submissions: const [],
              attendance: const [],
              subjects: const [],
              now: DateTime(2026, 12, 26),
              onOpen: (view) => opened = view,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Aucun cours programmé'), findsOneWidget);
    await t.tap(find.text('Bulletin'));
    expect(opened, SchoolView.report);
  });
}
