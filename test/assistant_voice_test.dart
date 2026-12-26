import 'dart:convert';

import 'package:colombe/screens/ai_voice_page.dart';
import 'package:colombe/services/colombe_ai_service.dart';
import 'package:colombe/services/wake_word.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('COLOMBE vient quand on l’appelle, pas quand on parle d’elle', () {
    for (final call in [
      'Colombe',
      'Hé Colombe !',
      'bonjour colombe',
      'Colombe, tu es là ?',
    ]) {
      expect(callsColombe(call), isTrue, reason: call);
    }
    for (final talk in [
      '',
      'la colombe est un oiseau',
      'j’utilise l’application Colombe à l’école',
      'on y va',
    ]) {
      expect(callsColombe(talk), isFalse, reason: talk);
    }
  });

  test('« au revoir » est reconnu seulement par son appel', () {
    Map<String, dynamic> done(List<Map<String, dynamic>> output) => {
      'type': 'response.done',
      'response': {'output': output},
    };
    expect(
      saysGoodbye(
        done([
          {'type': 'message'},
          {'type': 'function_call', 'name': 'terminer_conversation'},
        ]),
      ),
      isTrue,
    );
    expect(
      saysGoodbye(
        done([
          {'type': 'message'},
        ]),
      ),
      isFalse,
    );
    expect(saysGoodbye({'type': 'response.done'}), isFalse);
  });

  test(
    'la réponse arrive en morceaux, même coupée au milieu d’un accent',
    () async {
      final bytes = utf8.encode(
        'data: {"question":"C’est quoi ?"}\n\ndata: {"t":"Une moitié"}\n\ndata: {"t":" égale"}\n\ndata: {"done":true}\n\n',
      );
      final pieces = await ColombeAiService.readAnswer(
        Stream.fromIterable([
          for (var i = 0; i < bytes.length; i += 7)
            bytes.sublist(i, i + 7 > bytes.length ? bytes.length : i + 7),
        ]),
      ).toList();
      expect(pieces.first.question, 'C’est quoi ?');
      expect(pieces.map((p) => p.text).join(), 'Une moitié égale');
      await expectLater(
        ColombeAiService.readAnswer(
          Stream.value(utf8.encode('data: {"error":"x"}\n')),
        ).toList(),
        throwsStateError,
      );
    },
  );
}
