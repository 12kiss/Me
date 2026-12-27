import 'dart:async';

import 'package:intl/intl.dart';

import '../ui.dart';

import 'package:url_launcher/url_launcher.dart';

import '../services/calendar.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';
import '../widgets/school_strip.dart';
import 'school_workspace_page.dart';
import 'task_editor_page.dart';

/// La couleur, l'icône et le nom de chaque sorte de ligne.
({Color color, IconData icon, String name}) calendarLook(CalendarKind kind) =>
    switch (kind) {
      CalendarKind.course => (
        color: Nuit.bleu,
        icon: Icons.school_rounded,
        name: 'Cours',
      ),
      CalendarKind.homework => (
        color: Nuit.orange,
        icon: Icons.assignment_rounded,
        name: 'Devoir',
      ),
      CalendarKind.event => (
        color: Nuit.vert,
        icon: Icons.event_rounded,
        name: 'Événement',
      ),
      CalendarKind.task => (
        color: Nuit.violet,
        icon: Icons.task_alt_rounded,
        name: 'Ma tâche',
      ),
    };

String hourOf(DateTime at) => DateFormat('HH:mm').format(at);

/// Cours, devoirs, événements et tâches privées, jour par jour.
class CalendarPage extends StatefulWidget {
  const CalendarPage({
    super.key,
    this.service = const CalendarService(),
    this.now = DateTime.now,
  });
  final CalendarService service;
  final DateTime Function() now;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _day = _dayOf(widget.now());
  late DateTime _month = DateTime(_day.year, _day.month);
  CalendarData? _data;
  CalendarKind? _only;
  bool _failed = false;
  int _asked = 0;

  static DateTime _dayOf(DateTime at) => DateTime(at.year, at.month, at.day);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final ask = ++_asked;
    try {
      final data = await widget.service.load(_month);
      if (!mounted || ask != _asked) return;
      setState(() {
        _data = data;
        _failed = false;
      });
    } catch (_) {
      if (mounted && ask == _asked) setState(() => _failed = true);
    }
  }

  void _move(int months) {
    final today = _dayOf(widget.now());
    setState(() {
      _month = DateTime(_month.year, _month.month + months);
      _day = _month.year == today.year && _month.month == today.month
          ? today
          : _month;
    });
    unawaited(_load());
  }

  void _today() {
    final today = _dayOf(widget.now());
    final other = today.month != _month.month || today.year != _month.year;
    setState(() {
      _day = today;
      _month = DateTime(today.year, today.month);
    });
    if (other) unawaited(_load());
  }

  List<CalendarEntry> _filter(List<CalendarEntry> all) => [
    for (final entry in all)
      if (_only == null || entry.kind == _only) entry,
  ];

  Future<void> _edit([MyTask? task]) async {
    final now = widget.now();
    final saved = await Navigator.push<MyTask>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskEditorPage(
          task: task,
          day: _day,
          hour: _day == _dayOf(now) ? (now.hour + 1).clamp(0, 23) : 8,
          save: widget.service.save,
        ),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() {
      _day = _dayOf(saved.due);
      _month = DateTime(_day.year, _day.month);
    });
    await _load();
    if (mounted) {
      showMsg(context, task == null ? 'Tâche ajoutée.' : 'Tâche modifiée.');
    }
  }

  Future<void> _check(CalendarEntry entry) async {
    try {
      await widget.service.check(entry.task!, entry.start, !entry.done);
      await _load();
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Vérifie Internet, puis réessaie.', isError: true);
      }
    }
  }

  Future<void> _remove(CalendarEntry entry) async {
    final repeated = entry.task != null && entry.task!.repeat != 'none';
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          entry.kind == CalendarKind.task
              ? 'Supprimer cette tâche ?'
              : 'Supprimer cet événement ?',
        ),
        content: Text(
          repeated
              ? '« ${entry.title} » sera supprimée pour toutes les dates.'
              : '« ${entry.title} » sera retiré de ton calendrier.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await widget.service.remove(entry);
      await _load();
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Suppression impossible.', isError: true);
      }
    }
  }

  Future<void> _open(CalendarEntry entry) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _Details(entry, late: entry.late(widget.now())),
    );
    if (!mounted) return;
    switch (action) {
      case 'check':
        await _check(entry);
      case 'edit':
        await _edit(entry.task);
      case 'remove':
        await _remove(entry);
      case 'school':
        await openSchool(context, entry.school!);
        if (mounted) await _load();
      case 'link':
        await launchUrl(
          Uri.parse(entry.link),
          mode: LaunchMode.externalApplication,
        );
    }
  }

  Widget _grid() {
    final words = MaterialLocalizations.of(context);
    final today = _dayOf(widget.now());
    final first = _month.subtract(Duration(days: (_month.weekday - 1) % 7));
    final weeks =
        ((_month.weekday - 1 + DateTime(_month.year, _month.month + 1, 0).day) /
                7)
            .ceil();
    final last = DateTime(first.year, first.month, first.day + weeks * 7);
    final marks = <DateTime, Set<CalendarKind>>{};
    for (final entry in _filter(_data?.between(first, last) ?? const [])) {
      (marks[_dayOf(entry.start)] ??= {}).add(entry.kind);
    }
    final month = words.formatMonthYear(_month);
    return GestureDetector(
      onHorizontalDragEnd: (drag) {
        final speed = drag.primaryVelocity ?? 0;
        if (speed.abs() > 200) _move(speed < 0 ? 1 : -1);
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
        decoration: BoxDecoration(
          color: Nuit.card,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Nuit.line),
        ),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: tr('Mois précédent'),
                  onPressed: () => _move(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    month[0].toUpperCase() + month.substring(1),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Mois suivant'),
                  onPressed: () => _move(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            Row(
              children: [
                for (var i = 1; i <= 7; i++)
                  Expanded(
                    child: Text(
                      words.narrowWeekdays[i % 7],
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Nuit.soft,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            for (var week = 0; week < weeks; week++)
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final day = DateTime(
                            first.year,
                            first.month,
                            first.day + week * 7 + i,
                          );
                          return _DayCell(
                            day: day,
                            marks: marks[day] ?? const {},
                            today: day == today,
                            selected: day == _day,
                            outside: day.month != _month.month,
                            onTap: () {
                              final other = day.month != _month.month;
                              setState(() {
                                _day = day;
                                if (other) {
                                  _month = DateTime(day.year, day.month);
                                }
                              });
                              if (other) unawaited(_load());
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _chips() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      children: [
        for (final (kind, label) in const [
          (null, 'Tout'),
          (CalendarKind.course, 'Cours'),
          (CalendarKind.homework, 'Devoirs'),
          (CalendarKind.task, 'Mes tâches'),
          (CalendarKind.event, 'Événements'),
        ])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              avatar: kind == null
                  ? null
                  : CircleAvatar(
                      radius: 5,
                      backgroundColor: calendarLook(kind).color,
                    ),
              label: Text(label),
              selected: _only == kind,
              onSelected: (_) => setState(() => _only = kind),
            ),
          ),
      ],
    ),
  );

  List<Widget> _lists(CalendarData data) {
    final words = MaterialLocalizations.of(context);
    final now = widget.now();
    final today = _dayOf(now);
    final entries = _filter(data.on(_day));
    final late = _day != today
        ? const <CalendarEntry>[]
        : [
            for (final entry in _filter(
              data.between(today.subtract(const Duration(days: 30)), today),
            ))
              if (entry.late(now) && (entry.task?.repeat ?? 'none') == 'none')
                entry,
          ];
    final next = _filter(
      data.between(
        DateTime(_day.year, _day.month, _day.day + 1),
        DateTime(_day.year, _day.month, _day.day + 15),
      ),
    ).where((entry) => !entry.done).take(6).toList();
    final full = words.formatFullDate(_day);
    Widget row(CalendarEntry entry, {bool date = false}) => EntryRow(
      entry,
      date: date,
      late: entry.late(now),
      onTap: () => _open(entry),
      onCheck: entry.task == null ? null : () => _check(entry),
    );
    return [
      if (data.offline)
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text(
            'Pas de réseau : voici la dernière copie gardée dans ton appareil.',
            style: TextStyle(color: Nuit.soft),
          ),
        ),
      GlowTitle(
        _day == today
            ? 'Aujourd’hui'
            : full[0].toUpperCase() + full.substring(1),
        size: 20,
      ),
      const SizedBox(height: 6),
      if (_only == null || _only == CalendarKind.course)
        for (final day in data.school(_day)) SchoolStrip(day, now: now),
      if (entries.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            _only == null ? 'Rien de prévu ce jour.' : 'Rien ici pour ce jour.',
            style: const TextStyle(color: Nuit.soft, fontSize: 15),
          ),
        ),
      for (final entry in entries) row(entry),
      if (late.isNotEmpty) ...[
        const SizedBox(height: 18),
        const GlowTitle('À rattraper', size: 18),
        const SizedBox(height: 6),
        for (final entry in late.reversed.take(5)) row(entry, date: true),
      ],
      if (next.isNotEmpty) ...[
        const SizedBox(height: 18),
        const GlowTitle('À venir', size: 18),
        const SizedBox(height: 6),
        for (final entry in next) row(entry, date: true),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final below = <Widget>[
      if (data != null)
        ..._lists(data)
      else if (_failed)
        Center(
          child: Column(
            children: [
              const SizedBox(height: 30),
              const Text('Le calendrier n’a pas pu s’ouvrir.'),
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Réessayer'),
              ),
            ],
          ),
        )
      else
        const Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: CircularProgressIndicator()),
        ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const GlowTitle('Calendrier', size: 26),
        actions: [
          TextButton(onPressed: _today, child: const Text('Aujourd’hui')),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _edit,
        backgroundColor: Nuit.main,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_task_rounded),
        label: const Text('Ajouter une tâche'),
      ),
      body: LayoutBuilder(
        builder: (context, box) => RefreshIndicator(
          onRefresh: _load,
          child: box.maxWidth >= 860
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 430,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 6, 10, 24),
                        children: [_grid(), _chips()],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(14, 10, 24, 100),
                        children: below,
                      ),
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                  children: [_grid(), _chips(), ...below],
                ),
        ),
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.marks,
    required this.today,
    required this.selected,
    required this.outside,
    required this.onTap,
  });
  final DateTime day;
  final Set<CalendarKind> marks;
  final bool today, selected, outside;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: tr(
      '${MaterialLocalizations.of(context).formatFullDate(day)}${marks.isEmpty ? '' : ', ${marks.map((k) => calendarLook(k).name).join(', ')}'}',
    ),
    excludeSemantics: true,
    child: InkResponse(
      onTap: onTap,
      radius: 26,
      child: SizedBox(
        height: 50,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: selected ? Nuit.bulle : null,
                border: today && !selected
                    ? Border.all(color: Nuit.aqua, width: 1.6)
                    : null,
              ),
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: today || selected
                      ? FontWeight.w800
                      : FontWeight.w600,
                  color: selected
                      ? Colors.white
                      : outside
                      ? Nuit.soft.withValues(alpha: .5)
                      : Nuit.fort,
                ),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 6,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final kind in CalendarKind.values)
                    if (marks.contains(kind))
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: calendarLook(kind).color,
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Ce qu'il faut savoir d'un devoir en un mot.
({String text, Color color})? entryState(CalendarEntry entry, bool late) {
  if (entry.kind != CalendarKind.homework) return null;
  if (entry.score != null) {
    return (
      text:
          'Note ${entry.score}${entry.points == null ? '' : '/${entry.points}'}',
      color: Nuit.vert,
    );
  }
  if (entry.done) return (text: 'Rendu', color: Nuit.vert);
  if (!entry.tracked) return null;
  return late
      ? (text: 'En retard', color: Nuit.rouge)
      : (text: 'À rendre', color: Nuit.orange);
}

class EntryRow extends StatelessWidget {
  const EntryRow(
    this.entry, {
    super.key,
    this.date = false,
    this.late = false,
    required this.onTap,
    this.onCheck,
  });
  final CalendarEntry entry;
  final bool date, late;
  final VoidCallback onTap;
  final VoidCallback? onCheck;

  @override
  Widget build(BuildContext context) {
    final look = calendarLook(entry.kind);
    final state = entryState(entry, late);
    final struck = entry.kind == CalendarKind.task && entry.done;
    final about = [
      look.name,
      if (entry.subject.isNotEmpty) entry.subject,
      if (entry.group.isNotEmpty) entry.group,
    ].join(' · ');
    return GlowCard(
      color: look.color,
      onTap: onTap,
      child: IntrinsicHeight(
        child: Row(
          children: [
            Container(width: 5, color: look.color),
            SizedBox(
              width: 74,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (date)
                    Text(
                      MaterialLocalizations.of(context)
                          .formatShortMonthDay(entry.start),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12.5, color: Nuit.soft),
                    ),
                  Text(
                    entry.allDay ? 'Journée' : hourOf(entry.start),
                    style: TextStyle(
                      fontSize: entry.allDay ? 14 : 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.user(
                      entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: struck ? Nuit.soft : Nuit.text,
                        decoration: struck ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      about,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: Nuit.soft),
                    ),
                  ],
                ),
              ),
            ),
            if (state != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: _Tag(state.text, state.color),
              ),
            if (onCheck != null)
              IconButton(
                tooltip: tr(entry.done ? 'Remettre à faire' : 'C’est fait'),
                onPressed: onCheck,
                icon: Icon(
                  entry.done
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 28,
                  color: entry.done
                      ? Nuit.vert
                      : late
                      ? Nuit.alerte
                      : Nuit.soft,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .2),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w800,
        color: Nuit.tint(color, .45),
      ),
    ),
  );
}

/// Tous les détails, avec ce qu'on peut faire.
class _Details extends StatelessWidget {
  const _Details(this.entry, {required this.late});
  final CalendarEntry entry;
  final bool late;

  @override
  Widget build(BuildContext context) {
    final look = calendarLook(entry.kind);
    final words = MaterialLocalizations.of(context);
    final state = entryState(entry, late);
    final task = entry.task;
    final end = entry.end;
    final sameDay =
        end != null &&
        end.year == entry.start.year &&
        end.month == entry.start.month &&
        end.day == entry.start.day;
    final when = entry.allDay
        ? 'Toute la journée'
        : end == null
        ? '${entry.kind == CalendarKind.homework ? 'Avant ' : ''}${hourOf(entry.start)}'
        : sameDay
        ? '${hourOf(entry.start)} à ${hourOf(end)}'
        : '${hourOf(entry.start)}, jusqu’au ${words.formatMediumDate(end)} à ${hourOf(end)}';
    final link = Uri.tryParse(entry.link);
    Widget line(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: Nuit.aqua),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 12.5, color: Nuit.soft),
                ),
                Text(text, style: const TextStyle(fontSize: 16, height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  GlowIcon(look.icon, color: look.color, size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          look.name,
                          style: const TextStyle(
                            color: Nuit.soft,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text.user(
                          entry.title,
                          style: const TextStyle(
                            fontSize: 21,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (state != null) _Tag(state.text, state.color),
                ],
              ),
              const SizedBox(height: 20),
              line(
                Icons.schedule_rounded,
                words.formatFullDate(entry.start),
                when,
              ),
              if (entry.subject.isNotEmpty || entry.group.isNotEmpty)
                line(
                  task == null ? Icons.menu_book_rounded : Icons.label_rounded,
                  task != null
                      ? 'Catégorie'
                      : entry.kind == CalendarKind.event
                      ? 'Visible'
                      : 'Matière et classe',
                  [
                    entry.subject,
                    entry.group,
                  ].where((t) => t.isNotEmpty).join(' · '),
                ),
              if (entry.points != null)
                line(Icons.grade_rounded, 'Noté sur', '${entry.points}'),
              if (task != null && task.repeat != 'none')
                line(
                  Icons.repeat_rounded,
                  'Revient',
                  MyTask.repeats[task.repeat] ?? '',
                ),
              if (task != null && task.remind != null)
                line(
                  Icons.notifications_active_rounded,
                  'Rappel',
                  task.allDay
                      ? (task.remind == 1440
                            ? 'La veille à 8 h'
                            : 'Le jour même à 8 h')
                      : MyTask.reminders[task.remind] ?? '',
                ),
              if (entry.details.trim().isNotEmpty)
                line(Icons.notes_rounded, 'Détails', entry.details.trim()),
              const SizedBox(height: 4),
              if (task != null)
                EnvolButton(
                  label: entry.done ? 'Remettre à faire' : 'C’est fait',
                  onPressed: () => Navigator.pop(context, 'check'),
                ),
              if (entry.school != null)
                EnvolButton(
                  label: 'Ouvrir dans l’école',
                  onPressed: () => Navigator.pop(context, 'school'),
                ),
              if (link != null && link.scheme == 'https') ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context, 'link'),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: const Text('Ouvrir le lien'),
                ),
              ],
              if (entry.mine) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (task != null) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.pop(context, 'edit'),
                          icon: const Icon(Icons.edit_rounded),
                          label: const Text('Modifier'),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, 'remove'),
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: const Text('Supprimer'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
