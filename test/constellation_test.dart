import 'package:colombe/widgets/constellation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('La colombe propose cinq raccourcis et un retour', (
    tester,
  ) async {
    ConstellationStar? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await showConstellation(context),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    for (final label in [
      'Aide',
      'Assistant',
      'Mon code',
      'Bulletin',
      'Devoirs',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byTooltip('Retour'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.key_rounded));
    await tester.pumpAndSettle();
    expect(chosen, ConstellationStar.code);
  });
}
