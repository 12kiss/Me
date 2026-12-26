import 'package:colombe/screens/call_pages.dart';
import 'package:colombe/screens/group_call_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('deux offres croisées : un seul des deux garde la sienne', () {
    expect(keepsOwnOffer('a', 'b'), isTrue);
    expect(keepsOwnOffer('b', 'a'), isFalse);
  });

  Future<void> open(WidgetTester t, int count) => t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: GroupCallPicker(
          audio: false,
          members: {for (var i = 0; i < count; i++) '$i': 'Personne $i'},
        ),
      ),
    ),
  );

  testWidgets('un petit groupe est invité en entier', (t) async {
    await open(t, 2);
    expect(find.text('2 sur 3 invités au maximum'), findsOneWidget);
  });

  testWidgets('un grand groupe s’arrête à trois invités', (t) async {
    await open(t, 5);
    for (var i = 0; i < 4; i++) {
      await t.tap(find.text('Personne $i'));
      await t.pump();
    }
    expect(find.text('3 sur 3 invités au maximum'), findsOneWidget);
  });
}
