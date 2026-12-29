import 'package:colombe/screens/receipt_page.dart';
import 'package:colombe/screens/school_levels_page.dart';
import 'package:colombe/screens/whiteboard_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('chaque niveau dit clairement ce qui n’est pas ouvert', (
    t,
  ) async {
    for (final level in schoolLevelSpaces) {
      await t.pumpWidget(MaterialApp(home: SchoolLevelPage(level)));
      expect(t.takeException(), isNull);
      expect(
        find.text('Bientôt'),
        findsNWidgets(level.features.where((f) => f.open == null).length),
      );
    }
  });

  testWidgets('le tableau blanc garde puis annule un trait', (t) async {
    await t.pumpWidget(const MaterialApp(home: WhiteboardPage()));
    IconButton undo() => t.widget(
      find.ancestor(
        of: find.byIcon(Icons.undo_rounded),
        matching: find.byType(IconButton),
      ),
    );
    expect(undo().onPressed, isNull);
    await t.drag(find.byKey(const Key('tableau')), const Offset(90, 40));
    await t.pump();
    expect(undo().onPressed, isNotNull);
    await t.tap(find.byIcon(Icons.undo_rounded));
    await t.pump();
    expect(undo().onPressed, isNull);
  });

  testWidgets('le reçu montre le montant, la date et le numéro', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: ReceiptPage(
          state: (
            fee: {'title': 'Minerval', 'currency': 'USD'},
            paid: 20,
            left: 30,
            discount: 0,
            late: false,
            payments: [
              {
                'id': 'ab12cd34-0000',
                'amount': 20,
                'method': 'cash',
                'recorded_at': '2026-12-20T10:00:00Z',
              },
            ],
          ),
        ),
      ),
    );
    expect(find.text('Reste 30 USD'), findsOneWidget);
    expect(find.textContaining('Espèces · N° AB12CD34'), findsOneWidget);
  });
}
