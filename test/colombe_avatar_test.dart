import 'package:colombe/widgets/colombe_avatar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Les douze avatars ont des noms distincts', () {
    expect(avatarDesigns.length, 12);
    expect(avatarDesigns.map((style) => style.label).toSet().length, 12);
  });

  testWidgets(
    'Un avatar affiche le style choisi et accepte un index invalide',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ColombeAvatar(name: 'Amina', design: 2)),
        ),
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              w.painter is PortraitPainter &&
              (w.painter! as PortraitPainter).design == avatarDesigns[2],
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ColombeAvatar(name: 'Amina', design: 99)),
        ),
      );
      expect(find.text('A'), findsOneWidget);
    },
  );
}
