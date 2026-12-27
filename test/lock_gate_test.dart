import 'package:colombe/services/lock_service.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/widgets/lock_gate.dart';
import 'package:colombe/widgets/qr_code.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('le verrou couvre aussi une page ouverte par-dessus', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => LockService.set('u', '123456'));
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: colombeTheme(),
        builder: (_, child) => LockGate(user: 'u', child: child!),
        home: const Scaffold(body: Text('Accueil')),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Conversation secrète')),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('COLOMBE est verrouillée'), findsOneWidget);
    expect(find.text('Conversation secrète'), findsNothing);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.runAsync(() async {
      await tester.tap(find.text('Ouvrir'));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('COLOMBE est verrouillée'), findsNothing);
    expect(find.text('Conversation secrète'), findsOneWidget);
  });

  testWidgets('le QR code de la double vérification se dessine', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: QrCode(data: 'otpauth://totp/COLOMBE:exemple?secret=ABC'),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(QrCode), findsOneWidget);
  });
}
