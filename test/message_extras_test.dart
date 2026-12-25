import 'package:colombe/widgets/message_bubble.dart';
import 'package:colombe/widgets/message_extras.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _page(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('sondage : pourcentages, vote et retrait', (t) async {
    final asked = <int?>[];
    await t.pumpWidget(
      _page(
        PollContent(
          options: const ['Samedi', 'Dimanche'],
          votes: const [
            (user: 'moi', choice: 0),
            (user: 'amina', choice: 0),
            (user: 'nadia', choice: 0),
            (user: 'samuel', choice: 1),
          ],
          me: 'moi',
          ink: Colors.white,
          nameOf: (user) => user,
          onVote: asked.add,
        ),
      ),
    );
    expect(find.text('75 %'), findsOneWidget);
    expect(find.text('25 %'), findsOneWidget);
    await t.tap(find.text('Dimanche'));
    await t.tap(find.text('Samedi'));
    expect(asked, [1, null]);
    await t.tap(find.textContaining('voir qui a voté'));
    await t.pumpAndSettle();
    expect(find.text('Toi, amina, nadia'), findsOneWidget);
  });

  testWidgets('un sondage demande une question et deux réponses', (t) async {
    await t.pumpWidget(const MaterialApp(home: PollPage()));
    await t.enterText(find.byType(TextField).at(0), 'Quel jour ?');
    await t.enterText(find.byType(TextField).at(1), 'Samedi');
    await t.tap(find.text('Envoyer'));
    await t.pump();
    expect(find.text('Écris au moins deux réponses.'), findsOneWidget);
    await t.enterText(find.byType(TextField).at(2), 'samedi');
    await t.tap(find.text('Envoyer'));
    await t.pump();
    expect(find.text('Deux réponses sont pareilles.'), findsOneWidget);
  });

  testWidgets('envoyé, reçu puis lu', (t) async {
    Future<void> show({bool delivered = false, bool read = false}) =>
        t.pumpWidget(
          _page(
            MessageContent(
              message: const {
                'id': 'a',
                'body': 'Salut',
                'created_at': '2026-12-26T10:00:00Z',
              },
              mine: true,
              delivered: delivered,
              read: read,
            ),
          ),
        );
    await show();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await show(delivered: true);
    expect(
      t.widget<Icon>(find.byIcon(Icons.done_all_rounded)).semanticLabel,
      'Reçu',
    );
    await show(delivered: true, read: true);
    expect(
      t.widget<Icon>(find.byIcon(Icons.done_all_rounded)).semanticLabel,
      'Lu',
    );
  });

  testWidgets('historique et transcription', (t) async {
    await t.pumpWidget(
      _page(
        Builder(
          builder: (context) => Column(
            children: [
              TextButton(
                onPressed: () => showMessageHistory(
                  context,
                  message: const {'id': 'a', 'body': 'à 9 h'},
                  load: (_) async => [
                    (body: 'à 8 h', at: DateTime.utc(2026, 12, 26, 10)),
                  ],
                ),
                child: const Text('modifié'),
              ),
              VoiceTranscript(
                messageId: 'v',
                ink: Colors.white,
                load: (_) async => 'Bonjour à tous',
              ),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.text('Transcrire'));
    await t.pumpAndSettle();
    expect(find.text('Bonjour à tous'), findsOneWidget);
    await t.tap(find.text('modifié'));
    await t.pumpAndSettle();
    expect(find.text('à 8 h'), findsOneWidget);
    expect(find.text('à 9 h'), findsOneWidget);
  });
}
