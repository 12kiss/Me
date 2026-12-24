import 'package:colombe/screens/login_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('registration can be opened and closed', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('fr'),
        supportedLocales: [Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: LoginPage(),
      ),
    );
    expect(find.text('Se connecter'), findsOneWidget);
    expect(find.text('Rejoindre une école'), findsOneWidget);
    final signUp = find.text('Pas encore de compte ? Créer un compte');
    await tester.ensureVisible(signUp);
    await tester.tap(signUp);
    await tester.pumpAndSettle();
    expect(find.text('Créer mon compte'), findsOneWidget);
    expect(find.text('Confirmer le mot de passe'), findsOneWidget);
    final signIn = find.text('J’ai déjà un compte · Se connecter');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(find.text('Se connecter'), findsOneWidget);
  });

  testWidgets('school entry opens registration and can return home', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('fr'),
        supportedLocales: [Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: LoginPage(),
      ),
    );
    final join = find.text('Rejoindre une école');
    await tester.ensureVisible(join);
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(find.text('Créer mon compte'), findsOneWidget);
    expect(LoginPage.openSchoolAfterLogin, isTrue);
    final back = find.text('J’ai déjà un compte · Se connecter');
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('Rejoindre une école'), findsOneWidget);
    expect(LoginPage.openSchoolAfterLogin, isFalse);
  });
}
