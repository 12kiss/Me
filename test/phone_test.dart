import 'package:colombe/screens/phone_contacts.dart';
import 'package:colombe/services/phone_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('un même numéro, écrit de plusieurs façons', () {
    for (final raw in [
      '0812 345 678',
      '812345678',
      '+243 812-345-678',
      '00243812345678',
      '243812345678',
    ]) {
      expect(PhoneService.normalize(raw, '+243'), '+243812345678');
    }
    for (final raw in ['', 'abc', '0812', '+0812345678']) {
      expect(PhoneService.normalize(raw, '+243'), isNull);
    }
  });

  test('l’indicatif vient de mon propre numéro', () {
    const countries = [
      {'dial_code': '+1'},
      {'dial_code': '+243'},
      {'dial_code': '+25'},
      {'dial_code': '+256'},
    ];
    expect(PhoneService.dialOf('+256700000000', countries), '+256');
    expect(PhoneService.dialOf(null, countries), '+243');
  });

  testWidgets('enregistrer un contact demande un nom et un vrai numéro', (
    tester,
  ) async {
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhoneSheet(
            countries: () async => [],
            save: (name, phone) async {
              saved.add('$name $phone');
              return PhoneContact(name: name, phone: phone);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.text('Enregistrer');
    await tester.enterText(find.byType(TextField).last, '0812345678');
    await tester.tap(button);
    await tester.pump();
    expect(find.text('Écrivez un nom.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Rose');
    await tester.enterText(find.byType(TextField).last, '12');
    await tester.tap(button);
    await tester.pump();
    expect(saved, isEmpty);
    await tester.enterText(find.byType(TextField).last, '0812345678');
    await tester.tap(button);
    await tester.pump();
    expect(saved, ['Rose +243812345678']);
  });
}
