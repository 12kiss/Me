import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un emoji, ses noms en français pour le trouver, et ses cinq couleurs de peau.
class Emoji {
  Emoji(this.char, this.names, this.version, this.skins) : search = fold(names);

  factory Emoji.fromRow(List<dynamic> row) => Emoji(
    row[0].toString(),
    row[1].toString(),
    row[2] as num,
    row.length > 3 ? List<String>.from(row[3] as List) : const [],
  );

  final String char, names, search;
  final num version;
  final List<String> skins;

  String get label => names.split(',').first;

  /// Sans accents ni majuscules : « fete » trouve « fête ».
  static String fold(String text) {
    const from = 'àâäáãçéèêëíîïñóôöõúùûüÿœ’';
    const to = 'aaaaaceeeeiiinoooouuuuyo\'';
    final lower = text.toLowerCase();
    final out = StringBuffer();
    for (final char in lower.split('')) {
      final at = from.indexOf(char);
      out.write(at < 0 ? char : to[at]);
    }
    return out.toString();
  }
}

typedef EmojiGroup = ({String name, List<Emoji> emojis});

/// Tous les emojis, leurs derniers usages et la couleur de peau choisie.
class EmojiBook {
  EmojiBook._();
  static List<EmojiGroup>? _groups;
  static List<String> recent = _first;
  static int tone = 0;
  static const _recentKey = 'colombe_emojis_recents';
  static const _toneKey = 'colombe_emojis_peau';
  static const _first = [
    '😂', '❤️', '🙏', '👍', '😍', '😭', '🔥', '🎉', //
    '😊', '👏', '🥰', '💪', '😅', '🤣', '✅', '🕊️',
  ];

  static List<EmojiGroup>? get ready => _groups;

  static Future<List<EmojiGroup>> load() async {
    if (_groups case final found?) return found;
    final prefs = await SharedPreferences.getInstance();
    recent = prefs.getStringList(_recentKey) ?? _first;
    tone = (prefs.getInt(_toneKey) ?? 0).clamp(0, 5);
    final data = jsonDecode(
      await rootBundle.loadString('assets/emojis/emojis.json'),
    ) as List;
    final all = [
      for (final group in data)
        (
          name: group['name'].toString(),
          emojis: [
            for (final row in group['emojis'] as List)
              Emoji.fromRow(row as List),
          ],
        ),
    ];
    final hidden = await _missing([
      for (final group in all)
        for (final emoji in group.emojis) emoji,
    ]);
    return _groups = [
      for (final group in all)
        (
          name: group.name,
          emojis: [
            for (final emoji in group.emojis)
              if (!hidden.contains(emoji.char)) emoji,
          ],
        ),
    ];
  }

  /// Un vieux téléphone ne sait pas dessiner les emojis récents : il montrerait
  /// un carré vide. Android répond lui-même, ailleurs on garde les plus connus.
  static Future<Set<String>> _missing(List<Emoji> all) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final found = await const MethodChannel('colombe/emojis')
            .invokeListMethod<String>('missing', [
              for (final emoji in all) emoji.char,
            ]);
        if (found != null) return found.toSet();
      } catch (_) {
        // Une réponse absente ne doit pas cacher le clavier.
      }
    }
    return {
      for (final emoji in all)
        if (emoji.version > 15.1) emoji.char,
    };
  }

  static String shown(Emoji emoji) =>
      tone == 0 || emoji.skins.isEmpty ? emoji.char : emoji.skins[tone - 1];

  static Future<void> used(String char) async {
    recent = [
      char,
      ...recent.where((other) => other != char),
    ].take(40).toList();
    await (await SharedPreferences.getInstance()).setStringList(
      _recentKey,
      recent,
    );
  }

  static Future<void> setTone(int value) async {
    tone = value;
    await (await SharedPreferences.getInstance()).setInt(_toneKey, value);
  }

  static List<Emoji> find(String text) {
    final words = Emoji.fold(text.trim()).split(RegExp(r'\s+'));
    final found = [
      for (final group in _groups ?? const <EmojiGroup>[])
        for (final emoji in group.emojis)
          if (words.every(emoji.search.contains)) emoji,
    ];
    // Un mot qui commence le nom passe avant un mot caché au milieu.
    int rank(Emoji emoji) => emoji.search.startsWith(words.first)
        ? 0
        : emoji.search.contains(' ${words.first}')
        ? 1
        : 2;
    final ranked = {for (final emoji in found) emoji: rank(emoji)};
    return [
      for (var i = 0; i < 3; i++)
        for (final emoji in found)
          if (ranked[emoji] == i) emoji,
    ];
  }
}

final _only = RegExp(
  r'^(?:[0-9#*]\uFE0F?\u20E3|[\u00A9\u00AE\u200D\u203C\u2049\u2122\u2139\u2190-\u21FF\u2300-\u23FF\u2460-\u24FF\u25A0-\u27BF\u2900-\u297F\u2B00-\u2BFF\u3030\u303D\u3297\u3299\uFE0F\u{1F000}-\u{1FAFF}\u{E0020}-\u{E007F}])+$',
  unicode: true,
);

/// Vrai quand le texte ne contient que des emojis : on peut les montrer en grand.
bool onlyEmojis(String text) {
  final bare = text.replaceAll(RegExp(r'\s'), '');
  return bare.isNotEmpty && bare.length <= 120 && _only.hasMatch(bare);
}
