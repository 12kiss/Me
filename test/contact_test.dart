import 'package:colombe/screens/contact_pages.dart';
import 'package:colombe/services/contact_service.dart';
import 'package:colombe/widgets/adult_ask.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('un inconnu reçoit une demande, pas un message', (tester) async {
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: FindPeoplePage(
          find: (query) async => [
            {'id': 'a', 'display_name': 'Amina', 'relation': 'school'},
            if (query == '@fox.inconnu')
              {
                'id': 'f',
                'display_name': 'Fox',
                'username': 'fox.inconnu',
                'relation': 'stranger',
              },
          ],
          write: (_) async => false,
          request: (id, message) async {
            sent.add('$id:$message');
            return 'sent';
          },
          myUsername: () async => 'lea48213',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Même école'), findsOneWidget);
    expect(find.text('@lea48213'), findsOneWidget);
    expect(ContactService.invitation('lea48213'), contains('@lea48213'));
    expect(find.text('Fox'), findsNothing);
    await tester.enterText(find.byType(TextField), '@fox.inconnu');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fox'));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, 'Appelle le 0812 345 678');
    await tester.tap(find.text('Envoyer la demande'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    await tester.enterText(field, 'Bonjour, je suis Léa');
    await tester.tap(find.text('Envoyer la demande'));
    await tester.pumpAndSettle();
    expect(sent, ['f:Bonjour, je suis Léa']);
  });

  testWidgets('entre adultes, la discussion s’ouvre tout de suite', (
    tester,
  ) async {
    Map<String, dynamic>? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => FindPeoplePage(
                  find: (_) async => [
                    {'id': 'f', 'display_name': 'Fox', 'relation': 'stranger'},
                  ],
                  write: (_) async => true,
                  myUsername: () async => null,
                ),
              ),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fox'));
    await tester.pumpAndSettle();
    expect(chosen?['id'], 'f');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('une seule question avant d’être trouvé par son nom', (
    tester,
  ) async {
    final answers = <bool?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(await askAdult(context)),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    for (final choice in ['Non', 'Oui, 18 ans ou plus']) {
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    expect(answers, [false, true]);
  });

  testWidgets('refuser et signaler une demande', (tester) async {
    var waiting = const [
      ContactRequest(id: '1', name: 'Fox', message: 'Salut'),
      ContactRequest(id: '2', name: 'Hal', message: 'Bonjour'),
    ];
    final answers = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ContactRequestsPage(
          load: () async => waiting,
          answer: (id, answer) async {
            answers.add('$id:${answer.name}');
            waiting = [...waiting.where((r) => r.id != id)];
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refuser').first);
    await tester.pumpAndSettle();
    expect(find.text('Fox'), findsNothing);
    await tester.tap(find.text('Bloquer et signaler'));
    await tester.pumpAndSettle();
    expect(answers, ['1:decline']);
    await tester.tap(find.widgetWithText(FilledButton, 'Bloquer et signaler'));
    await tester.pumpAndSettle();
    expect(answers, ['1:decline', '2:report']);
    expect(find.text('Aucune demande pour le moment.'), findsOneWidget);
  });

  test('une demande ne contient ni lien ni numéro', () {
    expect(ContactService.messageError('Bonjour, je suis en 6e A'), isNull);
    for (final bad in [
      '',
      'https://x.y',
      'moi@x',
      'app.com vite',
      '0812 345 678',
    ]) {
      expect(ContactService.messageError(bad), isNotNull, reason: bad);
    }
  });
}
