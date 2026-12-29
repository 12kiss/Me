/// Un moment de la journée d'école.
enum BellKind {
  start('Début des cours'),
  pause('Récréation'),
  back('Reprise'),
  end('Fin des cours');

  const BellKind(this.label);
  final String label;
}

/// Un cours de l'emploi du temps, dans la journée.
typedef DayLesson = ({
  DateTime at,
  DateTime end,
  String title,
  String people,
  String room,
});

typedef Bell = ({BellKind kind, DateTime at});

/// Ce qui se passe maintenant, et ce qui vient après.
typedef SchoolMoment = ({String now, String next, double progress, bool open});

/// « 25 min », « 1 h 05 ».
String waitOf(Duration wait) {
  // Une minute commencée compte : on n'affiche jamais « dans 0 min ».
  final minutes = (wait.inSeconds / 60).ceil();
  if (minutes < 60) return '$minutes min';
  final rest = minutes % 60;
  return '${minutes ~/ 60} h${rest == 0 ? '' : ' ${rest.toString().padLeft(2, '0')}'}';
}

String clockOf(DateTime at) =>
    '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';

/// « 2026-12-27 », le jour tel que le serveur l'attend.
String dateKey(DateTime day) =>
    '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

/// La journée d'école d'une personne, calculée par le serveur : heures de sa
/// classe, récréations et jours sans cours.
class SchoolDay {
  const SchoolDay({
    required this.day,
    required this.school,
    this.klass = '',
    this.child = '',
    this.off,
    required this.bells,
    this.lessons = const [],
  });

  factory SchoolDay.fromMap(Map<dynamic, dynamic> row) {
    DateTime? at(String key) =>
        DateTime.tryParse(row[key]?.toString() ?? '')?.toLocal();
    final day = DateTime.parse(row['day'].toString());
    return SchoolDay(
      day: DateTime(day.year, day.month, day.day),
      school: row['school']?.toString() ?? '',
      klass: row['klass']?.toString() ?? '',
      child: row['child']?.toString() ?? '',
      off: row['off']?.toString(),
      bells: [
        for (final (kind, key) in const [
          (BellKind.start, 'starts'),
          (BellKind.pause, 'break_starts'),
          (BellKind.back, 'break_ends'),
          (BellKind.pause, 'break2_starts'),
          (BellKind.back, 'break2_ends'),
          (BellKind.end, 'ends'),
        ])
          if (at(key) case final time?) (kind: kind, at: time),
      ],
      lessons: [
        for (final l in (row['lessons'] as List?) ?? const [])
          (
            at: DateTime.parse(l['starts'].toString()).toLocal(),
            end: DateTime.parse(l['ends'].toString()).toLocal(),
            title: l['title'].toString(),
            people: l['with']?.toString() ?? '',
            room: l['room']?.toString() ?? '',
          ),
      ],
    );
  }

  final DateTime day;
  final String school, klass, child;

  /// Le nom du congé, quand il n'y a pas cours.
  final String? off;
  final List<Bell> bells;
  final List<DayLesson> lessons;

  /// L'enfant d'abord pour un parent, sinon la classe et l'école.
  String get title => [
    if (child.isNotEmpty) child,
    if (klass.isNotEmpty) klass,
    if (school.isNotEmpty) school,
  ].join(' · ');

  SchoolMoment moment(DateTime now) {
    if (off != null) {
      return (now: 'Pas de cours', next: off!, progress: 0, open: false);
    }
    if (bells.isEmpty) return (now: '', next: '', progress: 0, open: false);
    final first = bells.first.at, last = bells.last.at;
    final next = bells.where((bell) => bell.at.isAfter(now)).firstOrNull;
    if (next == null) {
      return (
        now: 'Les cours sont finis',
        next: 'Terminé à ${clockOf(last)}',
        progress: 1,
        open: false,
      );
    }
    final wait = waitOf(next.at.difference(now));
    if (next.kind == BellKind.start) {
      return (
        now: 'Début des cours à ${clockOf(first)}',
        next: 'Dans $wait',
        progress: 0,
        open: false,
      );
    }
    return (
      now: next.kind == BellKind.back ? 'C’est la récréation' : 'En cours',
      next: '${next.kind.label} dans $wait',
      progress:
          now.difference(first).inSeconds / last.difference(first).inSeconds,
      open: true,
    );
  }
}
