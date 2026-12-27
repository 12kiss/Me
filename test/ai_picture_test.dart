import 'dart:convert';
import 'dart:typed_data';

import 'package:colombe/services/guides.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/widgets/ai_picture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Uint8List _dot = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('la description d’une image reste cachée', () {
    final answer = Guide.read('Voilà.\n[[image: une colombe dorée, soir]]');
    expect(answer.text, 'Voilà.');
    expect(answer.image, 'une colombe dorée, soir');
    expect(Guide.read('Voilà.\n[[image: une colombe do').text, 'Voilà.');
    expect(Guide.read('Voilà.\n[[image: une colombe do').image, isNull);
    expect(
      Guide.read('la liste [[1, 2], [3, 4]]').text,
      'la liste [[1, 2], [3, 4]]',
    );
  });

  testWidgets('panne, nouvel essai, puis l’image', (tester) async {
    var tries = 0;
    final picture = AiPicture(
      'une colombe',
      draw: (_) async {
        if (tries++ == 0) throw StateError('assistant_provider_error');
        return (bytes: _dot, left: 2);
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: colombeTheme(),
        home: Scaffold(
          body: SingleChildScrollView(child: AiPictureCard(picture)),
        ),
      ),
    );
    expect(find.text('COLOMBE dessine…'), findsOneWidget);
    await tester.runAsync(picture.start);
    await tester.pump();
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('encore 2 aujourd’hui'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('la limite du jour ne propose pas de réessayer', () async {
    final picture = AiPicture(
      'x',
      draw: (_) async => throw StateError('image_limit_reached'),
    );
    await picture.start();
    expect(picture.problem, contains('3 images'));
    expect(picture.canRetry, isFalse);
  });
}
