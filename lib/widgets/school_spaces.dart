import '../services/grades.dart';
import '../ui.dart';

import '../services/language_service.dart';
import '../screens/marks_page.dart' show averageOfMarks;
import 'nuit.dart';
import 'report_table.dart';
import 'school_photo.dart';

typedef SpaceRow = Map<String, dynamic>;

DateTime? _when(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '')?.toLocal();
num _num(Object? value) => num.tryParse(value?.toString() ?? '') ?? 0;

const _jours = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
const _mois = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

String dayLabel(DateTime day) =>
    '${_jours[day.weekday - 1]} ${day.day} ${_mois[day.month - 1]}';
String hourLabel(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
String markLabel(num value) => value
    .toStringAsFixed(1)
    .replaceFirst(RegExp(r'\.0$'), '')
    .replaceFirst('.', ',');

/// Moyenne sur 20 des copies corrigées. Rien si aucune note.
double? averageOf(Iterable<SpaceRow> submissions, List<SpaceRow> items) {
  final max = {for (final item in items) item['id']: item['max_points']};
  final marks = [
    for (final row in submissions)
      if (row['score'] != null && _num(max[row['item_id']]) > 0)
        _num(row['score']) / _num(max[row['item_id']]) * 20,
  ];
  return marks.isEmpty
      ? null
      : marks.fold<double>(0, (sum, mark) => sum + mark) / marks.length;
}

/// Part de jours présents, retards compris. Rien si l'appel n'a jamais été fait.
double? presenceOf(Iterable<SpaceRow> attendance) {
  if (attendance.isEmpty) return null;
  return attendance.where((row) => row['status'] != 'absent').length /
      attendance.length;
}

enum HomeworkState { todo, late, done, graded }

HomeworkState homeworkState(SpaceRow item, SpaceRow? answer, DateTime now) {
  if (answer != null) {
    return answer['score'] != null || answer['graded_at'] != null
        ? HomeworkState.graded
        : HomeworkState.done;
  }
  final due = _when(item['due_at']);
  return due != null && due.isBefore(now)
      ? HomeworkState.late
      : HomeworkState.todo;
}

extension HomeworkStateLabel on HomeworkState {
  String get label => switch (this) {
    HomeworkState.todo => 'À rendre',
    HomeworkState.late => 'En retard',
    HomeworkState.done => 'Rendu',
    HomeworkState.graded => 'Corrigé',
  };
  Color get color => switch (this) {
    HomeworkState.todo => Nuit.attention,
    HomeworkState.late => Nuit.alerte,
    HomeworkState.done => Nuit.info,
    HomeworkState.graded => Nuit.bon,
  };
}

/// Page simple de l'école : titre en dégradé et contenu centré.
class SpacePage extends StatelessWidget {
  const SpacePage({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: GlowTitle(title)),
    body: SpaceBody(child: child),
  );
}

class SpaceBody extends StatelessWidget {
  const SpaceBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        child: child,
      ),
    ),
  );
}

class SpacePanel extends StatelessWidget {
  const SpacePanel({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: Nuit.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: const BorderSide(color: Nuit.trait),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    ),
  );
}

class SpaceFigure extends StatelessWidget {
  const SpaceFigure(this.value, this.label, this.colors, {super.key});
  final String value;
  final String label;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => Container(
    alignment: Alignment.center,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0x33FFFFFF)),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ),
    ),
    child: OnColor(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            child: Text(
              value,
              style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(translate(context, label)),
          ),
        ],
      ),
    ),
  );
}

const figureColors = [
  [Color(0xFF0E7490), Color(0xFF1E40AF)],
  [Color(0xFF0F766E), Color(0xFF166534)],
  [Color(0xFFB45309), Color(0xFF9F1239)],
  [Color(0xFF7E22CE), Color(0xFF9D174D)],
];

enum SchoolView { courses, homework, dashboard, report, attendance }

/// « Mon tableau de bord » : les chiffres de l'élève, calculés sur ses vraies données.
class StudentDashboard extends StatelessWidget {
  const StudentDashboard({
    super.key,
    required this.items,
    required this.submissions,
    required this.attendance,
    required this.subjects,
    required this.now,
    this.onOpen,
    this.onOpenItem,
    this.marks = const [],
  });

  /// Les notes données par l'école, sur papier ou en ligne.
  final List<SpaceRow> marks;
  final List<SpaceRow> items, submissions, attendance, subjects;
  final DateTime now;
  final ValueChanged<SchoolView>? onOpen;
  final ValueChanged<SpaceRow>? onOpenItem;

  @override
  Widget build(BuildContext context) {
    final average = marks.isEmpty
        ? averageOf(submissions, items)
        : averageOfMarks(marks);
    final presence = presenceOf(attendance);
    final answered = {for (final row in submissions) row['item_id']};
    final todo = items.where(
      (item) => item['kind'] == 'assignment' && !answered.contains(item['id']),
    );
    final lessons = items.where((item) => item['kind'] == 'timetable');
    final next = [
      for (final lesson in lessons)
        if (_when(lesson['starts_at']) case final start?)
          if (!start.isBefore(now)) (lesson, start),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final work = todo.toList()
      ..sort(
        (a, b) => (_when(a['due_at']) ?? DateTime(2100)).compareTo(
          _when(b['due_at']) ?? DateTime(2100),
        ),
      );
    final names = {for (final s in subjects) s['id']: s['name']};
    String titleOf(SpaceRow item) => [
      names[item['subject_id']],
      item['title'],
    ].whereType<Object>().join(' · ');
    final byItem = {for (final item in items) item['id']: item['subject_id']};
    final bySubject = [
      for (final subject in subjects)
        (
          subject['name'].toString(),
          marks.isEmpty
              ? averageOf(
                  submissions.where(
                    (row) => byItem[row['item_id']] == subject['id'],
                  ),
                  items,
                )
              : averageOfMarks(
                  marks.where((m) => m['subject_id'] == subject['id']),
                ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlowGrid(
          height: 96,
          children: [
            SpaceFigure(
              average == null ? '—' : '${markLabel(average)}/20',
              'Moyenne',
              figureColors[0],
            ),
            SpaceFigure(
              presence == null ? '—' : '${(presence * 100).round()} %',
              'Présences',
              figureColors[1],
            ),
            SpaceFigure('${todo.length}', 'Devoirs à faire', figureColors[2]),
            SpaceFigure('${lessons.length}', 'Cours', figureColors[3]),
          ],
        ),
        const SizedBox(height: 14),
        _NextLesson(
          title: next.isEmpty ? null : titleOf(next.first.$1),
          start: next.isEmpty ? null : next.first.$2,
          onTap: onOpen == null ? null : () => onOpen!(SchoolView.courses),
        ),
        const SizedBox(height: 14),
        if (onOpen != null) ...[
          GlowGrid(
            height: 118,
            children: [
              for (final (view, icon, color, name) in const [
                (
                  SchoolView.homework,
                  Icons.assignment_rounded,
                  Nuit.orange,
                  'Devoirs',
                ),
                (
                  SchoolView.attendance,
                  Icons.fact_check_rounded,
                  Nuit.vert,
                  'Présences',
                ),
                (
                  SchoolView.report,
                  Icons.description_rounded,
                  Nuit.bleu,
                  'Bulletin',
                ),
                (
                  SchoolView.courses,
                  Icons.calendar_month_rounded,
                  Nuit.rose,
                  'Calendrier',
                ),
              ])
                GlowTile(
                  icon: icon,
                  color: color,
                  title: name,
                  onTap: () => onOpen!(view),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        SpacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '📝 ${translate(context, 'Mes devoirs')}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              if (work.isEmpty) const Text('🎉 Rien à rendre pour le moment.'),
              for (final item in work.take(5))
                InkWell(
                  onTap: onOpenItem == null ? null : () => onOpenItem!(item),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 11,
                          color: homeworkState(item, null, now).color,
                        ),
                        const SizedBox(width: 9),
                        Expanded(child: Text(titleOf(item))),
                        if (_when(item['due_at']) case final due?)
                          Text(
                            dayLabel(due),
                            style: const TextStyle(
                              color: Nuit.soft,
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        SpacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '📚 Mes cours et mes points',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              if (bySubject.isEmpty)
                const Text('Aucune matière pour le moment.'),
              for (final (index, (name, mark)) in bySubject.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(name)),
                          Text(
                            mark == null ? '—' : '${markLabel(mark)}/20',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      LinearProgressIndicator(
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(7),
                        backgroundColor: Nuit.trait,
                        color: Nuit.at(index),
                        value: (mark ?? 0) / 20,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Le prochain cours, en grand.
class _NextLesson extends StatelessWidget {
  const _NextLesson({this.title, this.start, this.onTap});
  final String? title;
  final DateTime? start;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: Nuit.carte,
      borderRadius: BorderRadius.circular(26),
      boxShadow: const [
        BoxShadow(
          color: Color(0x55C0267E),
          blurRadius: 24,
          offset: Offset(0, 10),
        ),
      ],
    ),
    clipBehavior: Clip.antiAlias,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: OnColor(
            child: Row(
              children: [
                const Icon(Icons.rocket_launch_rounded, size: 38),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(translate(context, 'Prochain cours')),
                      Text(
                        title ?? 'Aucun cours programmé',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (start case final start?)
                        Text('${dayLabel(start)} · ${hourLabel(start)}'),
                    ],
                  ),
                ),
                if (onTap != null) const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// « Mes devoirs » avec les filtres Tous, À rendre, En retard, Rendu.
class HomeworkView extends StatefulWidget {
  const HomeworkView({
    super.key,
    required this.items,
    required this.submissions,
    required this.subjects,
    required this.now,
    required this.onOpen,
    this.staff = false,
  });
  final List<SpaceRow> items, submissions, subjects;
  final DateTime now;
  final ValueChanged<SpaceRow> onOpen;

  /// Pour l'enseignant : le nombre de copies reçues au lieu de l'état.
  final bool staff;

  @override
  State<HomeworkView> createState() => _HomeworkViewState();
}

class _HomeworkViewState extends State<HomeworkView> {
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final subject = {for (final s in widget.subjects) s['id']: s['name']};
    final answers = {for (final s in widget.submissions) s['item_id']: s};
    final works =
        [
          for (final item in widget.items)
            if (item['kind'] == 'assignment')
              (item, homeworkState(item, answers[item['id']], widget.now)),
        ]..sort(
          (a, b) => (_when(a.$1['due_at']) ?? DateTime(2100)).compareTo(
            _when(b.$1['due_at']) ?? DateTime(2100),
          ),
        );
    bool shown(int filter, HomeworkState state) => switch (filter) {
      1 => state == HomeworkState.todo,
      2 => state == HomeworkState.late,
      3 => state == HomeworkState.done || state == HomeworkState.graded,
      _ => true,
    };
    final list = works.where((w) => shown(_filter, w.$2)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.staff)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, name) in const [
                  'Tous',
                  'À rendre',
                  'En retard',
                  'Rendu',
                ].indexed)
                  ChoiceChip(
                    label: Text(
                      '$name ${works.where((w) => shown(i, w.$2)).length}',
                    ),
                    selected: _filter == i,
                    backgroundColor: Nuit.at(i).withValues(alpha: .3),
                    side: BorderSide(color: Nuit.at(i)),
                    labelStyle: TextStyle(
                      color: _filter == i ? Nuit.ink : Nuit.fort,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => setState(() => _filter = i),
                  ),
              ],
            ),
          ),
        if (list.isEmpty) const SpacePanel(child: Text('🎉 Aucun devoir ici.')),
        for (final (item, state) in list)
          SpacePanel(
            onTap: () => widget.onOpen(item),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    subject[item['subject_id']],
                    item['title'],
                  ].whereType<Object>().join(' · '),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Icon(
                      Icons.circle,
                      size: 12,
                      color: widget.staff ? Nuit.aqua : state.color,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        [
                          widget.staff
                              ? '${widget.submissions.where((s) => s['item_id'] == item['id']).length} copie(s) reçue(s)'
                              : state.label,
                          if (_when(item['due_at']) case final due?)
                            'pour le ${dayLabel(due)}',
                        ].join(' · '),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// « Présences » : pourcentage, absences et calendrier du mois.
class AttendanceView extends StatefulWidget {
  const AttendanceView({
    super.key,
    required this.attendance,
    required this.now,
    this.note = 'Seul un parent peut justifier une absence.',
  });
  final List<SpaceRow> attendance;
  final DateTime now;
  final String note;

  @override
  State<AttendanceView> createState() => _AttendanceViewState();
}

class _AttendanceViewState extends State<AttendanceView> {
  late DateTime _month = DateTime(widget.now.year, widget.now.month);

  @override
  Widget build(BuildContext context) {
    final presence = presenceOf(widget.attendance);
    final byDay = <String, String>{};
    for (final row in widget.attendance) {
      final day = row['day'].toString().split('T').first;
      // Avec plusieurs classes le même jour, l'absence reste visible.
      if (byDay[day] != 'absent') byDay[day] = row['status'].toString();
    }
    final count = DateTime(_month.year, _month.month + 1, 0).day;
    String key(int day) =>
        '${_month.year}-${_month.month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
    void move(int step) =>
        setState(() => _month = DateTime(_month.year, _month.month + step));
    return Column(
      children: [
        GlowGrid(
          height: 96,
          children: [
            SpaceFigure(
              presence == null ? '—' : '${(presence * 100).round()} %',
              'Présence',
              figureColors[0],
            ),
            SpaceFigure(
              '${widget.attendance.where((r) => r['status'] == 'absent').length}',
              'Absences',
              figureColors[1],
            ),
          ],
        ),
        const SizedBox(height: 12),
        SpacePanel(
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: tr('Mois précédent'),
                    onPressed: () => move(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: Text(
                      '${_mois[_month.month - 1]} ${_month.year}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Mois suivant'),
                    onPressed: () => move(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              GridView.count(
                crossAxisCount: 7,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 1.5,
                mainAxisSpacing: 5,
                crossAxisSpacing: 5,
                children: [
                  for (final day in const ['L', 'M', 'M', 'J', 'V', 'S', 'D'])
                    Center(
                      child: Text(
                        day,
                        style: const TextStyle(color: Nuit.soft),
                      ),
                    ),
                  for (var i = 1; i < _month.weekday; i++) const SizedBox(),
                  for (var day = 1; day <= count; day++)
                    Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: switch (byDay[key(day)]) {
                          'present' => const Color(0xFF15803D),
                          'absent' => const Color(0xFFBE3144),
                          'late' => const Color(0xFFA16207),
                          _ => null,
                        },
                      ),
                      child: Text(
                        '$day',
                        style: TextStyle(
                          color: byDay[key(day)] == null
                              ? Nuit.soft
                              : Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Text('🟩 Présent · 🟥 Absent · 🟨 Retard'),
            ],
          ),
        ),
        SpacePanel(child: Text('📄 ${widget.note}')),
      ],
    );
  }
}

/// « Cours en ligne » : les 7 prochains jours, puis les cours du jour choisi.
class CoursesView extends StatefulWidget {
  const CoursesView({
    super.key,
    required this.items,
    required this.subjects,
    required this.now,
    required this.onOpen,
  });
  final List<SpaceRow> items, subjects;
  final DateTime now;
  final ValueChanged<SpaceRow> onOpen;

  @override
  State<CoursesView> createState() => _CoursesViewState();
}

class _CoursesViewState extends State<CoursesView> {
  int? _day;

  @override
  Widget build(BuildContext context) {
    final subject = {for (final s in widget.subjects) s['id']: s['name']};
    final today = DateTime(widget.now.year, widget.now.month, widget.now.day);
    final days = [
      for (var i = 0; i < 7; i++)
        DateTime(today.year, today.month, today.day + i),
    ];
    bool same(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;
    final lessons = [
      for (final item in widget.items)
        if (item['kind'] == 'timetable')
          if (_when(item['starts_at']) case final start?)
            if (!start.isBefore(today)) (item, start),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final shown = _day == null
        ? lessons
        : lessons.where((l) => same(l.$2, days[_day!])).toList();
    return Column(
      children: [
        Row(
          children: [
            for (final (i, day) in days.indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() => _day = _day == i ? null : i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: _day == i ? null : Nuit.trait,
                        gradient: _day == i ? Nuit.mine : null,
                      ),
                      child: DefaultTextStyle.merge(
                        style: TextStyle(
                          color: _day == i ? Nuit.ink : Nuit.fort,
                        ),
                        child: Column(
                          children: [
                            Text(
                              _jours[day.weekday - 1],
                              style: const TextStyle(fontSize: 12),
                            ),
                            Text(
                              '${day.day}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Icon(
                              Icons.circle,
                              size: 6,
                              color: lessons.any((l) => same(l.$2, day))
                                  ? Nuit.aqua
                                  : Colors.transparent,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (shown.isEmpty)
          const SpacePanel(child: Text('📅 Aucun cours programmé.')),
        for (final (item, start) in shown)
          SpacePanel(
            onTap: () => widget.onOpen(item),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '📚 ${[subject[item['subject_id']], item['title']].whereType<Object>().join(' · ')}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text('${dayLabel(start)} · ${hourLabel(start)}'),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () => widget.onOpen(item),
                  child: const Text('Voir le cours'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// « Bulletin » : le document blanc de la simulation, par période.
class ReportsView extends StatefulWidget {
  const ReportsView({
    super.key,
    required this.school,
    required this.reports,
    required this.terms,
    required this.classes,
    required this.nameFor,
    required this.onDownload,
    this.photoFor,
    this.linesFor,
  });
  final String? Function(SpaceRow)? photoFor;

  /// Les matières d'un bulletin, lues quand on l'ouvre.
  final Future<List<SpaceRow>> Function(String report)? linesFor;
  final String school;
  final List<SpaceRow> reports, terms, classes;
  final String Function(String) nameFor;
  final ValueChanged<SpaceRow> onDownload;

  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView> {
  String? _term, _class;

  @override
  Widget build(BuildContext context) {
    final terms = widget.terms
        .where((t) => widget.reports.any((r) => r['term_id'] == t['id']))
        .toList();
    if (widget.reports.isEmpty) {
      return const SpacePanel(child: Text('📄 Aucun bulletin publié.'));
    }
    final selected = _term ?? terms.firstOrNull?['id']?.toString();
    final classes = {for (final c in widget.classes) c['id']: c['name']};
    final here = {for (final r in widget.reports) r['class_id']};
    final klass = here.contains(_class) ? _class : here.first;
    final shown =
        [
          for (final r in widget.reports)
            if (r['class_id'] == klass &&
                (selected == null || r['term_id'].toString() == selected))
              r,
        ]..sort(
          (a, b) => ((a['rank'] as num?) ?? 1e9).compareTo(
            (b['rank'] as num?) ?? 1e9,
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (here.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DropdownButtonFormField<Object?>(
              initialValue: klass,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Classe')),
              items: [
                for (final id in here)
                  DropdownMenuItem(
                    value: id,
                    child: Text.user('${classes[id] ?? '—'}'),
                  ),
              ],
              onChanged: (v) => setState(() => _class = v?.toString()),
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final term in terms)
              ChoiceChip(
                label: Text(term['name'].toString()),
                selected: selected == term['id'].toString(),
                labelStyle: TextStyle(
                  color: selected == term['id'].toString()
                      ? Nuit.ink
                      : Nuit.fort,
                ),
                onSelected: (_) =>
                    setState(() => _term = term['id'].toString()),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (shown.length <= 3)
          for (final report in shown) ..._card(report, classes)
        else
          for (final report in shown)
            GlowRow(
              icon: Icons.description_rounded,
              color: Nuit.of(widget.nameFor(report['student_id'].toString())),
              title: widget.nameFor(report['student_id'].toString()),
              subtitle: [
                if (report['percent'] != null) '${points(report['percent'])} %',
                if (report['rank'] != null)
                  '${tr('Place')} ${report['rank']} / ${report['class_size']}',
                if (report['signed_at'] != null) tr('Signé par le parent'),
              ].join(' · '),
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => SpacePage(
                    title: 'Bulletin',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: _card(report, classes),
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }

  List<Widget> _card(SpaceRow report, Map<Object?, Object?> classes) => [
    Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FF),
        borderRadius: BorderRadius.circular(24),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Nuit.ink),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.user(widget.school),
                      const SizedBox(height: 4),
                      Text(
                        'Bulletin de ${widget.nameFor(report['student_id'].toString())}',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text('Classe ${classes[report['class_id']] ?? '—'}'),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                IdPhoto(widget.photoFor?.call(report), width: 72),
              ],
            ),
            const Divider(height: 24, color: Color(0x33080B22)),
            if (widget.linesFor != null)
              _Lines(widget.linesFor!, report['id'].toString()),
            Text(report['summary'].toString()),
            if (conducts[report['conduct']] case final c?)
              Text('Conduite : $c'),
            if ('${report['remark'] ?? ''}'.isNotEmpty)
              Text.user(
                '« ${report['remark']} »',
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
            if (report['signed_at'] != null) ...[
              const SizedBox(height: 10),
              const Text(
                '✅ Signé par le parent',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ],
        ),
      ),
    ),
    const SizedBox(height: 10),
    OutlinedButton.icon(
      onPressed: () => widget.onDownload(report),
      icon: const Icon(Icons.download_rounded),
      label: const Text('Télécharger en PDF'),
    ),
    const SizedBox(height: 14),
  ];
}

class _Lines extends StatefulWidget {
  const _Lines(this.read, this.report);
  final Future<List<SpaceRow>> Function(String report) read;
  final String report;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> {
  late final _rows = widget.read(widget.report);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _rows,
    builder: (_, found) => switch (found.data) {
      null when found.connectionState != ConnectionState.done => const Padding(
        padding: EdgeInsets.only(bottom: 12),
        child: LinearProgressIndicator(),
      ),
      final rows? when rows.isNotEmpty => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: ReportTable(rows, ink: Nuit.ink),
      ),
      _ => const SizedBox.shrink(),
    },
  );
}

/// Fiche de suivi d'un élève, pour la direction et l'enseignant.
class StudentSheet extends StatelessWidget {
  const StudentSheet({
    super.key,
    required this.items,
    required this.submissions,
    required this.attendance,
    required this.now,
    required this.onAttendance,
  });
  final List<SpaceRow> items, submissions, attendance;
  final DateTime now;
  final VoidCallback onAttendance;

  @override
  Widget build(BuildContext context) {
    final answers = {for (final row in submissions) row['item_id']: row};
    final late = items
        .where(
          (item) =>
              item['kind'] == 'assignment' &&
              homeworkState(item, answers[item['id']], now) ==
                  HomeworkState.late,
        )
        .length;
    final average = averageOf(submissions, items);
    final absences = attendance.where((r) => r['status'] == 'absent').length;
    return Column(
      children: [
        GlowRow(
          icon: Icons.fact_check_rounded,
          color: Nuit.vert,
          title: 'Présence',
          subtitle: attendance.isEmpty
              ? 'Aucun appel enregistré'
              : '${attendance.length - absences} jours sur ${attendance.length}',
          onTap: onAttendance,
        ),
        GlowRow(
          icon: Icons.assignment_rounded,
          color: Nuit.orange,
          title: 'Devoirs',
          subtitle: '${submissions.length} rendu(s) · $late en retard',
        ),
        GlowRow(
          icon: Icons.bar_chart_rounded,
          color: Nuit.bleu,
          title: 'Moyenne',
          subtitle: average == null
              ? 'Pas encore de note'
              : '${markLabel(average)} sur 20',
        ),
        if (absences > 0)
          GlowRow(
            icon: Icons.warning_amber_rounded,
            color: Nuit.rouge,
            title: 'Alerte',
            subtitle: '$absences absence(s). Les parents reliés sont prévenus.',
          ),
        const GlowRow(
          icon: Icons.lock_rounded,
          color: Nuit.violet,
          title: 'Vie privée',
          subtitle: 'Les messages personnels restent privés',
        ),
      ],
    );
  }
}

/// Fiche de suivi d'un enseignant, pour la direction.
class TeacherSheet extends StatelessWidget {
  const TeacherSheet({
    super.key,
    required this.teacher,
    required this.items,
    required this.submissions,
    required this.now,
  });
  final String teacher;
  final List<SpaceRow> items, submissions;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final own = items.where((i) => i['created_by'] == teacher).toList();
    final ids = {for (final item in own) item['id']};
    final lessons = own.where((i) => i['kind'] == 'timetable').toList();
    final given = lessons.where(
      (i) => _when(i['starts_at'])?.isBefore(now) ?? false,
    );
    final next = [
      for (final lesson in lessons)
        if (_when(lesson['starts_at']) case final start?)
          if (!start.isBefore(now)) (lesson, start),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final copies = submissions.where((s) => ids.contains(s['item_id']));
    final graded = copies.where((s) => s['graded_at'] != null);
    return Column(
      children: [
        GlowRow(
          icon: Icons.co_present_rounded,
          color: Nuit.bleu,
          title: 'Cours donnés',
          subtitle: '${given.length} sur ${lessons.length} programmés',
        ),
        GlowRow(
          icon: Icons.assignment_turned_in_rounded,
          color: Nuit.violet,
          title: 'Devoirs corrigés',
          subtitle: '${graded.length} sur ${copies.length} copies reçues',
        ),
        GlowRow(
          icon: Icons.event_rounded,
          color: Nuit.cyan,
          title: 'Prochain cours',
          subtitle: next.isEmpty
              ? 'Aucun cours programmé'
              : '${next.first.$1['title']} · ${dayLabel(next.first.$2)} à ${hourLabel(next.first.$2)}',
        ),
      ],
    );
  }
}

/// « La partie école est fermée » pour une personne sans école.
class NoSchoolCard extends StatelessWidget {
  const NoSchoolCard({super.key, required this.onJoin});
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) => SpacePanel(
    child: Column(
      children: [
        const GlowIcon(Icons.lock_open_rounded, color: Nuit.violet, size: 62),
        const SizedBox(height: 6),
        const SizedBox(height: 6),
        const Text(
          'La partie école est fermée',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Les messages, les appels et les statuts restent gratuits.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 14),
        EnvolButton(label: 'Rejoindre mon école', onPressed: onJoin),
      ],
    ),
  );
}
