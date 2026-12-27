import 'package:colombe/screens/display_page.dart';
import 'package:colombe/services/screen_service.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/widgets/nuit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScreenService.choice.value = (size: ScreenSize.normal, still: false);
  });

  test('chaque appareil est reconnu, et un grand écran grossit seul', () {
    expect(ScreenKind.of(const Size(390, 844)), ScreenKind.phone);
    expect(ScreenKind.of(const Size(844, 390)), ScreenKind.phone);
    expect(ScreenKind.of(const Size(800, 1280)), ScreenKind.tablet);
    expect(ScreenKind.of(const Size(1366, 580)), ScreenKind.computer);
    expect(ScreenKind.of(const Size(1920, 1080)), ScreenKind.wall);
    expect(ScreenService.automatic(const Size(390, 844)), 1);
    expect(ScreenService.automatic(const Size(1366, 768)), 1);
    expect(ScreenService.automatic(const Size(1920, 1080)), 1.25);
    expect(ScreenService.automatic(const Size(3840, 2160)), 2.5);
  });

  test('même en très grand, un petit téléphone garde sa place', () {
    for (final size in const [Size(320, 568), Size(360, 740), Size(412, 915)]) {
      for (final wanted in ScreenSize.values) {
        final scale = ScreenService.scale(size, wanted);
        expect(size.width / scale, greaterThanOrEqualTo(279), reason: '$size');
      }
    }
  });

  test('quatre tuiles ne laissent jamais une tuile seule', () {
    expect(GlowGrid.columnsFor(400, 4), 2);
    expect(GlowGrid.columnsFor(700, 4), 4);
    expect(GlowGrid.columnsFor(700, 3), 3);
    expect(GlowGrid.columnsFor(1400, 12), 6);
    expect(GlowGrid.columnsFor(940, 6), 6);
  });

  testWidgets('le réglage change la taille, et il est gardé', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    await tester.pumpWidget(
      MaterialApp(
        theme: colombeTheme(),
        builder: (_, child) => ScreenFit(child: child!),
        home: const DisplayPage(),
      ),
    );
    expect(find.text('Téléphone'), findsOneWidget);
    expect(find.text('100 %'), findsOneWidget);
    await tester.tap(find.text('Grande'));
    await tester.pumpAndSettle();
    expect(find.text('115 %'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('colombe_screen_size'), 'large');
    // Le toucher tombe toujours au bon endroit une fois agrandi.
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(ScreenService.choice.value.still, isTrue);
    for (final size in const [
      Size(320, 568),
      Size(800, 360),
      Size(1920, 1080),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });
}
