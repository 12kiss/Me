import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Un élément d'un dessin : un mot, une précision, parfois une valeur.
typedef LessonItem = ({String label, String detail, double value});

/// Un écran de la leçon, avec son dessin.
typedef LessonScreen = ({
  String title,
  String text,
  String kind,
  List<LessonItem> items,
});

/// Une leçon expliquée par COLOMBE IA, écran par écran.
class Lesson {
  const Lesson({
    required this.subject,
    required this.title,
    required this.intro,
    required this.screens,
    required this.ask,
    required this.choices,
    required this.right,
    required this.why,
    required this.raw,
  });
  final String subject, title, intro, ask, why;
  final List<LessonScreen> screens;
  final List<String> choices;
  final int right;
  final Map<String, dynamic> raw;

  factory Lesson.read(String subject, Map<String, dynamic> data) {
    final question = data['question'];
    final ask = question is Map ? question : const <String, dynamic>{};
    final lesson = Lesson(
      subject: subject,
      title: data['title']?.toString().trim() ?? '',
      intro: data['intro']?.toString().trim() ?? '',
      screens: [
        for (final screen in (data['screens'] as List?) ?? const [])
          if (screen is Map)
            (
              title: screen['title']?.toString() ?? '',
              text: screen['text']?.toString() ?? '',
              kind: screen['kind']?.toString() ?? '',
              items: [
                for (final item in (screen['items'] as List?) ?? const [])
                  if (item is Map && '${item['label'] ?? ''}'.isNotEmpty)
                    (
                      label: item['label'].toString(),
                      detail: item['detail']?.toString() ?? '',
                      value: switch (item['value']) {
                        final num n when n.isFinite => n.toDouble(),
                        _ => 0.0,
                      },
                    ),
              ],
            ),
      ],
      ask: ask['ask']?.toString() ?? '',
      choices: [
        for (final choice in (ask['choices'] as List?) ?? const [])
          choice.toString(),
      ],
      right: ask['right'] is num ? (ask['right'] as num).toInt() : -1,
      why: ask['why']?.toString() ?? '',
      raw: data,
    );
    if (lesson.title.isEmpty || lesson.screens.isEmpty) {
      throw const FormatException('lesson');
    }
    return lesson;
  }

  bool get hasQuestion =>
      ask.isNotEmpty &&
      choices.length > 1 &&
      right >= 0 &&
      right < choices.length;

  static String _key(String user) => 'colombe_lessons_$user';

  /// Les dernières leçons restent sur l'appareil : on les relit sans réseau.
  static Future<List<Lesson>> saved(String user) async {
    final rows =
        (await SharedPreferences.getInstance()).getStringList(_key(user)) ??
        const [];
    final lessons = <Lesson>[];
    for (final row in rows) {
      try {
        final data = jsonDecode(row) as Map<String, dynamic>;
        lessons.add(
          Lesson.read(
            data['subject'].toString(),
            Map<String, dynamic>.from(data['lesson'] as Map),
          ),
        );
      } catch (_) {
        // Une ancienne leçon illisible est ignorée.
      }
    }
    return lessons;
  }

  Future<void> keep(String user) async {
    final prefs = await SharedPreferences.getInstance();
    final row = jsonEncode({'subject': subject, 'lesson': raw});
    final rows = prefs.getStringList(_key(user)) ?? const [];
    await prefs.setStringList(
      _key(user),
      [row, ...rows.where((r) => r != row)].take(12).toList(),
    );
  }
}
