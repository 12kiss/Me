import 'dart:convert';
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

/// Un endroit du code ou d'un document qui a servi à répondre.
typedef ProjectSource = ({String path, int start, int end, String? url});
typedef ProjectTurn = ({bool mine, String text, List<ProjectSource> sources});

/// L'IA du projet : elle répond avec le code et les documents. Réservée à la
/// direction COLOMBE ; c'est le serveur qui vérifie.
class ProjectAi {
  static const extensions = ['pdf', 'txt', 'md', 'csv', 'json'];

  static Future<Map<String, dynamic>> _call(Map<String, Object?> body) async {
    final reply = await supabase.functions.invoke('colombe-projet', body: body);
    return Map<String, dynamic>.from(reply.data as Map);
  }

  static Future<Map<String, dynamic>> status() async =>
      Map<String, dynamic>.from(
        await supabase.rpc('colombe_rag_status') as Map,
      );

  static Future<ProjectTurn> ask(
    String question,
    List<ProjectTurn> before,
  ) async {
    final reply = await _call({
      'action': 'ask',
      'question': question,
      'history': [
        for (final turn in before)
          {'role': turn.mine ? 'user' : 'assistant', 'content': turn.text},
      ],
    });
    return readAnswer(reply);
  }

  static ProjectTurn readAnswer(Map<String, dynamic> reply) => (
    mine: false,
    text: '${reply['answer'] ?? ''}',
    sources: [
      for (final source in reply['sources'] as List? ?? const [])
        (
          path: '${source['path']}',
          start: (source['start'] as num).toInt(),
          end: (source['end'] as num).toInt(),
          url: '${source['url']}'.startsWith('https://github.com/')
              ? '${source['url']}'
              : null,
        ),
    ],
  );

  /// Range un document, puis prépare ses vecteurs. [progress] : ce qui reste.
  static Future<void> add(
    String name,
    Uint8List bytes,
    void Function(int left) progress,
  ) async {
    await _call({
      'action': 'document',
      'name': name,
      'text': await textOf(name, bytes),
    });
    await prepare(progress);
  }

  static Future<void> prepare(void Function(int left) progress) async {
    for (var turn = 0; turn < 400; turn++) {
      final reply = await _call({'action': 'embed'});
      final left = (reply['pending'] as num).toInt();
      progress(left);
      if (left == 0 || (reply['done'] as num).toInt() == 0) return;
    }
  }

  static Future<String> textOf(String name, Uint8List bytes) async {
    final pdf =
        bytes.length > 4 && latin1.decode(bytes.sublist(0, 4)) == '%PDF';
    if (!pdf) return utf8.decode(bytes, allowMalformed: true);
    await pdfrxFlutterInitialize();
    final document = await PdfDocument.openData(bytes, sourceName: name);
    try {
      final pages = <String>[];
      for (final page in document.pages) {
        pages.add((await page.loadText())?.fullText.trim() ?? '');
      }
      return pages.join('\n\n').trim();
    } finally {
      await document.dispose();
    }
  }

  static String explain(Object error) {
    final code = error is FunctionException && error.details is Map
        ? '${(error.details as Map)['error']}'
        : '$error';
    return switch (code) {
      'daily_limit_reached' => 'Limite du jour atteinte. Reviens demain.',
      'nothing_indexed' => 'Aucun code n’est encore rangé.',
      'document_empty' =>
        'Ce document ne contient pas de texte. Un PDF scanné est une image.',
      'document_too_long' ||
      'too_large' => 'Document trop long : 600 000 lettres au plus.',
      'document_secret' =>
        'Ce document contient une clé secrète. Retire-la avant de l’ajouter.',
      'documents_full' => 'Cent documents au plus. Retires-en un.',
      'forbidden' => 'Réservé à la direction, avec la double vérification.',
      _ => 'L’IA du projet ne répond pas. Réessaie dans un instant.',
    };
  }
}
