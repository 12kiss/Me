import 'package:colombe/services/ring_service.dart';
import 'package:colombe/widgets/call_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('le mot du signal traverse l’envoi sans être remplacé', () {
    final sent = callEnvelope({'type': 'answer', 'call_id': 'a1'});
    // Ce que la bibliothèque écrit autour de chaque envoi.
    sent['type'] = 'broadcast';
    sent['event'] = 'signal';
    expect(callSignal(sent), {'type': 'answer', 'call_id': 'a1'});
  });

  test('la durée se lit comme une montre', () {
    expect(callClock(const Duration(seconds: 65)), '01:05');
    expect(callClock(const Duration(hours: 1, minutes: 2)), '1:02:00');
  });

  testWidgets('l’écran d’appel tient partout, même en grands caractères', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final (size, scale) in const [
      (Size(320, 560), 1.0),
      (Size(360, 740), 1.6),
      (Size(740, 340), 1.0),
      (Size(1360, 820), 1.0),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: CallStage(
              body: const CallPerson(
                name: 'Amina Exemple Kabila',
                phase: CallPhase.ringing,
                steps: true,
              ),
              panel: CallPanel([
                CallButton(Icons.volume_up_rounded, 'Haut-parleur', () {}),
                const CallButton(
                  Icons.videocam_off_rounded,
                  'Activer la vidéo',
                  null,
                ),
                CallButton(Icons.mic_rounded, 'Couper le micro', () {}),
                const CallButton(Icons.cameraswitch_rounded, 'Retourner', null),
                const CallButton(
                  Icons.screen_share_rounded,
                  'Partager l’écran',
                  null,
                ),
                CallButton(Icons.call_end_rounded, 'Raccrocher', () {}),
              ]),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.text('Ça sonne…'), findsOneWidget);
      expect(find.byTooltip('Raccrocher'), findsOneWidget);
      double line(String label) => tester.getCenter(find.byTooltip(label)).dy;
      expect(line('Couper le micro'), line('Haut-parleur'));
      expect(line('Raccrocher'), line('Retourner'));
    }
    await tester.pumpWidget(const SizedBox());
  });
}
