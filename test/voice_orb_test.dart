import 'package:colombe/widgets/voice_orb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void run(OrbLife life, VoiceMood mood, double level, double seconds) {
  for (var i = 0; i < seconds * 60; i++) {
    life.advance(1 / 60, mood, level);
  }
}

void main() {
  test('la voix la fait vivre, et rien ne saute', () {
    final life = OrbLife();
    run(life, VoiceMood.listening, 0, 2);
    expect(life.flow, lessThan(-.9));
    final quiet = life.voice;
    var before = life.voice, jump = 0.0;
    for (var i = 0; i < 180; i++) {
      life.advance(1 / 60, VoiceMood.speaking, i ~/ 20 % 2 == 0 ? 1 : 0);
      jump = [
        jump,
        (life.voice - before).abs(),
      ].reduce((a, b) => a > b ? a : b);
      before = life.voice;
    }
    expect(life.voice, greaterThan(quiet));
    expect(jump, lessThan(.32));
    expect(life.flow, greaterThan(.9));
    expect(life.waves, isNotEmpty);
    // Une longue absence de l'écran ne la fait pas bondir.
    final time = life.time;
    life.advance(30, VoiceMood.speaking, 1);
    expect(life.time - time, lessThan(.2));
    run(life, VoiceMood.paused, 1, 3);
    expect(life.awake, lessThan(.1));
    expect(life.voice, lessThan(.01));
  });

  test('en économie de batterie, elle bouge encore, sans éclats', () {
    final life = OrbLife()..calm = true;
    run(life, VoiceMood.speaking, .8, 2);
    expect(life.time, greaterThan(.5));
    expect(life.voice, greaterThan(.3));
    expect(life.waves, isEmpty);
  });

  testWidgets('chaque humeur se dessine, et le doigt aussi', (tester) async {
    for (final mood in VoiceMood.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: VoiceOrb(mood: mood)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(find.byType(VoiceOrb));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
