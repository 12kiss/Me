import '../services/campus.dart';
import '../services/school_hours.dart';
import '../services/school_plan.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_choice.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import 'school_wizard_page.dart' show newSchoolId;

String _t(Object? value) => value?.toString() ?? '';

/// La semaine de cours : la mienne, celle d'une classe, ou celle d'un enfant.
class TimetablePage extends StatefulWidget {
  const TimetablePage({super.key, required this.plan});
  final SchoolPlan plan;

  @override
  State<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends State<TimetablePage> with SchoolReads {
  static const _mine = 'moi';
  Line _data = {};
  String _who = _mine;
  int? _day;
  bool _first = true;

  List<Line> _rows(String key) =>
      List<Line>.from((_data[key] as List?) ?? const []);
  bool get _manage => _data['manage'] == true && _who != _mine;
  int get _today => (_data['today'] as num?)?.toInt() ?? 1;

  @override
  Future<void> read() async {
    _data = await widget.plan.timetable(_who == _mine ? null : _who);
    // La direction n'a pas de cours à elle : sa première classe s'ouvre.
    if (_first && _data['manage'] == true && _rows('slots').isEmpty) {
      final klass = _rows('classes').firstOrNull;
      if (klass != null) {
        _who = _t(klass['id']);
        _data = await widget.plan.timetable(_who);
      }
    }
    _first = false;
    _day ??= _today;
  }

  List<Line> _on(int day) => [
    for (final s in _rows('slots'))
      if ((s['weekday'] as num).toInt() == day) s,
  ];

  /// Du lundi au samedi, et le dimanche seulement s'il sert.
  List<int> get _days => [
    for (var d = 1; d <= 7; d++)
      if (d < 7 || _on(7).isNotEmpty || _today == 7) d,
  ];

  Future<void> _edit(int day, [Line? slot]) async {
    final choices = {
      for (final c in _rows('choices'))
        '${c['subject_id']}|${_t(c['teacher_id'])}': c['teacher'] == null
            ? _t(c['subject'])
            : '${c['subject']} · ${c['teacher']}',
    };
    if (choices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ajoutez d’abord les matières de cette classe.'),
        ),
      );
      return;
    }
    // Le cours suivant commence quand le précédent finit, et dure autant.
    final last = _on(day).lastOrNull;
    final start = SchoolHours.minutesOf(last?['ends']) ?? 450;
    final length = last == null
        ? 50
        : start - SchoolHours.minutesOf(last['starts'])!;
    final end = start + length;
    final data = await schoolForm(
      context,
      slot == null ? 'Ajouter un cours' : 'Modifier ce cours',
      [
        SchoolField(
          'what',
          'Matière et professeur',
          options: choices,
          initial: slot == null
              ? ''
              : '${slot['subject_id']}|${_t(slot['teacher_id'])}',
        ),
        SchoolField(
          'day',
          'Jour',
          options: {for (var d = 1; d <= 7; d++) '$d': dayNames[d - 1]},
          initial: '$day',
        ),
        SchoolField(
          'starts',
          'Début',
          kind: FieldKind.time,
          initial: slot == null ? SchoolHours.text(start) : _t(slot['starts']),
        ),
        SchoolField(
          'ends',
          'Fin',
          kind: FieldKind.time,
          initial: slot == null
              ? SchoolHours.text(end < 1440 ? end : 1439)
              : _t(slot['ends']),
        ),
        SchoolField(
          'room',
          'Salle',
          optional: true,
          initial: _t(slot?['room']),
        ),
      ],
    );
    if (data == null) return;
    final what = data['what']!.split('|');
    await _try(
      () => widget.plan.saveSlot({
        'p_id': slot == null ? newSchoolId() : slot['id'],
        'p_class': _who,
        'p_subject': what[0],
        'p_teacher': what[1].isEmpty ? null : what[1],
        'p_day': int.parse(data['day']!),
        'p_starts': data['starts'],
        'p_ends': data['ends'],
        'p_room': data['room'],
      }),
    );
  }

  Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
      await load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(planError(error))));
      }
    }
  }

  Future<void> _remove(Line slot) async {
    if (await sure(
      'Retirer ce cours ?',
      'Il disparaît de l’emploi du temps de la classe et du professeur.',
      'Retirer',
    )) {
      await _try(() => widget.plan.deleteSlot(_t(slot['id'])));
    }
  }

  Widget _slot(Line slot) => GlowCard(
    onTap: _manage ? () => _edit((slot['weekday'] as num).toInt(), slot) : null,
    padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
    child: Row(
      children: [
        Container(
          width: 5,
          height: 46,
          decoration: BoxDecoration(
            color: Nuit.of(_t(slot['subject'])),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 48,
          child: Text.user(
            '${slot['starts']}\n${slot['ends']}',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.user(
                _t(slot['subject']),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text.user(
                [
                  if (_who == _mine && _rows('classes').length > 1)
                    _t(slot['class']),
                  _t(slot['teacher']).isEmpty
                      ? tr('Sans professeur')
                      : _t(slot['teacher']),
                  if (_t(slot['room']).isNotEmpty) _t(slot['room']),
                ].join(' · '),
                style: const TextStyle(color: Nuit.soft),
              ),
            ],
          ),
        ),
        if (_manage)
          IconButton(
            tooltip: tr('Retirer'),
            onPressed: () => _remove(slot),
            icon: const Icon(Icons.close_rounded, color: Nuit.soft),
          ),
      ],
    ),
  );

  Widget _add(int day) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: OutlinedButton.icon(
      onPressed: () => _edit(day),
      icon: const Icon(Icons.add_rounded),
      label: const Text('Ajouter un cours'),
    ),
  );

  /// Un téléphone montre un jour ; un ordinateur, toute la semaine.
  Widget _phone() {
    final day = _day!, slots = _on(day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final d in _days)
              ChoiceChip(
                label: Text(SchoolHours.days[d - 1]),
                selected: d == day,
                showCheckmark: false,
                onSelected: (_) => setState(() => _day = d),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          day == _today
              ? '${tr('Aujourd’hui')} · ${tr(dayNames[day - 1])}'
              : dayNames[day - 1],
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        if (slots.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Text(
              'Pas de cours ce jour-là.',
              style: TextStyle(color: Nuit.soft),
            ),
          ),
        for (final s in slots) _slot(s),
        if (_manage) _add(day),
      ],
    );
  }

  Widget _wide() => LayoutBuilder(
    builder: (context, box) {
      final days = _days;
      final per = box.maxWidth >= 1350 ? days.length : 3;
      final width = (box.maxWidth - 14 * (per - 1)) / per;
      return Wrap(
        spacing: 14,
        runSpacing: 22,
        children: [
          for (final d in days)
            SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    dayNames[d - 1],
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: d == _today ? Nuit.aqua : Nuit.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (_on(d).isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'Pas de cours ce jour-là.',
                        style: TextStyle(color: Nuit.soft),
                      ),
                    ),
                  for (final s in _on(d)) _slot(s),
                  if (_manage) _add(d),
                ],
              ),
            ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final classes = _rows('classes');
    return Scaffold(
      appBar: AppBar(title: const GlowTitle('Emploi du temps')),
      body: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          child: state(
            () => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (classes.length > 1 || _data['manage'] == true)
                  SchoolChoice(
                    label: 'Voir',
                    rows: [
                      {'id': _mine, 'name': tr('Mes cours')},
                      ...classes,
                    ],
                    value: _who,
                    onChanged: (v) {
                      setState(() {
                        _who = v;
                        loading = true;
                      });
                      load();
                    },
                  ),
                if (_rows('slots').isEmpty && !_manage)
                  const SchoolEmpty(
                    Icons.calendar_view_week_rounded,
                    'Pas encore d’emploi du temps',
                    'La direction ou le préfet le prépare, classe par classe.',
                  )
                else
                  wide ? _wide() : _phone(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const dayNames = [
  'Lundi',
  'Mardi',
  'Mercredi',
  'Jeudi',
  'Vendredi',
  'Samedi',
  'Dimanche',
];
