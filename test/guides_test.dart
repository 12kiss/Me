import 'dart:convert';
import 'dart:io';

import 'package:colombe/screens/ai_voice_page.dart';
import 'package:colombe/services/colombe_ai_service.dart';
import 'package:colombe/services/guides.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la marque d’un guide devient des images, jamais du texte', () {
    final answer = Guide.read(
      'Touche le bouton bleu.\n[[guide:contact]]\n[[guide:contact]]',
    );
    expect(answer.text, 'Touche le bouton bleu.');
    expect(answer.guides, ['contact']);
    for (final begun in [
      'Voilà [',
      'Voilà [[gui',
      'Voilà [[guide:con',
      'Voilà [[guide:contact]',
    ]) {
      expect(Guide.read(begun).text, 'Voilà', reason: begun);
      expect(Guide.read(begun).guides, isEmpty);
    }
    expect(Guide.read('le tableau [1, 2]').text, 'le tableau [1, 2]');
  });

  test('l’application et l’assistant connaissent les mêmes guides', () {
    final guides =
        jsonDecode(File('assets/guides.json').readAsStringSync()) as List;
    final server = File('backend/functions/colombe-ai/index.ts')
        .readAsStringSync();
    for (final guide in guides) {
      expect(server, contains('\n  ${guide['id']}: "'));
      expect(guide['steps'], isNotEmpty);
    }
  });

  test('chaque guide se lit dans les langues complètes', () {
    final guides =
        jsonDecode(File('assets/guides.json').readAsStringSync()) as List;
    for (final code in ['en', 'sw', 'ln']) {
      final words = jsonDecode(
        File('assets/langues/$code.json').readAsStringSync(),
      ) as Map;
      for (final guide in guides) {
        for (final text in [
          guide['title'],
          for (final step in guide['steps'] as List) step['text'],
        ]) {
          expect(words, contains(text), reason: code);
        }
      }
    }
  });

  test('un guide demandé à la voix est reconnu', () {
    expect(
      guidesAsked({
        'response': {
          'output': [
            {'type': 'message'},
            {
              'type': 'function_call',
              'name': 'montrer_guide',
              'call_id': 'c1',
              'arguments': '{"guide":"groupe"}',
            },
          ],
        },
      }),
      [(call: 'c1', guide: 'groupe')],
    );
    expect(guidesAsked({'response': null}), isEmpty);
  });

  test('chaque voix est connue du serveur', () {
    final server = File('backend/functions/colombe-ai/index.ts')
        .readAsStringSync();
    for (final voice in AiVoiceService.voices) {
      expect(server, contains('"${voice.id}"'));
    }
    expect(
      AiVoiceService.voices.map((v) => v.id).toSet().length,
      AiVoiceService.voices.length,
    );
  });
}
