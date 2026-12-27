import 'package:colombe/screens/wallpaper_page.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/services/wallpaper.dart';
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
    WallpaperService.choices.value = const {};
  });

  test('une discussion a son fond, les autres gardent le leur', () async {
    final ocean = ChatBackground.find('ocean');
    final miel = ChatBackground.find('miel');
    await WallpaperService.choose(null, (look: ocean, drawings: true));
    await WallpaperService.choose('a', (look: miel, drawings: false));
    WallpaperService.choices.value = const {};
    await WallpaperService.load();
    expect(WallpaperService.of('a').look, miel);
    expect(WallpaperService.of('a').drawings, isFalse);
    expect(WallpaperService.of('b').look, ocean);
    await WallpaperService.reset('a');
    expect(WallpaperService.of('a').look, ocean);
    expect(ChatBackground.find('disparu'), ChatBackground.theme);
  });

  test('les heures et les dates restent lisibles sur chaque fond', () {
    for (final look in ChatBackground.all) {
      for (final p in NuitTheme.all) {
        for (final ground in look.colors(light: p.light)) {
          expect(
            _contrast(p.light ? const Color(0xFF0C1236) : Colors.white, ground),
            greaterThan(9),
            reason: '${look.id} ${p.id}',
          );
          expect(
            _contrast(p.soft, ground),
            greaterThan(4.5),
            reason: '${look.id} ${p.id} doux',
          );
        }
      }
    }
  });

  testWidgets('toucher un fond le choisit', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: colombeTheme(), home: const WallpaperPage()),
    );
    await tester.tap(find.text('Lagon'));
    await tester.pumpAndSettle();
    expect(WallpaperService.of(null).look.id, 'lagon');
    await tester.tap(find.text('Petits dessins'));
    await tester.pumpAndSettle();
    expect(WallpaperService.of('x').drawings, isFalse);
    expect(tester.takeException(), isNull);
  });
}
