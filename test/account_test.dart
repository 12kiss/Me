import 'package:colombe/screens/account_page.dart';
import 'package:colombe/services/account_service.dart';
import 'package:colombe/services/chat_service.dart';
import 'package:colombe/services/message_outbox_service.dart';
import 'package:colombe/widgets/account_gate.dart';
import 'package:colombe/widgets/live_dashboard.dart';
import 'package:colombe/widgets/message_bubble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeApi implements AccountApi {
  AccountInfo info = const AccountInfo(username: 'david.k');
  final calls = <String>[];
  bool wrongPassword = false;

  @override
  String get email => 'david@exemple.com';
  @override
  bool get hasTwoStep => false;
  @override
  Future<AccountInfo> load() async => info;
  @override
  Future<void> setDisplayName(String name) async => calls.add('name:$name');
  @override
  Future<void> setUsername(String username) async =>
      calls.add('user:$username');
  @override
  Future<void> changeEmail(String email) async => calls.add('mail:$email');
  @override
  Future<void> changePassword(String password) async => calls.add('password');
  @override
  Future<void> confirmIdentity(String secret) async {
    if (wrongPassword) throw Exception('Invalid login credentials');
    calls.add('identity');
  }

  @override
  Future<void> setPrivacy({bool? showPresence, bool? readReceipts}) async =>
      calls.add('privacy:$showPresence:$readReceipts');
  @override
  Future<void> setAcceptRequests(bool accept) async =>
      calls.add('requests:$accept');
  @override
  Future<List<Map<String, dynamic>>> countries() async => [
    {'code': 'CD', 'name': 'RD Congo'},
  ];
  @override
  Future<void> setCountry(String? code) async => calls.add('country:$code');
  @override
  Future<void> pause(bool paused) async {
    calls.add('pause:$paused');
    info = AccountInfo(
      state: paused ? AccountState.paused : AccountState.active,
    );
  }

  @override
  Future<DateTime> requestDeletion(String reason) async {
    calls.add('delete');
    final date = DateTime(2027, 1, 23);
    info = AccountInfo(state: AccountState.deleting, deleteAfter: date);
    return date;
  }

  @override
  Future<void> cancelDeletion() async {
    calls.add('cancel');
    info = const AccountInfo();
  }

  @override
  Future<List<DeviceSession>> sessions() async => const [];
  @override
  Future<void> revokeSession(String id) async {}
  @override
  Future<void> signOutOthers() async {}
  @override
  Future<List<Map<String, dynamic>>> blocked() async => const [];
  @override
  Future<void> unblock(String userId) async {}
  @override
  Future<Map<String, dynamic>> exportData() async => const {};
  @override
  Future<void> signOut() async => calls.add('signout');
}

void main() {
  testWidgets('on peut ajouter un appareil', (t) async {
    await t.pumpWidget(MaterialApp(home: DevicesPage(api: FakeApi())));
    await t.pumpAndSettle();
    await t.tap(find.text('Ajouter un appareil'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('QR code à scanner'), findsOneWidget);
    expect(find.text('Copier le lien'), findsOneWidget);
  });

  setUp(() => AccountService.info.value = null);

  Future<void> openPage(WidgetTester tester, FakeApi api) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: AccountPage(displayName: 'David', api: api),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('le nom est vérifié puis enregistré', (tester) async {
    final api = FakeApi();
    await openPage(tester, api);
    await tester.tap(find.text('Nom'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' ');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(
      find.text('Écrivez un nom d’au moins 2 caractères.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), '  Grâce   Mbuyi ');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(api.calls, ['name:Grâce Mbuyi']);
    expect(find.text('Grâce Mbuyi'), findsOneWidget);
  });

  testWidgets('la suppression exige la case et le mot de passe', (
    tester,
  ) async {
    final api = FakeApi()..wrongPassword = true;
    await openPage(tester, api);
    Future<void> ask() async {
      await tester.tap(find.text('Supprimer mon compte'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuer la suppression'));
      await tester.pumpAndSettle();
      expect(find.text('Continuer la suppression'), findsOneWidget);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuer la suppression'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'secret-1234');
      await tester.tap(find.text('Continuer'));
      await tester.pumpAndSettle();
    }

    await ask();
    expect(api.calls, isEmpty);
    api.wrongPassword = false;
    await ask();
    expect(api.calls, ['identity', 'delete']);
    expect(AccountService.info.value!.state, AccountState.deleting);
  });

  testWidgets('un compte arrêté ferme l’application et peut revenir', (
    tester,
  ) async {
    final api = FakeApi()
      ..info = AccountInfo(
        state: AccountState.deleting,
        deleteAfter: DateTime(2027, 1, 23),
      );
    await tester.pumpWidget(
      MaterialApp(
        home: AccountGate(
          api: api,
          trackPresence: false,
          child: const Text('Application'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Application'), findsNothing);
    expect(find.text('Suppression prévue le 23/01/2027'), findsOneWidget);
    await tester.tap(find.text('Annuler la suppression'));
    await tester.pumpAndSettle();
    expect(find.text('Application'), findsOneWidget);
  });

  testWidgets('le tableau de bord accepte une base vide', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: LiveDashboard(data: {})),
        ),
      ),
    );
    expect(find.text('Classement des enseignants'), findsOneWidget);
  });

  test('règles des noms et adresses', () {
    expect(AccountService.usernameError('David.K2026'), isNull);
    for (final bad in ['abc', 'a..bcd', '.abcde', 'é accent']) {
      expect(AccountService.usernameError(bad), isNotNull, reason: bad);
    }
    expect(AccountService.emailError('nom@exemple.com'), isNull);
    expect(AccountService.emailError('nom@exemple'), isNotNull);
    expect(AccountService.nameError('12345'), isNotNull);
  });

  test('actions permises sur un message', () {
    final now = DateTime.utc(2026, 12, 24, 12);
    Set<MessageAction> at(Duration age, {bool mine = true, String? deleted}) =>
        actionsFor(
          message: {
            'id': 'a',
            'created_at': now.subtract(age).toIso8601String(),
            'deleted_at': deleted,
          },
          mine: mine,
          now: now,
        );
    expect(at(const Duration(minutes: 5)), contains(MessageAction.edit));
    expect(
      at(const Duration(minutes: 20)),
      isNot(contains(MessageAction.edit)),
    );
    expect(at(const Duration(minutes: 20)), contains(MessageAction.delete));
    expect(at(const Duration(days: 3)), isNot(contains(MessageAction.delete)));
    expect(at(const Duration(minutes: 1), mine: false), {
      MessageAction.reply,
      MessageAction.copy,
      MessageAction.translate,
      MessageAction.forward,
      MessageAction.hide,
      MessageAction.report,
    });
    expect(at(const Duration(minutes: 1), deleted: 'x'), {MessageAction.hide});
  });

  test('présence et citation en attente', () {
    final now = DateTime(2026, 12, 24, 12);
    expect(ChatService.presenceLabel({'visible': false}, now), isNull);
    expect(
      ChatService.presenceLabel({'visible': true, 'online': true}, now),
      'en ligne',
    );
    expect(
      ChatService.presenceLabel({
        'visible': true,
        'last_seen': DateTime(2026, 12, 23, 9, 5).toIso8601String(),
      }, now),
      'vu hier à 09:05',
    );
    final message = PendingMessage(
      clientMessageId: 'c',
      conversationId: 'v',
      senderId: 's',
      body: 'Oui',
      createdAt: now,
      replyTo: 'm1',
    );
    expect(PendingMessage.fromMap(message.toMap()).replyTo, 'm1');
  });
}
