import 'dart:typed_data';

import 'package:colombe/services/media_service.dart';
import 'package:colombe/widgets/media_content.dart';
import 'package:colombe/widgets/message_bubble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

Uint8List _photo() => encodePhoto((
  pixels: Uint8List.fromList(List.filled(8 * 6 * 4, 200)),
  width: 8,
  height: 6,
));

Map<String, dynamic> _message(Map<String, dynamic> media) => {
  'id': 'm1',
  'body': media['kind'] == 'photo' ? '📷 Photo' : '🎤 Message vocal',
  'created_at': DateTime.now().toUtc().toIso8601String(),
  'media': media,
};

void main() {
  test('la photo envoyée ne contient aucune information cachée', () {
    final decoded = img.decodeJpg(_photo())!;
    expect((decoded.width, decoded.height), (8, 6));
    expect(decoded.exif.isEmpty, isTrue);
  });

  test('la forme du son tient en 48 barres de 4 à 100', () {
    expect(waveFrom(const []), isEmpty);
    final wave = waveFrom([
      for (var i = 0; i < 500; i++) -60 + (i % 60).toDouble(),
      double.negativeInfinity,
    ]);
    expect(wave.length, 48);
    expect(wave.every((v) => v >= 4 && v <= 100), isTrue);
    expect(waveFrom(const [0, -160]), [100, 4]);
    expect(clockLabel(const Duration(seconds: 65)), '1:05');
  });

  test('un envoi raté garde son identifiant pour ne pas doubler', () {
    final media = OutgoingMedia(
      kind: 'voice',
      bytes: Uint8List(4),
      contentType: 'audio/mp4',
      durationMs: 1200,
    );
    final row = media.toRow('c', 'u');
    expect(row['client_message_id'], media.clientMessageId);
    expect(row['body'], '🎤 Message vocal');
    expect(media.extension, 'm4a');
  });

  test('actions sur une photo', () {
    final now = DateTime.now();
    final photo = _message({'kind': 'photo', 'path': 'c/u/p.jpg'});
    expect(actionsFor(message: photo, mine: true, now: now), {
      MessageAction.reply,
      MessageAction.save,
      MessageAction.forward,
      MessageAction.delete,
      MessageAction.hide,
    });
    expect(
      actionsFor(message: photo, mine: false, now: now),
      contains(MessageAction.report),
    );
  });

  testWidgets('une grande photo attend un toucher', (tester) async {
    var loads = 0;
    final message = _message({
      'kind': 'photo',
      'path': 'c/u/p.jpg',
      'size': 2 * 1048576,
      'width': 800,
      'height': 600,
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhotoContent(
            message: message,
            isLocal: (_) async => false,
            load: (_) async {
              loads++;
              return _photo();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(loads, 0);
    expect(find.text('2,0 Mo'), findsOneWidget);
    await tester.tap(find.byType(PhotoContent));
    await tester.pump();
    await tester.pump();
    expect(loads, 1);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('une photo restée ailleurs est expliquée', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhotoContent(
            message: _message({
              'kind': 'photo',
              'path': 'c/u/p.jpg',
              'size': 9,
            }),
            isLocal: (_) async => false,
            load: (_) async => throw const MediaGone(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.text('Cette photo est restée dans un autre appareil.'),
      findsOneWidget,
    );
  });

  testWidgets('un vocal montre sa durée', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VoiceContent(
            message: _message({
              'kind': 'voice',
              'path': 'c/u/v.m4a',
              'size': 9000,
              'duration_ms': 65000,
              'wave': [10, 80, 40],
            }),
            mine: false,
            prefetch: null,
          ),
        ),
      ),
    );
    expect(find.text('1:05'), findsOneWidget);
    expect(find.byTooltip('Écouter'), findsOneWidget);
  });
}
