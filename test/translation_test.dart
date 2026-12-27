import 'dart:convert';
import 'dart:io';

import 'package:colombe/services/call_quality.dart';
import 'package:colombe/services/language_service.dart';
import 'package:colombe/ui.dart';
import 'package:colombe/widgets/colombe_avatar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => LanguageService.code.value = 'fr');

  test('les langues complètes ont les mêmes textes et les mêmes trous', () {
    final hole = RegExp(r'\{\d\}');
    final all = {
      for (final code in LanguageService.complete)
        if (code != 'fr')
          code: Map<String, String>.from(
            jsonDecode(File('assets/langues/$code.json').readAsStringSync())
                as Map,
          ),
    };
    final keys = all['en']!.keys.toSet();
    expect(keys.length, greaterThan(2000));
    for (final MapEntry(key: code, value: words) in all.entries) {
      expect(words.keys.toSet(), keys, reason: code);
      for (final entry in words.entries) {
        expect(entry.value.trim(), isNotEmpty, reason: '$code ${entry.key}');
        final known = hole.allMatches(entry.key).map((m) => m[0]).toSet();
        final used = hole.allMatches(entry.value).map((m) => m[0]).toSet();
        expect(known.containsAll(used), isTrue, reason: '$code ${entry.key}');
      }
    }
  });

  testWidgets('phrases à trous, morceaux, et jamais les mots des gens', (
    tester,
  ) async {
    await tester.runAsync(() => LanguageService.setLanguage('en'));
    expect(tr('Dans 25 min'), 'In 25 min');
    expect(tr('Récréation dans 25 min'), 'Break in 25 min');
    expect(tr('3 membres'), '3 members');
    expect(tr('Devoir · À rendre'), 'Homework · To hand in');
    expect(tr('Rose écrit…'), 'Rose is typing…');
    expect(tr('Leçon sur les plantes'), 'Leçon sur les plantes');
    expect(tr<String?>(null), isNull);
    await tester.pumpWidget(
      const LanguageScope(
        code: 'en',
        child: MaterialApp(
          home: Column(
            children: [
              Text('Annuler'),
              Text.user('Merci'),
              Text.user('Annuler'),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Merci'), findsOneWidget);
    expect(find.text('Annuler'), findsOneWidget);
    await tester.runAsync(() => LanguageService.setLanguage('ln'));
    expect(tr('Annuler'), 'Tika');
    await tester.runAsync(() => LanguageService.setLanguage('es'));
    expect(tr('Messages'), 'Mensajes');
  });

  testWidgets('toucher la photo l’ouvre en grand', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var called = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: ColombeAvatar(
            name: 'Grâce Exemple',
            design: 2,
            opens: true,
            actions: [
              (icon: Icons.call, label: 'Audio', onTap: () => called++),
              (icon: Icons.videocam, label: 'Vidéo', onTap: () {}),
              (icon: Icons.info, label: 'Infos', onTap: () {}),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ColombeAvatar));
    await tester.pumpAndSettle();
    expect(find.text('Grâce Exemple'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    expect(called, 1);
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  test('la qualité du réseau pendant un appel', () {
    expect(CallNet.of(lost: 0, trip: .1), CallNet.good);
    expect(CallNet.of(lost: .05, trip: .1), CallNet.fair);
    expect(CallNet.of(lost: 0, trip: .9), CallNet.bad);
  });
}
