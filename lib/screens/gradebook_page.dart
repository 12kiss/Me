import '../ui.dart';

import '../services/campus.dart';
import '../services/grades.dart';
import '../widgets/nuit.dart';
import '../widgets/offline_note.dart';
import '../widgets/school_choice.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show newSchoolId, shownDay;

String _t(Object? value) => value?.toString() ?? '';
String _day(Object? value) {
  final day = DateTime.tryParse(_t(value));
  return day == null ? '' : shownDay(day);
}

IconData _icon(Object? kind) => switch (kind) {
  'exam' => Icons.workspace_premium_rounded,
  'homework' => Icons.assignment_rounded,
  'oral' => Icons.record_voice_over_rounded,
  'practical' => Icons.science_rounded,
  _ => Icons.edit_note_rounded,
};

/// Le cahier de cotes : une classe, une matière, une période.
class GradebookPage extends StatefulWidget {
  const GradebookPage({super.key, required this.grades});
  final Grades grades;

  @override
  State<GradebookPage> createState() => _GradebookPageState();
}

class _GradebookPageState extends State<GradebookPage> with SchoolReads {
  Line _desk = {}, _book = {};
  String? _class, _subject, _term;

  List<Line> _rows(Line from, String key) =>
      List<Line>.from((from[key] as List?) ?? const []);
  List<Line> get _classes => namedClasses([
    for (final c in _rows(_desk, 'classes'))
      if ((c['subjects'] as List).isNotEmpty) c,
  ]);
  Line? get _k => _classes.where((c) => c['id'] == _class).firstOrNull;
  List<Line> get _subjects =>
      _k == null ? [] : List<Line>.from(_k!['subjects'] as List);
  List<Line> get _terms => [
    for (final t in _rows(_desk, 'terms'))
      if (t['year_id'] == _k?['year_id'])
        {
          ...t,
          if (t['closed_at'] != null)
            'name': '${t['name']} · ${tr('clôturée')}',
        },
  ];
  bool get _open => _book['open'] == true;

  @override
  Future<void> read() async {
    _desk = await widget.grades.desk();
    if (_k == null) _class = _classes.firstOrNull?['id'] as String?;
    if (!_subjects.any((s) => s['id'] == _subject)) {
      _subject = _subjects.firstOrNull?['id'] as String?;
    }
    if (!_terms.any((t) => t['id'] == _term)) {
      _term = currentTerm(
        _rows(_desk, 'terms'),
        _k?['year_id'],
        _t(_desk['today']),
      );
    }
    _book = _class == null || _subject == null || _term == null
        ? {}
        : await widget.grades.book(_class!, _subject!, _term!);
  }

  void _pick(VoidCallback change) {
    setState(() {
      change();
      loading = true;
    });
    load();
  }

  Future<void> _edit([Line? old]) async {
    final data = await schoolForm(
      context,
      old == null ? 'Nouvelle épreuve' : 'Modifier l’épreuve',
      [
        SchoolField(
          'kind',
          'Type',
          options: assessmentKinds,
          initial: _t(old?['kind'] ?? 'quiz'),
        ),
        SchoolField(
          'title',
          'Titre (ex. Interrogation 1)',
          initial: _t(old?['title']),
        ),
        SchoolField(
          'day',
          'Date',
          kind: FieldKind.day,
          initial: _t(old?['held_on'] ?? _desk['today']),
        ),
        SchoolField(
          'max',
          'Sur combien de points',
          kind: FieldKind.number,
          initial: old == null
              ? '20'
              : points(old['max_points']).replaceAll(',', '.'),
        ),
        SchoolField(
          'published',
          'Les élèves voient la note',
          options: const {
            'true': 'Tout de suite',
            'false': 'Seulement au bulletin',
          },
          initial: _t(old?['published'] ?? true),
        ),
      ],
    );
    if (data == null) return;
    final id = _t(old?['id'] ?? newSchoolId());
    final done = await act(
      () => widget.grades.saveAssessment({
        'p_id': id,
        'p_class': _class,
        'p_subject': _subject,
        'p_term': _term,
        'p_kind': data['kind'],
        'p_title': data['title'],
        'p_held': data['day'],
        'p_max': num.parse(data['max']!),
        'p_published': data['published'] == 'true',
      }),
    );
    if (!done || old != null || !mounted) return;
    final made = _rows(
      _book,
      'assessments',
    ).where((a) => a['id'] == id).firstOrNull;
    if (made != null) _marks(made);
  }

  void _marks(Line assessment) => go(
    MarksEntryPage(
      grades: widget.grades,
      assessment: assessment,
      pupils: _rows(_book, 'pupils'),
      open: _open,
      onEdit: assessment['homework'] == true ? null : () => _edit(assessment),
      onDelete: assessment['homework'] == true
          ? null
          : () async =>
                await sure(
                  'Supprimer cette épreuve ?',
                  'Ses notes seront retirées du calcul. Le registre garde la trace.',
                ) &&
                await act(
                  () => widget.grades.deleteAssessment(_t(assessment['id'])),
                ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final pupils = _rows(_book, 'pupils');
    return Scaffold(
      appBar: AppBar(title: const GlowTitle('Cotation')),
      body: SpaceBody(
        child: state(() {
          if (_classes.isEmpty) {
            return const SchoolEmpty(
              Icons.edit_note_rounded,
              'Aucune classe à coter',
              'La direction vous donne une classe et une matière dans « Affectations ».',
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const OfflineNote(),
              SchoolChoice(
                label: 'Classe',
                rows: _classes,
                value: _class,
                onChanged: (v) => _pick(() => _class = v),
              ),
              SchoolChoice(
                label: 'Matière',
                rows: _subjects,
                value: _subject,
                onChanged: (v) => _pick(() => _subject = v),
              ),
              SchoolChoice(
                label: 'Période',
                rows: _terms,
                value: _term,
                onChanged: (v) => _pick(() => _term = v),
              ),
              if (_term == null)
                const SchoolEmpty(
                  Icons.event_busy_rounded,
                  'Aucune période',
                  'La direction ajoute d’abord les périodes de l’année.',
                )
              else ...[
                Text(
                  'Au bulletin : travaux sur ${points(_book['work_max'])}, examen sur ${points(_book['exam_max'])}',
                  style: const TextStyle(color: Nuit.soft),
                ),
                const SizedBox(height: 12),
                if (!_open)
                  const GlowRow(
                    icon: Icons.lock_rounded,
                    color: Nuit.orange,
                    title: 'Période clôturée',
                    subtitle: 'Les notes se lisent, mais ne changent plus.',
                  )
                else ...[
                  EnvolButton(label: 'Nouvelle épreuve', onPressed: _edit),
                  const SizedBox(height: 12),
                ],
                if (pupils.isEmpty)
                  const SchoolEmpty(
                    Icons.groups_rounded,
                    'Aucun élève dans cette classe',
                    'La direction inscrit d’abord les élèves.',
                  )
                else
                  GlowRow(
                    icon: Icons.rate_review_rounded,
                    color: Nuit.bleu,
                    title: 'Appréciations',
                    subtitle: 'Une phrase par élève, pour le bulletin',
                    onTap: () => go(
                      RemarksPage(
                        pupils: pupils,
                        remarks: Line.from(
                          (_book['remarks'] as Map?) ?? const {},
                        ),
                        open: _open,
                        save: (student, text) => widget.grades.saveRemark(
                          _class!,
                          _term!,
                          student,
                          _subject,
                          text,
                        ),
                      ),
                    ),
                  ),
                for (final a in _rows(_book, 'assessments'))
                  GlowRow(
                    icon: _icon(a['kind']),
                    color: a['kind'] == 'exam' ? Nuit.rose : Nuit.violet,
                    title: _t(a['title']),
                    subtitle: [
                      tr(assessmentKinds[a['kind']] ?? ''),
                      _day(a['held_on']),
                      '${tr('sur')} ${points(a['max_points'])}',
                      '${(a['marks'] as Map).length} / ${pupils.length} ${tr('notes')}',
                      if ((a['handed'] as List).isNotEmpty)
                        '${(a['handed'] as List).length} ${tr('copies à corriger')}',
                    ].join(' · '),
                    onTap: () => _marks(a),
                  ),
              ],
            ],
          );
        }),
      ),
    );
  }
}

class _Entry {
  _Entry(this.status, String text, this.comment)
    : text = TextEditingController(text: text);
  String status, comment;
  final TextEditingController text;
  String get key => '$status|${text.text.trim()}|$comment';
}

/// Les notes de toute la classe, tapées à la suite et enregistrées ensemble.
class MarksEntryPage extends StatefulWidget {
  const MarksEntryPage({
    super.key,
    required this.grades,
    required this.assessment,
    required this.pupils,
    required this.open,
    this.onEdit,
    this.onDelete,
  });
  final Grades grades;
  final Line assessment;
  final List<Line> pupils;
  final bool open;
  final Future<void> Function()? onEdit;
  final Future<bool> Function()? onDelete;

  @override
  State<MarksEntryPage> createState() => _MarksEntryPageState();
}

class _MarksEntryPageState extends State<MarksEntryPage> {
  final _entries = <String, _Entry>{};
  final _saved = <String, String>{};
  bool _busy = false;

  num get _max => num.parse(_t(widget.assessment['max_points']));

  @override
  void initState() {
    super.initState();
    final marks = widget.assessment['marks'] as Map;
    for (final p in widget.pupils) {
      final id = _t(p['id']), m = marks[id] as Map?;
      final entry = _Entry(
        _t(m?['status'] ?? 'graded'),
        m?['score'] == null ? '' : points(m!['score']),
        _t(m?['comment']),
      );
      entry.text.addListener(() => setState(() {}));
      _entries[id] = entry;
      _saved[id] = entry.key;
    }
  }

  @override
  void dispose() {
    for (final e in _entries.values) {
      e.text.dispose();
    }
    super.dispose();
  }

  bool _wrong(_Entry e) =>
      e.status == 'graded' &&
      e.text.text.trim().isNotEmpty &&
      readMark(e.text.text, _max) == null;

  List<String> get _changed => [
    for (final e in _entries.entries)
      if (e.value.key != _saved[e.key]) e.key,
  ];

  Future<void> _save() async {
    if (_busy) return;
    if (_entries.values.any(_wrong)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Une note est fausse : elle va de 0 à ${points(_max)}.',
          ),
        ),
      );
      return;
    }
    final changed = _changed;
    setState(() => _busy = true);
    try {
      await widget.grades.saveMarks(_t(widget.assessment['id']), [
        for (final id in changed)
          if (_entries[id] case final e?)
            if (e.status == 'graded' && e.text.text.trim().isEmpty)
              {'student': id, 'status': null}
            else
              {
                'student': id,
                'status': e.status,
                if (e.status == 'graded') 'score': readMark(e.text.text, _max),
                'comment': e.comment,
              },
      ], '${tr('Notes')} · ${_t(widget.assessment['title'])}');
      for (final id in changed) {
        _saved[id] = _entries[id]!.key;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(savedWords('Notes enregistrées.'))),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(campusError(error))));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _comment(_Entry e) async {
    final data = await schoolForm(context, 'Commentaire', [
      SchoolField(
        'text',
        'Pour l’élève et ses parents',
        initial: e.comment,
        optional: true,
        lines: 4,
      ),
    ]);
    if (data != null && mounted) {
      setState(() => e.comment = data['text']!);
    }
  }

  Future<void> _leave(bool didPop) async {
    if (didPop) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Quitter sans enregistrer ?'),
        content: Text('${_changed.length} note(s) seront perdues.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitter'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Rester'),
          ),
        ],
      ),
    );
    if (go == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final changed = _changed;
    final given = [
      for (final e in _entries.values)
        if (e.status == 'absent')
          0
        else if (e.status == 'graded')
          ?readMark(e.text.text, _max),
    ];
    final average = given.isEmpty
        ? null
        : given.fold<num>(0, (a, b) => a + b) / given.length;
    return PopScope(
      canPop: changed.isEmpty,
      onPopInvokedWithResult: (didPop, _) => _leave(didPop),
      child: Scaffold(
        appBar: AppBar(
          title: Text.user(_t(widget.assessment['title'])),
          actions: [
            if (widget.open && widget.onEdit != null) ...[
              IconButton(
                tooltip: tr('Modifier l’épreuve'),
                icon: const Icon(Icons.edit_rounded),
                onPressed: () {
                  Navigator.pop(context);
                  widget.onEdit!();
                },
              ),
              IconButton(
                tooltip: tr('Supprimer'),
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () async {
                  if (await widget.onDelete!() && context.mounted) {
                    Navigator.pop(context);
                  }
                },
              ),
            ],
          ],
        ),
        bottomNavigationBar: !widget.open || changed.isEmpty
            ? null
            : SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    sideRoom(context, most: 828),
                    8,
                    sideRoom(context, most: 828),
                    12,
                  ),
                  child: EnvolButton(
                    label: 'Enregistrer (${changed.length})',
                    busy: _busy,
                    onPressed: _save,
                  ),
                ),
              ),
        body: SpaceBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                average == null
                    ? 'Sur ${points(_max)} points'
                    : 'Sur ${points(_max)} points · moyenne de la classe : ${points(average)}',
                style: const TextStyle(color: Nuit.soft),
              ),
              const SizedBox(height: 10),
              for (final p in widget.pupils)
                if (_entries[_t(p['id'])] case final e?) _row(p, e),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(Line pupil, _Entry e) => GlowCard(
    padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.user(
                _t(pupil['name']),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (e.comment.isNotEmpty)
                Text.user(
                  e.comment,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Nuit.soft, fontSize: 13),
                )
              else if ((widget.assessment['handed'] as List).contains(
                pupil['id'],
              ))
                const Text(
                  'Copie rendue, à corriger',
                  style: TextStyle(color: Nuit.attention, fontSize: 13),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 88,
          child: e.status == 'graded'
              ? TextField(
                  key: ValueKey('note ${pupil['id']}'),
                  controller: e.text,
                  enabled: widget.open,
                  textAlign: TextAlign.center,
                  textInputAction: TextInputAction.next,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: _wrong(e) ? Nuit.alerte : Nuit.fort,
                  ),
                  decoration: InputDecoration(
                    hintText: '—',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    errorText: _wrong(e) ? '0 – ${points(_max)}' : null,
                  ),
                )
              : Text(
                  e.status == 'absent' ? 'Absent' : 'Dispensé',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: e.status == 'absent' ? Nuit.alerte : Nuit.info,
                  ),
                ),
        ),
        PopupMenuButton<String>(
          tooltip: tr('Autres choix'),
          enabled: widget.open,
          onSelected: (v) {
            if (v == 'comment') {
              _comment(e);
            } else {
              setState(() {
                e.status = v;
                if (v != 'graded') e.text.clear();
              });
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'graded', child: Text('Donner une note')),
            PopupMenuItem(value: 'absent', child: Text('Absent : zéro')),
            PopupMenuItem(
              value: 'excused',
              child: Text('Dispensé : ne compte pas'),
            ),
            PopupMenuItem(value: 'comment', child: Text('Commentaire')),
          ],
        ),
      ],
    ),
  );
}

/// L'appréciation de chaque élève dans une matière.
class RemarksPage extends StatefulWidget {
  const RemarksPage({
    super.key,
    required this.pupils,
    required this.remarks,
    required this.open,
    required this.save,
  });
  final List<Line> pupils;
  final Line remarks;
  final bool open;
  final Future<void> Function(String student, String text) save;

  @override
  State<RemarksPage> createState() => _RemarksPageState();
}

class _RemarksPageState extends State<RemarksPage> {
  late final _said = Line.from(widget.remarks);

  Future<void> _write(String id, String name) async {
    final data = await schoolForm(context, name, [
      SchoolField(
        'text',
        'Appréciation',
        initial: _t(_said[id]),
        optional: true,
        lines: 4,
      ),
    ]);
    if (data == null) return;
    try {
      await widget.save(id, data['text']!);
      if (mounted) setState(() => _said[id] = data['text']);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(campusError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Appréciations',
    child: Column(
      children: [
        for (final p in widget.pupils)
          GlowRow(
            icon: Icons.person_rounded,
            color: _t(_said[p['id']]).isEmpty ? Nuit.orange : Nuit.vert,
            title: _t(p['name']),
            subtitle: _t(_said[p['id']]).isEmpty
                ? 'Rien d’écrit'
                : _t(_said[p['id']]),
            onTap: widget.open
                ? () => _write(_t(p['id']), _t(p['name']))
                : null,
          ),
      ],
    ),
  );
}
