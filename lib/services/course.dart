import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'lesson.dart';

typedef Chapter = ({String title, String goal});

/// Un cours complet : un plan, et une leçon par chapitre, préparée quand on l'ouvre.
class Course {
  Course({
    required this.subject,
    required this.level,
    required this.title,
    required this.aim,
    required this.chapters,
    required this.lessons,
    required this.done,
  });
  final String subject, level, title, aim;
  final List<Chapter> chapters;

  /// Les leçons déjà préparées, par numéro de chapitre : on les relit sans réseau.
  final Map<int, Map<String, dynamic>> lessons;
  final Set<int> done;

  factory Course.read(String subject, String level, Map<String, dynamic> plan) {
    final course = Course(
      subject: subject,
      level: level,
      title: plan['title']?.toString().trim() ?? '',
      aim: plan['aim']?.toString().trim() ?? '',
      chapters: [
        for (final item in (plan['chapters'] as List?) ?? const [])
          if (item is Map && '${item['title'] ?? ''}'.trim().isNotEmpty)
            (
              title: item['title'].toString().trim(),
              goal: item['goal']?.toString().trim() ?? '',
            ),
      ],
      lessons: {},
      done: {},
    );
    if (course.title.isEmpty || course.chapters.isEmpty) {
      throw const FormatException('course');
    }
    return course;
  }

  /// Le premier chapitre pas encore suivi, ou null quand le cours est fini.
  int? get next {
    for (var i = 0; i < chapters.length; i++) {
      if (!done.contains(i)) return i;
    }
    return null;
  }

  Lesson? lesson(int chapter) {
    final raw = lessons[chapter];
    return raw == null ? null : Lesson.read(subject, raw);
  }

  Map<String, dynamic> toJson() => {
    'subject': subject,
    'level': level,
    'plan': {
      'title': title,
      'aim': aim,
      'chapters': [
        for (final c in chapters) {'title': c.title, 'goal': c.goal},
      ],
    },
    'lessons': {for (final e in lessons.entries) '${e.key}': e.value},
    'done': done.toList(),
  };

  factory Course.fromJson(Map<String, dynamic> data) {
    final course = Course.read(
      data['subject'].toString(),
      data['level'].toString(),
      Map<String, dynamic>.from(data['plan'] as Map),
    );
    for (final entry in (data['lessons'] as Map? ?? const {}).entries) {
      final chapter = int.tryParse('${entry.key}');
      if (chapter != null && entry.value is Map) {
        course.lessons[chapter] = Map<String, dynamic>.from(entry.value as Map);
      }
    }
    course.done.addAll((data['done'] as List? ?? const []).whereType<int>());
    return course;
  }

  static String _key(String user) => 'colombe_courses_$user';

  static Future<List<Course>> saved(String user) async {
    final rows =
        (await SharedPreferences.getInstance()).getStringList(_key(user)) ??
        const [];
    final courses = <Course>[];
    for (final row in rows) {
      try {
        courses.add(Course.fromJson(jsonDecode(row) as Map<String, dynamic>));
      } catch (_) {
        // Un ancien cours illisible est ignoré.
      }
    }
    return courses;
  }

  /// Garde les huit derniers cours suivis sur l'appareil.
  Future<void> keep(String user) async {
    final others = (await saved(user)).where(
      (c) => c.title != title || c.level != level || c.subject != subject,
    );
    await (await SharedPreferences.getInstance()).setStringList(_key(user), [
      for (final course in [this, ...others].take(8)) jsonEncode(course),
    ]);
  }
}
