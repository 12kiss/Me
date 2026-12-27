import 'package:colombe/screens/project_ai_page.dart';
import 'package:colombe/services/project_ai.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('une source ouvre GitHub, et rien d’autre', () {
    final turn = ProjectAi.readAnswer({
      'answer': 'Ici [1][2]',
      'sources': [
        {
          'path': 'lib/main.dart',
          'start': 3,
          'end': 9,
          'url': 'https://github.com/12kiss/Me/blob/abc/lib/main.dart#L3-L9',
        },
        {'path': 'x', 'start': 1, 'end': 1, 'url': 'https://pirate.example/'},
        {'path': 'Notes.pdf', 'start': 1, 'end': 4, 'url': null},
      ],
    });
    expect(turn.sources.map((s) => s.url != null), [true, false, false]);
    expect(turn.mine, isFalse);
  });

  testWidgets('la page montre ce que l’IA connaît', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: colombeTheme(),
        home: const ProjectAiPage(
          preview: {
            'files': 330,
            'chunks': 2257,
            'pending': 0,
            'repos': [
              {'repo': '12kiss/Me', 'commit': 'abc1234'},
            ],
            'languages': [
              {'name': 'Dart', 'files': 172},
              {'name': 'SQL', 'files': 50},
            ],
            'documents': [
              {'id': 4, 'name': 'Notes.pdf'},
            ],
          },
        ),
      ),
    );
    expect(find.text('330 fichiers, 2257 passages'), findsOneWidget);
    await tester.tap(find.text('Ce qu’elle connaît'));
    await tester.pumpAndSettle();
    expect(find.text('Dart 172, SQL 50'), findsOneWidget);
    expect(find.text('Notes.pdf'), findsOneWidget);
    expect(find.text('Ajouter un document'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
