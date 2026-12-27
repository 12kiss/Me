import 'dart:convert';

import 'package:flutter/services.dart';

/// Un guide : quelques étapes en images, et la même chose en vidéo.
class Guide {
  const Guide({required this.id, required this.title, required this.steps});
  final String id, title;
  final List<String> steps;

  // Les images et vidéos sont refaites à chaque publication du site.
  static const _place = 'https://colombeapp.com/app/aide';
  String image(int step) => '$_place/$id-${step + 1}.webp';
  String get video => '$_place/$id.mp4';

  static List<Guide>? _all;

  static Future<List<Guide>> all() async => _all ??= [
    for (final row in jsonDecode(
      await rootBundle.loadString('assets/guides.json'),
    ) as List)
      Guide(
        id: row['id'] as String,
        title: row['title'] as String,
        steps: [
          for (final step in row['steps'] as List) step['text'] as String,
        ],
      ),
  ];

  static final _mark = RegExp(r'\[\[guide:([a-z]+)\]\]');
  // La réponse arrive mot après mot : une marque commencée reste cachée.
  static final _begun = RegExp(r'\[(\[([a-z:]*\]?|image:[^\]]*\]?))?$');
  static final _image = RegExp(r'\[\[image:([^\]]{1,700})\]\]');

  /// COLOMBE IA écrit [[guide:contact]] pour montrer un guide.
  /// Avec [[image: description]], l'application crée l'image décrite.
  static ({String text, List<String> guides, String? image}) read(
    String answer,
  ) => (
    text: answer
        .replaceAll(_mark, '')
        .replaceAll(_image, '')
        .replaceFirst(_begun, '')
        .trim(),
    image: _image.firstMatch(answer)?.group(1)?.trim(),
    guides: {for (final match in _mark.allMatches(answer)) match[1]!}.toList(),
  );
}
