import 'dart:convert';
import 'dart:typed_data';

import 'package:colombe/services/colombe_ai_service.dart';
import 'package:colombe/widgets/water_ripple.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('l’assistant accepte un vrai PDF ou un texte, rien d’autre', () {
    Uint8List text(String value) => Uint8List.fromList(utf8.encode(value));
    expect(AiFile.document('cours.pdf', text('%PDF-1.7')).kind, 'pdf');
    expect(AiFile.document('é.txt', text('Énoncé')).toJson()['data'], 'Énoncé');
    expect(
      () => AiFile.document('faux.pdf', text('MZ programme')),
      throwsFormatException,
    );
    expect(
      () => AiFile.document('gros.txt', Uint8List(AiFile.maxBytes + 1)),
      throwsFormatException,
    );
  });

  testWidgets('l’ondulation laisse passer les touchers puis disparaît', (
    t,
  ) async {
    var taps = 0;
    await t.pumpWidget(
      MaterialApp(
        builder: (_, child) => WaterRipple(child: child!),
        home: Center(
          child: FilledButton(
            onPressed: () => taps++,
            child: const Text('Toucher'),
          ),
        ),
      ),
    );
    final still = find.byType(CustomPaint).evaluate().length;
    for (var i = 0; i < 7; i++) {
      await t.tap(find.text('Toucher'));
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(taps, 7);
    expect(find.byType(CustomPaint).evaluate().length, greaterThan(still));
    await t.pumpAndSettle();
    expect(find.byType(CustomPaint).evaluate().length, still);
  });
}
