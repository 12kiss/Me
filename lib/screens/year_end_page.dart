import '../services/campus.dart';
import '../services/grades.dart' show points;
import '../services/school_plan.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_choice.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show isoDay;

String _t(Object? value) => value?.toString() ?? '';

Color decisionColor(Object? decision) => switch (decision) {
  'passed' || 'deliberated' => Nuit.vert,
  'second_session' => Nuit.orange,
  'repeat' => Nuit.rose,
  'leaves' => Nuit.bleu,
  _ => Nuit.violet,
};

/// La décision de l'année, telle que l'élève et ses parents la lisent.
class DecisionRow extends StatelessWidget {
  const DecisionRow(this.row, {super.key, this.name = ''});
  final Line row;
  final String name;

  @override
  Widget build(BuildContext context) => GlowCard(
    padding: const EdgeInsets.all(14),
    child: Row(
      children: [
        GlowIcon(
          Icons.school_rounded,
          color: decisionColor(row['decision']),
          size: 42,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Décision de fin d’année',
                style: TextStyle(color: Nuit.soft),
              ),
              Text(
                decisions[row['decision']] ?? '',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text.user(
                [
                  if (name.isNotEmpty) name,
                  if (row['percent'] != null) '${points(row['percent'])} %',
                  if (row['rank'] != null)
                    '${tr('Place')} ${row['rank']} / ${row['class_size']}',
                ].join(' · '),
              ),
              if (_t(row['note']).isNotEmpty) Text.user(_t(row['note'])),
            ],
          ),
        ),
      ],
    ),
  );
}

/// La délibération : décider pour chacun, publier, puis faire passer la classe.
class YearEndPage extends StatefulWidget {
  const YearEndPage({
    super.key,
    required this.plan,
    required this.classes,
    this.years = const [],
  });
  final SchoolPlan plan;
  final List<Line> classes, years;

  @override
  State<YearEndPage> createState() => _YearEndPageState();
}

class _YearEndPageState extends State<YearEndPage> with SchoolReads {
  late String? _class = widget.classes.firstOrNull?['id']?.toString();
  Line _data = {};

  /// Ce que je viens de choisir, avant de l'enregistrer.
  final _draft = <String, Line>{};
  bool _busy = false;

  List<Line> _rows(String key) =>
      List<Line>.from((_data[key] as List?) ?? const []);
  bool get _published => _data['published'] == true;
  bool get _decides => _data['decide'] == true && !_published;
  bool get _admin => _data['admin'] == true;

  @override
  Future<void> read() async {
    if (_class != null) _data = await widget.plan.yearEnd(_class!);
  }

  Line _of(Line pupil) =>
      _draft[_t(pupil['id'])] ??
      {'decision': pupil['decision'], 'note': pupil['note']};

  Future<bool> _run(Future<dynamic> Function() action, [String? said]) async {
    setState(() => _busy = true);
    var ok = true;
    try {
      await action();
      await load();
      if (said != null) _say(said);
    } catch (error) {
      ok = false;
      _say(planError(error));
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _choose(Line pupil) async {
    final now = _of(pupil);
    final data = await schoolForm(context, _t(pupil['name']), [
      SchoolField(
        'decision',
        'Décision',
        options: decisions,
        initial: _t(now['decision'] ?? proposed(pupil['percent'])),
      ),
      SchoolField(
        'note',
        'Remarque (l’élève et ses parents la lisent)',
        optional: true,
        lines: 3,
        initial: _t(now['note']),
      ),
    ]);
    if (data == null) return;
    setState(() => _draft[_t(pupil['id'])] = data);
  }

  void _propose() => setState(() {
    for (final p in _rows('pupils')) {
      final idea = proposed(p['percent']);
      if (idea != null && _of(p)['decision'] == null) {
        _draft[_t(p['id'])] = {'decision': idea, 'note': ''};
      }
    }
  });

  Future<void> _save() async {
    final rows = [
      for (final e in _draft.entries) {'student': e.key, ...e.value},
    ];
    if (await _run(
      () => widget.plan.decide(_class!, rows),
      'Décisions enregistrées.',
    )) {
      setState(_draft.clear);
    }
  }

  Future<void> _publish() async {
    if (!await sure(
      'Publier les décisions de cette classe ?',
      'Chaque élève et ses parents reçoivent la décision.',
      'Publier',
    )) {
      return;
    }
    await _run(() => widget.plan.publish(_class!), 'Décisions publiées.');
  }

  Future<void> _reopen() async {
    if (!await sure(
      'Rouvrir ces décisions ?',
      'Les élèves et les parents ne les voient plus jusqu’à la prochaine publication.',
      'Rouvrir',
    )) {
      return;
    }
    await _run(() => widget.plan.publish(_class!, reopen: true));
  }

  Future<void> _promote() async {
    final next = {for (final c in _rows('next')) _t(c['id']): _t(c['name'])};
    if (next.isEmpty) {
      return _say('Préparez d’abord la nouvelle année.');
    }
    final same = _rows('next')
        .where((c) => _t(c['name']).startsWith('${_data['class']} · '))
        .firstOrNull;
    final data = await schoolForm(context, 'Faire passer la classe', [
      SchoolField('next', 'Les admis vont en', options: next, optional: true),
      SchoolField(
        'again',
        'Ceux qui reprennent l’année vont en',
        options: next,
        optional: true,
        initial: _t(same?['id']),
      ),
    ]);
    if (data == null) return;
    String? id(String key) => data[key]!.isEmpty ? null : data[key];
    if (id('next') == null && id('again') == null) return;
    await _run(() async {
      final done = await widget.plan.promote(_class!, id('next'), id('again'));
      _say(
        '${done['passed']} élève(s) dans la classe suivante, ${done['repeat']} qui reprennent l’année.',
      );
    });
  }

  Future<void> _newYear() async {
    final years = [...widget.years]
      ..sort((a, b) => _t(a['starts_on']).compareTo(_t(b['starts_on'])));
    final from = years.lastOrNull;
    if (from == null) return;
    DateTime plus(Object? day) {
      final d = DateTime.parse(_t(day));
      return DateTime(d.year + 1, d.month, d.day);
    }

    final starts = plus(from['starts_on']), ends = plus(from['ends_on']);
    final data = await schoolForm(context, 'Préparer la nouvelle année', [
      SchoolField(
        'name',
        'Nom de l’année',
        initial: '${starts.year}-${ends.year}',
      ),
      SchoolField(
        'starts',
        'Début',
        kind: FieldKind.day,
        initial: isoDay(starts),
      ),
      SchoolField('ends', 'Fin', kind: FieldKind.day, initial: isoDay(ends)),
      const SchoolField(
        'lessons',
        'Leçons des cours',
        options: {
          'true': 'Copier aussi les leçons',
          'false': 'Sans les leçons',
        },
        initial: 'true',
      ),
    ]);
    if (data == null) return;
    await _run(() async {
      final done = await widget.plan.newYear({
        'p_from': from['id'],
        'p_name': data['name'],
        'p_starts': data['starts'],
        'p_ends': data['ends'],
        'p_lessons': data['lessons'] == 'true',
      });
      _say('Nouvelle année prête : ${done['classes']} classe(s) copiée(s).');
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Fin d’année')),
    body: SpaceBody(
      child: state(() {
        if (_class == null) {
          return const SchoolEmpty(
            Icons.school_rounded,
            'Aucune classe',
            'Créez d’abord les classes de cette année.',
          );
        }
        final pupils = _rows('pupils'), terms = _rows('terms');
        final ready =
            pupils.isNotEmpty &&
            _draft.isEmpty &&
            pupils.every((p) => p['decision'] != null);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SchoolChoice(
              label: 'Classe',
              rows: widget.classes,
              value: _class,
              onChanged: (v) {
                setState(() {
                  _class = v;
                  _draft.clear();
                  loading = true;
                });
                load();
              },
            ),
            Text(
              _published
                  ? 'Décisions publiées : les élèves et les parents les voient.'
                  : 'Le pourcentage additionne les bulletins publiés de l’année.',
              style: TextStyle(color: _published ? Nuit.bon : Nuit.soft),
            ),
            const SizedBox(height: 8),
            if (pupils.isEmpty)
              const SchoolEmpty(
                Icons.groups_rounded,
                'Aucun élève dans cette classe',
                'Inscrivez les élèves dans « Élèves et personnel ».',
              ),
            for (final p in pupils)
              GlowCard(
                onTap: _decides ? () => _choose(p) : null,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text.user(
                            _t(p['name']),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text.user(
                          p['percent'] == null
                              ? '—'
                              : '${points(p['percent'])} %',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    Text.user(
                      [
                        if (p['rank'] != null)
                          '${tr('Place')} ${p['rank']} / ${p['class_size']}',
                        for (final t in terms)
                          '${t['name']} : ${points((p['terms'] as Map)[t['id']])}',
                      ].join(' · '),
                      style: const TextStyle(color: Nuit.soft),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          _of(p)['decision'] == null
                              ? Icons.radio_button_unchecked_rounded
                              : Icons.check_circle_rounded,
                          size: 20,
                          color: Nuit.tint(
                            decisionColor(_of(p)['decision']),
                            .35,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            decisions[_of(p)['decision']] ??
                                'Pas encore de décision',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (p['moved'] != null)
                          Flexible(child: Text.user('→ ${p['moved']}')),
                      ],
                    ),
                    if (_t(_of(p)['note']).isNotEmpty)
                      Text.user(_t(_of(p)['note'])),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            if (_busy)
              const Center(child: CircularProgressIndicator())
            else ...[
              if (_decides && _draft.isNotEmpty) ...[
                EnvolButton(
                  label: 'Enregistrer les décisions',
                  onPressed: _save,
                ),
                const SizedBox(height: 10),
              ],
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (_decides &&
                      pupils.any(
                        (p) =>
                            _of(p)['decision'] == null && p['percent'] != null,
                      ))
                    OutlinedButton.icon(
                      onPressed: _propose,
                      icon: const Icon(Icons.auto_awesome_rounded),
                      label: const Text('Proposer selon les points'),
                    ),
                  if (_admin && !_published && ready)
                    FilledButton.icon(
                      onPressed: _publish,
                      icon: const Icon(Icons.send_rounded),
                      label: const Text('Publier les décisions'),
                    ),
                  if (_admin && _published) ...[
                    FilledButton.icon(
                      onPressed: _promote,
                      icon: const Icon(Icons.moving_rounded),
                      label: const Text('Faire passer la classe'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _reopen,
                      icon: const Icon(Icons.lock_open_rounded),
                      label: const Text('Rouvrir'),
                    ),
                  ],
                ],
              ),
              if (_admin && widget.years.isNotEmpty) ...[
                const SizedBox(height: 14),
                GlowRow(
                  icon: Icons.event_repeat_rounded,
                  color: Nuit.violet,
                  title: 'Préparer la nouvelle année',
                  subtitle: 'Copie les classes, les périodes, les professeurs, les cours et l’emploi du temps',
                  onTap: _newYear,
                ),
              ],
            ],
          ],
        );
      }),
    ),
  );
}
