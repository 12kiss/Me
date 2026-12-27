import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import 'notice_service.dart';
import 'product_content_service.dart';
import 'school_day.dart';

enum CalendarKind { course, homework, event, task }

/// Une ligne du calendrier : un cours, un devoir, un événement ou une tâche privée.
class CalendarEntry {
  const CalendarEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.start,
    this.details = '',
    this.end,
    this.allDay = false,
    this.done = false,
    this.subject = '',
    this.group = '',
    this.score,
    this.link = '',
    this.school,
    this.points,
    this.mine = false,
    this.tracked = true,
    this.task,
  });
  final String id, title, details, subject, group, link;
  final CalendarKind kind;
  final DateTime start;
  final DateTime? end;
  final bool allDay, done;

  /// La note et le total, quand le devoir est corrigé.
  final num? score, points;
  final String? school;

  /// Je peux le modifier.
  final bool mine;

  /// Un devoir que je dois rendre moi-même : pas celui d'un parent ou d'un enseignant.
  final bool tracked;
  final MyTask? task;

  bool late(DateTime now) =>
      !done &&
      tracked &&
      (kind == CalendarKind.homework || kind == CalendarKind.task) &&
      (allDay ? start.add(const Duration(days: 1)) : start).isBefore(now);
}

/// Une tâche privée. Elle peut revenir chaque jour, semaine ou mois.
class MyTask {
  const MyTask({
    this.id,
    required this.title,
    this.details = '',
    this.category = 'personnel',
    required this.due,
    this.allDay = false,
    this.repeat = 'none',
    this.remind,
    this.done = const [],
  });
  final String? id;
  final String title, details, category, repeat;
  final DateTime due;
  final bool allDay;
  final int? remind;
  final List<DateTime> done;

  static const categories = {
    'personnel': 'Personnel',
    'etude': 'Étude',
    'maison': 'Maison',
    'travail': 'Travail',
    'sante': 'Santé',
    'courses': 'Courses',
  };
  static const repeats = {
    'none': 'Une fois',
    'daily': 'Chaque jour',
    'weekly': 'Chaque semaine',
    'monthly': 'Chaque mois',
  };
  static const reminders = <int?, String>{
    null: 'Aucun',
    0: 'À l’heure',
    10: '10 minutes avant',
    30: '30 minutes avant',
    60: '1 heure avant',
    1440: 'La veille',
  };

  factory MyTask.fromMap(Map<dynamic, dynamic> row) => MyTask(
    id: row['id'].toString(),
    title: row['title'].toString(),
    details: row['details']?.toString() ?? '',
    category: row['category']?.toString() ?? 'personnel',
    due: DateTime.parse(row['due_at'].toString()).toLocal(),
    allDay: row['all_day'] == true,
    repeat: row['repeat']?.toString() ?? 'none',
    remind: (row['remind_minutes'] as num?)?.toInt(),
    done: [
      for (final at in (row['done'] as List?) ?? const [])
        DateTime.parse(at.toString()).toLocal(),
    ],
  );

  Map<String, dynamic> toMap() => {
    'title': title.trim(),
    'details': details.trim(),
    'category': category,
    'due_at': due.toUtc().toIso8601String(),
    'all_day': allDay,
    'repeat': repeat,
    'remind_minutes': remind,
  };

  bool doneAt(DateTime at) => done.any((d) => d.isAtSameMomentAs(at));

  /// La n-ième fois, calculée comme sur le serveur pour que le rappel tombe juste.
  DateTime _time(int n) {
    final u = due.toUtc();
    switch (repeat) {
      case 'daily':
        return u.add(Duration(days: n)).toLocal();
      case 'weekly':
        return u.add(Duration(days: 7 * n)).toLocal();
      case 'monthly':
        final last = DateTime.utc(u.year, u.month + n + 1, 0).day;
        return DateTime.utc(
          u.year,
          u.month + n,
          u.day > last ? last : u.day,
          u.hour,
          u.minute,
          u.second,
        ).toLocal();
      default:
        return due;
    }
  }

  /// Toutes les fois entre [from] compris et [to] non compris.
  List<DateTime> times(DateTime from, DateTime to) {
    if (repeat == 'none') {
      return due.isBefore(from) || !due.isBefore(to) ? const [] : [due];
    }
    final step = switch (repeat) {
      'daily' => 1,
      'weekly' => 7,
      _ => 31,
    };
    final past = from.difference(due).inDays ~/ step - 1;
    final found = <DateTime>[];
    for (var n = past < 0 ? 0 : past; found.length < 400; n++) {
      final at = _time(n);
      if (!at.isBefore(to)) break;
      if (!at.isBefore(from)) found.add(at);
    }
    return found;
  }
}

/// Ce que le calendrier a lu. Une copie reste dans l'appareil, pour les jours sans réseau.
class CalendarData {
  const CalendarData(this.raw, {this.offline = false});
  final Map<String, dynamic> raw;
  final bool offline;

  List<Map<String, dynamic>> _rows(String name) => [
    for (final row in (raw[name] as List?) ?? const [])
      Map<String, dynamic>.from(row as Map),
  ];

  List<MyTask> get tasks => [
    for (final row in _rows('tasks')) MyTask.fromMap(row),
  ];

  List<CalendarEntry> between(DateTime from, DateTime to) {
    bool inside(DateTime at) => !at.isBefore(from) && at.isBefore(to);
    DateTime? time(Object? value) =>
        DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    final names = {
      for (final table in ['subjects', 'classes'])
        for (final row in _rows(table)) '${row['id']}': '${row['name']}',
    };
    final sent = {
      for (final row in _rows('submissions')) '${row['item_id']}': row,
    };
    final me = raw['me']?.toString();
    final pupil = {
      for (final row in _rows('roles'))
        if (row['role'] == 'student') '${row['school_id']}',
    };
    final found = <CalendarEntry>[];
    for (final row in _rows('items')) {
      final homework = row['kind'] == 'assignment';
      if (!homework && row['kind'] != 'timetable' && row['kind'] != 'lesson') {
        continue;
      }
      final at = time(homework ? row['due_at'] : row['starts_at']);
      if (at == null || !inside(at)) continue;
      final work = sent['${row['id']}'];
      found.add(
        CalendarEntry(
          id: '${row['id']}',
          kind: homework ? CalendarKind.homework : CalendarKind.course,
          title: '${row['title']}',
          details: row['body']?.toString() ?? '',
          start: at,
          subject: names['${row['subject_id']}'] ?? '',
          group: names['${row['class_id']}'] ?? '',
          link: row['resource_url']?.toString() ?? '',
          school: row['school_id']?.toString(),
          done: work != null,
          tracked: pupil.contains('${row['school_id']}'),
          score: work?['score'] as num?,
          points: row['max_points'] as num?,
        ),
      );
    }
    for (final row in _rows('exercises')) {
      final at = time(row['due_at']);
      if (at == null || !inside(at)) continue;
      found.add(
        CalendarEntry(
          id: '${row['id']}',
          kind: CalendarKind.homework,
          title: '${row['title']}',
          details: row['details']?.toString() ?? '',
          subject: 'Bibliothèque',
          start: at,
          done: row['done'] == true,
        ),
      );
    }
    for (final row in [..._rows('events'), ..._rows('community')]) {
      final start = time(row['starts_at']);
      final end = time(row['ends_at']);
      if (start == null) continue;
      // Un événement de plusieurs jours apparaît chaque jour.
      final last = end ?? start;
      if (!start.isBefore(to) || last.isBefore(from)) continue;
      found.add(
        CalendarEntry(
          id: '${row['id']}',
          kind: CalendarKind.event,
          title: '${row['title']}',
          details: row['description']?.toString() ?? '',
          start: start,
          end: end,
          subject:
              row['community']?.toString() ??
              (row['is_shared'] == true ? 'Pour tous' : 'Privé'),
          mine:
              row['community'] == null &&
              row['is_shared'] != true &&
              row['user_id']?.toString() == me,
        ),
      );
    }
    for (final task in tasks) {
      for (final at in task.times(from, to)) {
        found.add(
          CalendarEntry(
            id: '${task.id}',
            kind: CalendarKind.task,
            title: task.title,
            details: task.details,
            start: at,
            allDay: task.allDay,
            done: task.doneAt(at),
            subject: MyTask.categories[task.category] ?? '',
            mine: true,
            task: task,
          ),
        );
      }
    }
    return found..sort((a, b) {
      if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
      return a.start.compareTo(b.start);
    });
  }

  /// Les événements et les rappels datés qui arrivent, sans les répétitions :
  /// chacun une seule fois, le plus proche d'abord.
  List<CalendarEntry> coming(DateTime now, {int days = 30}) {
    final from = DateTime(now.year, now.month, now.day + 1);
    final seen = <String>{};
    return [
      for (final entry in between(
        from,
        DateTime(now.year, now.month, now.day + 1 + days),
      )..sort((a, b) => a.start.compareTo(b.start)))
        if (!entry.done &&
            !entry.start.isBefore(from) &&
            (entry.kind == CalendarKind.event ||
                entry.kind == CalendarKind.task &&
                    entry.task?.repeat != 'daily') &&
            seen.add(entry.id))
          entry,
    ];
  }

  /// Les journées d'école de ce jour : la mienne, ou celles de mes enfants.
  List<SchoolDay> school(DateTime day) => [
    for (final row in _rows('days'))
      if (SchoolDay.fromMap(row) case final found
          when found.day.year == day.year &&
              found.day.month == day.month &&
              found.day.day == day.day)
        found,
  ];

  List<CalendarEntry> on(DateTime day) => between(
    DateTime(day.year, day.month, day.day),
    DateTime(day.year, day.month, day.day + 1),
  );
}

/// Lecture et écriture du calendrier. Remplaçable dans les essais.
class CalendarService {
  const CalendarService();
  static String _key(String user) => 'colombe_calendar_$user';

  /// Augmente à chaque ajout, changement ou coche : « Belle journée » se relit.
  static final changes = ValueNotifier(0);

  Future<CalendarData> load(DateTime month) async {
    final user = supabase.auth.currentUser?.id;
    if (user == null) throw StateError('Connexion requise.');
    final from = DateTime(
      month.year,
      month.month,
      -7,
    ).toUtc().toIso8601String();
    // « Belle journée » annonce les événements un mois à l'avance.
    final to = DateTime(
      month.year,
      month.month + 2,
      3,
    ).toUtc().toIso8601String();
    try {
      final rows = await Future.wait<List<dynamic>>([
        supabase
            .from('school_items')
            .select(
              'id, school_id, class_id, subject_id, kind, title, body, resource_url, starts_at, due_at, max_points',
            )
            .eq('published', true)
            .or(
              'and(starts_at.gte."$from",starts_at.lt."$to"),and(due_at.gte."$from",due_at.lt."$to")',
            )
            .limit(500),
        supabase
            .from('school_events')
            .select(
              'id, title, description, starts_at, ends_at, user_id, is_shared',
            )
            .gte('ends_at', from)
            .lt('starts_at', to)
            .limit(300),
        taskRows(),
        _exercises(),
        _schoolDays(DateTime(month.year, month.month, -7)),
        _communityEvents(from, to),
      ]);
      List<String> ids(String column) => {
        for (final row in rows[0])
          if ((row as Map)[column] != null) row[column].toString(),
      }.toList();
      Future<List<dynamic>> names(String table, String column) async {
        final wanted = ids(column);
        return wanted.isEmpty
            ? const []
            : await supabase
                  .from(table)
                  .select('id, name')
                  .inFilter('id', wanted);
      }

      final homework = [
        for (final row in rows[0])
          if ((row as Map)['kind'] == 'assignment') row['id'].toString(),
      ];
      final more = await Future.wait<List<dynamic>>([
        names('school_subjects', 'subject_id'),
        names('school_classes', 'class_id'),
        homework.isEmpty
            ? Future.value(const [])
            : supabase
                  .from('school_submissions')
                  .select('item_id, score')
                  .eq('student_id', user)
                  .inFilter('item_id', homework),
        supabase
            .from('school_memberships')
            .select('school_id, role')
            .eq('user_id', user),
      ]);
      final raw = <String, dynamic>{
        'me': user,
        'items': rows[0],
        'events': rows[1],
        'tasks': rows[2],
        'exercises': rows[3],
        'days': rows[4],
        'community': rows[5],
        'subjects': more[0],
        'classes': more[1],
        'submissions': more[2],
        'roles': more[3],
      };
      // La copie sans réseau reste celle du mois en cours : c'est elle qui sert
      // à « Belle journée ».
      final now = DateTime.now();
      if (month.year == now.year && month.month == now.month) {
        await (await SharedPreferences.getInstance()).setString(
          _key(user),
          jsonEncode(raw),
        );
      }
      return CalendarData(raw);
    } catch (_) {
      final saved = (await SharedPreferences.getInstance()).getString(
        _key(user),
      );
      if (saved == null) rethrow;
      return CalendarData(
        jsonDecode(saved) as Map<String, dynamic>,
        offline: true,
      );
    }
  }

  Future<List<dynamic>> taskRows() => supabase
      .from('my_tasks')
      .select(
        'id, title, details, category, due_at, all_day, repeat, remind_minutes, done',
      )
      .order('due_at', ascending: true)
      .limit(500);

  Future<List<dynamic>> _schoolDays(DateTime from) async {
    try {
      return await supabase.rpc(
        'colombe_school_days',
        params: {'p_from': dateKey(from), 'p_days': 60},
      ) as List;
    } catch (_) {
      return const [];
    }
  }

  Future<List<dynamic>> _communityEvents(String from, String to) async {
    try {
      return await supabase.rpc(
        'colombe_community_calendar',
        params: {'p_from': from, 'p_to': to},
      ) as List;
    } catch (_) {
      return const [];
    }
  }

  Future<List<dynamic>> _exercises() async {
    try {
      return [
        for (final e in await ProductContentService.listLearningExercises())
          if (e.dueAt != null)
            {
              'id': e.id,
              'title': e.title,
              'details': e.instructions,
              'due_at': e.dueAt!.toUtc().toIso8601String(),
              'done': e.mySubmittedAt != null,
            },
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(MyTask task) async {
    final table = supabase.from('my_tasks');
    if (task.id == null) {
      await table.insert(task.toMap());
    } else {
      await table.update(task.toMap()).eq('id', task.id!);
    }
    changes.value++;
    NoticeService.soon();
  }

  /// Cocher ou décocher une fois précise.
  Future<void> check(MyTask task, DateTime at, bool done) async {
    final times = [
      for (final d in task.done)
        if (!d.isAtSameMomentAs(at)) d,
      if (done) at,
    ]..sort();
    await supabase
        .from('my_tasks')
        .update({
          'done': [
            for (final d in times.skip(
              times.length > 900 ? times.length - 900 : 0,
            ))
              d.toUtc().toIso8601String(),
          ],
        })
        .eq('id', task.id!);
    changes.value++;
    NoticeService.soon();
  }

  Future<void> remove(CalendarEntry entry) async {
    await supabase
        .from(entry.kind == CalendarKind.task ? 'my_tasks' : 'school_events')
        .delete()
        .eq('id', entry.id);
    changes.value++;
    NoticeService.soon();
  }
}
