// Photographie la colombe vivante dans chaque humeur : flutter test --update-goldens tool/apercu/orbe_test.dart
import 'dart:math' as math;

import 'package:colombe/widgets/nuit.dart';
import 'package:colombe/widgets/voice_orb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('photos', (tester) async {
    tester.view.physicalSize = const Size(1600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final level = ValueNotifier<double>(0);
    const moods = [
      VoiceMood.listening,
      VoiceMood.speaking,
      VoiceMood.thinking,
      VoiceMood.paused,
    ];
    for (final light in [false, true]) {
      NuitTheme.choice.value = NuitTheme.find(light ? 'blanc' : 'nuit');
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: ColoredBox(
            color: light ? const Color(0xFFF7F9FF) : const Color(0xFF090D18),
            child: Row(
              children: [
                for (final mood in moods)
                  VoiceOrb(
                    key: ValueKey((light, mood)),
                    mood: mood,
                    level: level,
                    size: 400,
                  ),
              ],
            ),
          ),
        ),
      );
      for (var shot = 0; shot < (light ? 1 : 3); shot++) {
        for (var i = 0; i < 100 + shot * 17; i++) {
          level.value = shot == 2
              ? 1
              : (math.sin(i * .21) * math.sin(i * .05)).abs();
          await tester.pump(const Duration(milliseconds: 16));
        }
        await expectLater(
          find.byType(Row),
          matchesGoldenFile('orbe_${light ? 'jour' : 'nuit'}_$shot.png'),
        );
      }
    }
    await tester.pumpWidget(const SizedBox());
  });
}
