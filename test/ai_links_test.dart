import 'dart:convert';

import 'package:colombe/screens/ai_voice_page.dart';
import 'package:colombe/services/colombe_ai_service.dart';
import 'package:colombe/widgets/ai_links.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('les liens arrivent avec la réponse', () async {
    final pieces = await ColombeAiService.readAnswer(
      Stream.value(
        utf8.encode(
          'data: {"searching":true}\n\ndata: {"t":"Voici"}\n\ndata: {"links":[{"title":"Khan","url":"https://fr.khanacademy.org"},{"title":"x","url":"javascript:alert(1)"}]}\n\ndata: {"done":true}\n\n',
        ),
      ),
    ).toList();
    expect(pieces.first.searching, isTrue);
    expect(pieces.last.links, [
      (title: 'Khan', url: 'https://fr.khanacademy.org'),
    ]);
  });

  test('vidéo, site et sujet', () {
    expect(isVideo('https://www.youtube.com/watch?v=a'), isTrue);
    expect(isVideo('https://notyoutube.com/a'), isFalse);
    expect(siteName('https://www.unesco.org/fr'), 'unesco.org');
    expect(
      LinkCards.cleanSubject('Cherche en ligne : les fractions'),
      'les fractions',
    );
    expect(linksIn('- [A](https://a.org) et [A](https://a.org)'), hasLength(1));
  });

  test('une recherche demandée à la voix est reconnue', () {
    expect(
      searchesAsked({
        'response': {
          'output': [
            {
              'name': 'chercher_en_ligne',
              'call_id': 'c2',
              'arguments': '{"sujet":"l\'algèbre"}',
            },
          ],
        },
      }),
      [(call: 'c2', subject: 'l\'algèbre')],
    );
  });

  testWidgets('un lien inventé ne se touche pas', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnswerText(
            '- [Vrai](https://a.org) et [Faux](https://b.org) [en cou',
            known: {'https://a.org'},
            live: true,
          ),
        ),
      ),
    );
    final text = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(text.textSpan!.toPlainText(), '- Vrai et Faux ');
    final touchable = <String?>[];
    text.textSpan!.visitChildren((span) {
      if (span is TextSpan && span.recognizer != null) touchable.add(span.text);
      return true;
    });
    expect(touchable, ['Vrai']);
  });
}
