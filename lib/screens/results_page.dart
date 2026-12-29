import '../ui.dart';

import '../services/campus.dart';
import '../services/grades.dart';
import '../widgets/nuit.dart';
import '../widgets/report_table.dart';
import '../widgets/school_choice.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';

String _t(Object? value) => value?.toString() ?? '';

/// Les résultats d'une classe avant et après publication : la délibération.
class ResultsPage extends StatefulWidget {
  const ResultsPage({super.key, required this.grades, this.onPrint});
  final Grades grades;

  /// Un seul PDF avec les bulletins publiés de la classe.
  final Future<void> Function(String klass, String term)? onPrint;

  @override
  State<ResultsPage> createState() => _ResultsPageState();
}

class _ResultsPageState extends State<ResultsPage> with SchoolReads {
  Line _desk = {}, _data = {};
  String? _class, _term;
  bool _busy = false;

  List<Line> _rows(Line from, String key) =>
      List<Line>.from((from[key] as List?) ?? const []);
  List<Line> get _classes => namedClasses([
    for (final c in _rows(_desk, 'classes'))
      if (c['results'] == true) c,
  ]);
  Line? get _k => _classes.where((c) => c['id'] == _class).firstOrNull;
  List<Line> get _terms => [
    for (final t in _rows(_desk, 'terms'))
      if (t['year_id'] == _k?['year_id']) t,
  ];
  List<Line> get _pupils => _rows(_data, 'pupils')
    ..sort((a, b) {
      final x = (a['rank'] as num?) ?? 1e9, y = (b['rank'] as num?) ?? 1e9;
      return x == y
          ? _t(a['name']).toLowerCase().compareTo(_t(b['name']).toLowerCase())
          : x.compareTo(y);
    });
  bool get _admin => _desk['admin'] == true;
  bool get _closed => _data['closed'] == true;

  @override
  Future<void> read() async {
    _desk = await widget.grades.desk();
    if (_k == null) _class = _classes.firstOrNull?['id'] as String?;
    if (!_terms.any((t) => t['id'] == _term)) {
      _term = currentTerm(
        _rows(_desk, 'terms'),
        _k?['year_id'],
        _t(_desk['today']),
      );
    }
    _data = _class == null || _term == null
        ? {}
        : await widget.grades.results(_class!, _term!);
  }

  void _pick(VoidCallback change) {
    setState(() {
      change();
      loading = true;
    });
    load();
  }

  Future<void> _publish() async {
    final holes = _pupils.where((p) => (p['missing'] as num) > 0).length;
    final ok = await sure(
      'Publier les bulletins de cette classe ?',
      holes == 0
          ? 'Les élèves et leurs parents reçoivent le bulletin.'
          : 'Attention : il manque des notes à $holes élève(s). Une note absente ne compte pas dans la moyenne.',
      'Publier',
    );
    if (!ok) return;
    setState(() => _busy = true);
    final done = await act(() => widget.grades.publish(_class!, _term!));
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Bulletins publiés.')));
    }
  }

  Future<void> _close() async {
    final ok = await sure(
      _closed ? 'Rouvrir cette période ?' : 'Clôturer cette période ?',
      _closed ? 'Les professeurs pourront de nouveau changer les notes.' : 'Dans toute l’école, les notes et les appréciations de cette période ne changent plus.',
      _closed ? 'Rouvrir' : 'Clôturer',
    );
    if (ok) await act(() => widget.grades.close(_term!, !_closed));
  }

  Future<void> _head() async {
    final data = await schoolForm(context, 'Titulaire de la classe', [
      SchoolField(
        'who',
        'Professeur',
        options: {
          for (final t in _rows(_desk, 'teachers')) _t(t['id']): _t(t['name']),
        },
        initial: _t(_k?['head_id']),
        optional: true,
      ),
    ]);
    if (data == null) return;
    await act(
      () => widget.grades.setHead(
        _class!,
        data['who']!.isEmpty ? null : data['who'],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Bulletins de la classe')),
    body: SpaceBody(
      child: state(() {
        if (_classes.isEmpty) {
          return const SchoolEmpty(
            Icons.description_rounded,
            'Aucune classe à diriger',
            'Cette page sert à la direction et au titulaire de la classe.',
          );
        }
        final pupils = _pupils;
        final holes = pupils.where((p) => (p['missing'] as num) > 0).length;
        final published = pupils.where((p) => p['report'] != null).length;
        final changed = pupils.where((p) => p['changed'] == true).length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SchoolChoice(
              label: 'Classe',
              rows: _classes,
              value: _class,
              onChanged: (v) => _pick(() => _class = v),
            ),
            SchoolChoice(
              label: 'Période',
              rows: _terms,
              value: _term,
              onChanged: (v) => _pick(() => _term = v),
            ),
            if (_admin && _term != null) ...[
              GlowGrid(
                height: 160,
                children: [
                  GlowTile(
                    icon: Icons.tune_rounded,
                    color: Nuit.bleu,
                    title: 'Matières et maxima',
                    subtitle: 'Points au bulletin',
                    onTap: () => go(
                      ProgramPage(
                        grades: widget.grades,
                        klass: _k!,
                        classes: [
                          for (final c in _classes)
                            if (c['year_id'] == _k!['year_id']) c,
                        ],
                      ),
                    ),
                  ),
                  GlowTile(
                    icon: Icons.co_present_rounded,
                    color: Nuit.violet,
                    title: 'Titulaire',
                    subtitle: _k?['head'] == null
                        ? 'À choisir'
                        : _t(_k!['head']),
                    onTap: _head,
                  ),
                  GlowTile(
                    icon: _closed
                        ? Icons.lock_rounded
                        : Icons.lock_open_rounded,
                    color: Nuit.orange,
                    title: _closed ? 'Période clôturée' : 'Clôturer',
                    subtitle: _closed
                        ? 'Toucher pour rouvrir'
                        : 'Toute l’école',
                    onTap: _close,
                  ),
                  GlowTile(
                    icon: Icons.print_rounded,
                    color: Nuit.vert,
                    title: 'PDF de la classe',
                    subtitle: '$published publié(s)',
                    onTap: published == 0 || widget.onPrint == null
                        ? null
                        : () => widget.onPrint!(_class!, _term!),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (pupils.isNotEmpty)
                EnvolButton(
                  label: published == 0
                      ? 'Publier les bulletins'
                      : 'Publier de nouveau',
                  busy: _busy,
                  onPressed: _publish,
                ),
              const SizedBox(height: 10),
            ],
            if (holes > 0)
              GlowRow(
                icon: Icons.report_problem_rounded,
                color: Nuit.orange,
                title: 'Notes manquantes : $holes élève(s)',
                subtitle:
                    'Demandez aux professeurs de compléter avant de publier.',
              ),
            if (changed > 0)
              GlowRow(
                icon: Icons.sync_problem_rounded,
                color: Nuit.rouge,
                title: 'Changé depuis la publication : $changed',
                subtitle:
                    'Publiez de nouveau pour mettre à jour ces bulletins.',
              ),
            if (pupils.isEmpty)
              const SchoolEmpty(
                Icons.groups_rounded,
                'Aucun élève dans cette classe',
                'La direction inscrit d’abord les élèves.',
              ),
            for (final p in pupils) _pupil(p),
          ],
        );
      }),
    ),
  );

  Widget _pupil(Line p) {
    final percent = p['percent'] as num?;
    return GlowCard(
      onTap: () => go(
        ResultPage(
          grades: widget.grades,
          klass: _class!,
          term: _term!,
          pupil: p,
          open: !_closed,
        ),
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: Nuit.plein(
                percent == null
                    ? Nuit.violet
                    : percent < 50
                    ? Nuit.rouge
                    : Nuit.vert,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text.user(
              '${p['rank'] ?? '—'}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.user(
                  _t(p['name']),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  [
                    if (percent == null)
                      tr('Aucune note')
                    else
                      tr(_t(p['mention'])),
                    if ((p['missing'] as num) > 0)
                      '${p['missing']} ${tr('notes manquantes')}',
                    if (p['changed'] == true)
                      tr('à publier de nouveau')
                    else if (p['signed_at'] != null)
                      tr('signé')
                    else if (p['report'] != null)
                      tr('publié'),
                  ].join(' · '),
                  style: const TextStyle(color: Nuit.soft, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text.user(
            percent == null ? '—' : '${points(percent)} %',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Le détail d'un élève : ses matières, ses présences et l'avis du titulaire.
class ResultPage extends StatefulWidget {
  const ResultPage({
    super.key,
    required this.grades,
    required this.klass,
    required this.term,
    required this.pupil,
    required this.open,
  });
  final Grades grades;
  final String klass, term;
  final Line pupil;
  final bool open;

  @override
  State<ResultPage> createState() => _ResultPageState();
}

class _ResultPageState extends State<ResultPage> {
  late final _p = Line.from(widget.pupil);

  Future<void> _remark() async {
    final data = await schoolForm(context, 'Conduite et avis', [
      SchoolField(
        'conduct',
        'Conduite',
        options: conducts,
        initial: _t(_p['conduct']),
        optional: true,
      ),
      SchoolField(
        'text',
        'Avis général',
        initial: _t(_p['remark']),
        optional: true,
        lines: 4,
      ),
    ]);
    if (data == null) return;
    try {
      await widget.grades.saveRemark(
        widget.klass,
        widget.term,
        _t(_p['id']),
        null,
        data['text']!,
        data['conduct'],
      );
      if (mounted) {
        setState(() {
          _p['remark'] = data['text'];
          _p['conduct'] = data['conduct']!.isEmpty ? null : data['conduct'];
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(campusError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final percent = _p['percent'];
    return SpacePage(
      title: _t(_p['name']),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlowGrid(
            height: 96,
            children: [
              SpaceFigure(
                percent == null ? '—' : '${points(percent)} %',
                'Moyenne',
                figureColors[0],
              ),
              SpaceFigure(
                _p['rank'] == null
                    ? '—'
                    : '${_p['rank']} / ${_p['class_size']}',
                'Place',
                figureColors[1],
              ),
              SpaceFigure(
                '${points(_p['total'])} / ${points(_p['total_max'])}',
                'Points',
                figureColors[2],
              ),
              SpaceFigure('${_p['absent']}', 'Absences', figureColors[3]),
            ],
          ),
          const SizedBox(height: 14),
          SpacePanel(child: ReportTable(List<Line>.from(_p['lines'] as List))),
          Text(
            '${_p['present']} présences, dont ${_p['late']} retards · ${_p['absent']} absences, dont ${_p['justified']} justifiées',
            style: const TextStyle(color: Nuit.soft),
          ),
          const SizedBox(height: 8),
          GlowRow(
            icon: Icons.rate_review_rounded,
            color: Nuit.violet,
            title: _p['conduct'] == null
                ? 'Conduite et avis'
                : 'Conduite : ${conducts[_p['conduct']]}',
            subtitle: _t(_p['remark']).isEmpty
                ? 'Écrit par la direction ou le titulaire'
                : _t(_p['remark']),
            onTap: widget.open ? _remark : null,
          ),
        ],
      ),
    );
  }
}

/// Les matières d'une classe et ce qu'elles valent au bulletin.
class ProgramPage extends StatefulWidget {
  const ProgramPage({
    super.key,
    required this.grades,
    required this.klass,
    required this.classes,
  });
  final Grades grades;
  final Line klass;
  final List<Line> classes;

  @override
  State<ProgramPage> createState() => _ProgramPageState();
}

class _ProgramPageState extends State<ProgramPage> with SchoolReads {
  List<Line> _rows = [];
  bool _touched = false, _busy = false;

  @override
  Future<void> read() async {
    if (_touched) return;
    final rows = await widget.grades.program(_t(widget.klass['id']));
    // Rien de choisi encore : toutes les matières de l'école sont proposées.
    final fresh = rows.every((r) => r['on'] != true);
    _rows = [
      for (final r in rows)
        {
          'id': r['id'],
          'name': r['name'],
          'on': fresh || r['on'] == true,
          'work': points(r['work_max']),
          'exam': points(r['exam_max']),
        },
    ];
  }

  void _set(Line row, String key, Object value) => setState(() {
    row[key] = value;
    _touched = true;
  });

  Future<void> _save({required bool all}) async {
    final kept = [
      for (final r in _rows)
        if (r['on'] == true) r,
    ];
    final good = kept.every(
      (r) =>
          (readMark(_t(r['work']), 1000) ?? 0) > 0 &&
          readMark(_t(r['exam']), 1000) != null,
    );
    if (kept.isEmpty || !good) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gardez une matière au moins, avec des points justes.'),
        ),
      );
      return;
    }
    if (all &&
        !await sure(
          'Copier vers toutes les classes ?',
          'Les maxima des autres classes de cette année seront remplacés.',
          'Copier',
        )) {
      return;
    }
    setState(() => _busy = true);
    _touched = false;
    final done = await act(
      () => widget.grades.saveProgram(
        all
            ? [for (final c in widget.classes) _t(c['id'])]
            : [_t(widget.klass['id'])],
        [
          for (final r in kept)
            {
              'id': r['id'],
              'work_max': readMark(_t(r['work']), 1000),
              'exam_max': readMark(_t(r['exam']), 1000),
            },
        ],
      ),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _touched = !done;
    });
    if (done) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Maxima enregistrés.')));
    }
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Matières et maxima',
    child: state(
      () => _rows.isEmpty
          ? const SchoolEmpty(
              Icons.menu_book_rounded,
              'Aucune matière',
              'Ajoutez d’abord les matières de l’école.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text.user(
                  _t(widget.klass['name']),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Une matière importante a un maximum plus grand : c’est son coefficient. Mettez 0 à l’examen s’il n’y en a pas.',
                  style: TextStyle(color: Nuit.soft),
                ),
                const SizedBox(height: 10),
                for (final r in _rows) _line(r),
                const SizedBox(height: 12),
                EnvolButton(
                  label: 'Enregistrer',
                  busy: _busy,
                  onPressed: () => _save(all: false),
                ),
                if (widget.classes.length > 1) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _save(all: true),
                    icon: const Icon(Icons.copy_all_rounded),
                    label: const Text('Enregistrer pour toutes les classes'),
                  ),
                ],
              ],
            ),
    ),
  );

  Widget _line(Line r) {
    Widget field(String key, String label) => SizedBox(
      width: 92,
      child: TextFormField(
        key: ValueKey('$key ${r['id']}'),
        initialValue: _t(r[key]),
        enabled: r['on'] == true,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: tr(label), isDense: true),
        onChanged: (v) => _set(r, key, v),
      ),
    );
    return GlowCard(
      padding: const EdgeInsets.fromLTRB(4, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Checkbox(
                value: r['on'] == true,
                onChanged: (v) => _set(r, 'on', v ?? false),
              ),
              Expanded(
                child: Text.user(
                  _t(r['name']),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Row(
              children: [
                field('work', 'Travaux'),
                const SizedBox(width: 10),
                field('exam', 'Examen'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
