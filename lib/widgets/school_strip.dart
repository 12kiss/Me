import 'dart:async';

import '../ui.dart';

import '../config/supabase_config.dart';
import '../services/calendar.dart';
import '../services/school_day.dart';
import 'nuit.dart';

Color bellColor(BellKind kind) => switch (kind) {
  BellKind.start => Nuit.vert,
  BellKind.pause => Nuit.orange,
  BellKind.back => Nuit.bleu,
  BellKind.end => Nuit.rouge,
};

/// La journée d'école sur une ligne : cours, récréation, et où l'on en est.
class SchoolStrip extends StatelessWidget {
  const SchoolStrip(this.day, {super.key, required this.now});
  final SchoolDay day;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final moment = day.moment(now);
    final today =
        now.year == day.day.year &&
        now.month == day.day.month &&
        now.day == day.day.day;
    final bells = day.off == null ? day.bells : const <Bell>[];
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Nuit.raised,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Nuit.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            day.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Nuit.soft),
          ),
          const SizedBox(height: 2),
          if (day.off != null)
            Text(
              'Pas de cours · ${day.off}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            )
          else if (today)
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  moment.now,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(moment.next, style: const TextStyle(fontSize: 14.5)),
              ],
            ),
          if (bells.length > 1) ...[
            const SizedBox(height: 10),
            _Bar(bells, progress: today ? moment.progress : 0),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                for (final bell in bells)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: bellColor(bell.kind),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: clockOf(bell.at),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              TextSpan(
                                text: ' ${bell.kind.label}',
                                style: const TextStyle(color: Nuit.soft),
                              ),
                            ],
                          ),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          if (day.lessons.isNotEmpty) const SizedBox(height: 10),
          for (final lesson in day.lessons)
            _Lesson(
              lesson,
              now:
                  today && !now.isBefore(lesson.at) && now.isBefore(lesson.end),
              past: today && !now.isBefore(lesson.end),
            ),
        ],
      ),
    );
  }
}

/// Un cours du jour : l'heure, la matière, avec qui et dans quelle salle.
class _Lesson extends StatelessWidget {
  const _Lesson(this.lesson, {required this.now, required this.past});
  final DayLesson lesson;
  final bool now, past;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 50,
          child: Text.user(
            clockOf(lesson.at),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: now
                  ? Nuit.bon
                  : past
                  ? Nuit.soft
                  : Nuit.text,
            ),
          ),
        ),
        Expanded(
          child: Text.user(
            [
              lesson.title,
              if (lesson.people.isNotEmpty) lesson.people,
              if (lesson.room.isNotEmpty) lesson.room,
              if (now) tr('maintenant'),
            ].join(' · '),
            style: TextStyle(
              fontWeight: now ? FontWeight.w800 : FontWeight.w500,
              color: past ? Nuit.soft : Nuit.text,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar(this.bells, {required this.progress});
  final List<Bell> bells;
  final double progress;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) => SizedBox(
        height: 14,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            Row(
              children: [
                for (var i = 0; i + 1 < bells.length; i++)
                  Expanded(
                    flex: bells[i + 1].at
                        .difference(bells[i].at)
                        .inMinutes
                        .clamp(1, 1440),
                    child: Container(
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(
                        color: bells[i].kind == BellKind.pause
                            ? Nuit.orange
                            : Nuit.bleu,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
              ],
            ),
            if (progress > 0 && progress < 1)
              Positioned(
                left: (box.maxWidth - 14) * progress,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Nuit.fort,
                    border: Border.all(color: Nuit.card, width: 3),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// La journée d'aujourd'hui dans une école, relue quand les heures changent.
class SchoolToday extends StatefulWidget {
  const SchoolToday(this.school, {super.key});
  final String school;

  @override
  State<SchoolToday> createState() => _SchoolTodayState();
}

class _SchoolTodayState extends State<SchoolToday> {
  List<SchoolDay> _days = const [];
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    CalendarService.changes.addListener(_load);
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    CalendarService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    try {
      final rows = await supabase.rpc(
        'colombe_school_days',
        params: {'p_from': dateKey(now), 'p_days': 1},
      ) as List;
      final found = [
        for (final row in rows)
          if ((row as Map)['school_id'].toString() == widget.school)
            SchoolDay.fromMap(row),
      ];
      if (mounted) setState(() => _days = found);
    } catch (_) {
      // Sans réseau, l'espace s'ouvre quand même.
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final day in _days) SchoolStrip(day, now: DateTime.now()),
      if (_days.isNotEmpty) const SizedBox(height: 12),
    ],
  );
}
