import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'campus.dart';
import 'every_row.dart';

/// Le site où un bulletin ou un reçu se contrôle.
const checkAddress = 'https://colombeapp.com/#verifier/';

/// « 0A1B 2C3D … » : le code du papier, facile à recopier.
String shownSeal(String code) => [
  for (var i = 0; i < code.length; i += 4)
    code.substring(i, i + 4 > code.length ? code.length : i + 4),
].join(' ');

/// L'atelier de COLOMBE IA : il prépare, la personne relit et décide.
class Workshop {
  const Workshop();

  Future<Map<String, dynamic>> _ask(Map<String, dynamic> body) async {
    try {
      final done = await supabase.functions.invoke(
        'colombe-atelier',
        body: body,
      );
      return Map<String, dynamic>.from(done.data as Map);
    } on FunctionException catch (error) {
      throw Exception('${error.details}');
    }
  }

  Future<Line> make(String what, Map<String, dynamic> wanted) async =>
      Line.from((await _ask({...wanted, 'what': what}))['made'] as Map);

  Future<String> translate(String text, String to) async => (await _ask({
    'what': 'traduire',
    'text': text,
    'to': to,
  }))['text'].toString();

  /// Les codes de contrôle des papiers que je peux voir.
  static Future<Map<String, String>> seals(
    String kind,
    List<String> ids,
  ) async {
    final found = <String, String>{};
    for (final some in packs(ids, 200)) {
      final rows = await supabase.rpc(
        'colombe_seals',
        params: {'p_kind': kind, 'p_ids': some},
      ) as Map;
      found.addAll({for (final e in rows.entries) '${e.key}': '${e.value}'});
    }
    return found;
  }
}

String workshopError(Object error) {
  final text = error.toString();
  for (final (code, words) in const [
    (
      'daily_limit_reached',
      'Les demandes à COLOMBE IA sont finies pour aujourd’hui. Réessayez demain.',
    ),
    (
      'translate_limit',
      'Les traductions sont finies pour aujourd’hui. Réessayez demain.',
    ),
    ('teacher_only', 'Cet outil est réservé aux enseignants.'),
  ]) {
    if (text.contains(code)) return words;
  }
  return 'COLOMBE IA ne répond pas. Vérifiez Internet et réessayez.';
}

/// Fiches et cartes gardées sur cet appareil, les plus récentes d'abord.
class WorkshopShelf {
  const WorkshopShelf(this.kind);
  final String kind;

  String _key(String user) => 'colombe_atelier_${kind}_$user';

  Future<List<Line>> all(String user) async {
    final rows =
        (await SharedPreferences.getInstance()).getStringList(_key(user)) ??
        const [];
    final found = <Line>[];
    for (final row in rows) {
      try {
        found.add(Line.from(jsonDecode(row) as Map));
      } catch (_) {
        // Une ancienne fiche illisible est ignorée.
      }
    }
    return found;
  }

  /// Remplace la fiche du même identifiant.
  Future<void> keep(String user, Line made) async {
    final rest = (await all(user)).where((m) => m['id'] != made['id']);
    await (await SharedPreferences.getInstance()).setStringList(_key(user), [
      for (final m in [made, ...rest].take(30)) jsonEncode(m),
    ]);
  }

  Future<void> drop(String user, Object? id) async {
    final rest = (await all(user)).where((m) => m['id'] != id);
    await (await SharedPreferences.getInstance()).setStringList(_key(user), [
      for (final m in rest) jsonEncode(m),
    ]);
  }
}
