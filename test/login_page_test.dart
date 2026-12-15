import 'package:colombe/screens/login_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('login page does not offer public sign-up', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));

    expect(find.text('Se connecter'), findsOneWidget);
    expect(find.text('Inscription'), findsNothing);
    expect(find.text('Créer mon compte'), findsNothing);
    expect(
      find.text('Accès réservé : maximum 20 comptes autorisés sur le serveur.'),
      findsOneWidget,
    );
  });
}
