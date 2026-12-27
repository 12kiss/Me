import '../config/supabase_config.dart';
import 'calendar.dart';
import 'notice_service.dart';
import 'school_day.dart';

/// Une règle de la direction : ces jours-là, ces heures-là.
class SchoolHours {
  const SchoolHours({
    this.id,
    this.klass,
    required this.weekdays,
    required this.starts,
    required this.ends,
    this.pauses = const [],
  });

  factory SchoolHours.fromMap(Map<dynamic, dynamic> row) => SchoolHours(
    id: row['id'].toString(),
    klass: row['class_id']?.toString(),
    weekdays: {for (final day in row['weekdays'] as List) (day as num).toInt()},
    starts: minutesOf(row['starts'])!,
    ends: minutesOf(row['ends'])!,
    pauses: [
      for (final (from, to) in const [
        ('break_starts', 'break_ends'),
        ('break2_starts', 'break2_ends'),
      ])
        if (minutesOf(row[from]) case final start?)
          (start, minutesOf(row[to])!),
    ],
  );

  final String? id;

  /// Null : toute l'école.
  final String? klass;

  /// 1 = lundi … 7 = dimanche.
  final Set<int> weekdays;

  /// En minutes depuis minuit.
  final int starts, ends;
  final List<(int, int)> pauses;

  static const days = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];

  /// « 07:30:00 » → 450.
  static int? minutesOf(Object? value) {
    final parts = value?.toString().split(':');
    return parts == null || parts.length < 2
        ? null
        : int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  static String text(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  String get daysText {
    final sorted = weekdays.toList()..sort();
    final follows =
        sorted.length > 2 && sorted.last - sorted.first == sorted.length - 1;
    return follows
        ? '${days[sorted.first - 1]} à ${days[sorted.last - 1]}'
        : sorted.map((day) => days[day - 1]).join(', ');
  }

  /// Ce qui ne va pas, en mots simples. Null quand tout est bon.
  String? get problem {
    if (weekdays.isEmpty) return 'Choisis au moins un jour.';
    if (ends <= starts) return 'La fin des cours doit venir après le début.';
    var last = starts;
    for (final (from, to) in pauses) {
      if (to <= from) return 'La reprise doit venir après la récréation.';
      if (from <= last || to >= ends) {
        return 'La récréation doit être entre le début et la fin des cours.';
      }
      last = to;
    }
    return null;
  }

  Map<String, dynamic> toMap(String school) => {
    'school_id': school,
    'class_id': klass,
    'weekdays': weekdays.toList()..sort(),
    'starts': text(starts),
    'ends': text(ends),
    for (final (i, prefix) in const ['break', 'break2'].indexed) ...{
      '${prefix}_starts': i < pauses.length ? text(pauses[i].$1) : null,
      '${prefix}_ends': i < pauses.length ? text(pauses[i].$2) : null,
    },
  };
}

typedef DayOff = ({String id, String name, DateTime from, DateTime to});

/// Heures et congés d'une école. Remplaçable dans les essais.
class SchoolHoursService {
  const SchoolHoursService();

  Future<(List<SchoolHours>, List<DayOff>)> load(String school) async {
    final (hours, off) = await (
      supabase
          .from('school_hours')
          .select()
          .eq('school_id', school)
          .order('starts', ascending: true),
      supabase
          .from('school_days_off')
          .select()
          .eq('school_id', school)
          .gte('ends_on', dateKey(DateTime.now()))
          .order('starts_on', ascending: true),
    ).wait;
    return (
      [for (final row in hours) SchoolHours.fromMap(row)],
      [
        for (final row in off)
          (
            id: row['id'].toString(),
            name: row['name'].toString(),
            from: DateTime.parse(row['starts_on'].toString()),
            to: DateTime.parse(row['ends_on'].toString()),
          ),
      ],
    );
  }

  Future<void> save(String school, SchoolHours hours) async {
    final table = supabase.from('school_hours');
    if (hours.id == null) {
      await table.insert(hours.toMap(school));
    } else {
      await table.update(hours.toMap(school)).eq('id', hours.id!);
    }
    _changed();
  }

  Future<void> addOff(
    String school,
    String name,
    DateTime from,
    DateTime to,
  ) async {
    await supabase.from('school_days_off').insert({
      'school_id': school,
      'name': name.trim(),
      'starts_on': dateKey(from),
      'ends_on': dateKey(to),
    });
    _changed();
  }

  Future<void> remove(String table, String id) async {
    await supabase.from(table).delete().eq('id', id);
    _changed();
  }

  void _changed() {
    CalendarService.changes.value++;
    NoticeService.soon();
  }
}
