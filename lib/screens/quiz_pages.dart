import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/campus.dart';
import '../services/grades.dart' show points;
import '../services/quiz.dart';
import '../services/workshop.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_choice.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show newSchoolId, shownDay;

String _t(Object? value) => value?.toString() ?? '';
List<Line> _list(Object? rows) => List<Line>.from((rows as List?) ?? const []);

const _bold = TextStyle(fontWeight: FontWeight.w800);

/// Une question, avec ses choix ou sa ligne à remplir.
class _Question extends StatelessWidget {
  const _Question(this.n, this.q, {required this.child, this.top});
  final int n;
  final Line q;
  final Widget child;
  final Widget? top;

  @override
  Widget build(BuildContext context) => GlowCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Question $n',
                style: const TextStyle(color: Nuit.soft),
              ),
            ),
            top ??
                Text(
                  '${points(q['points'])} point(s)',
                  style: const TextStyle(color: Nuit.soft),
                ),
          ],
        ),
        const SizedBox(height: 4),
        Text.user(
          _t(q['body']),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice(
    this.text, {
    required this.on,
    required this.many,
    this.onTap,
    this.color = Nuit.bleu,
    this.icon,
  });
  final String text;
  final bool on, many;
  final VoidCallback? onTap;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    selected: on,
    child: GlowCard(
      radius: 14,
      margin: const EdgeInsets.only(top: 6),
      color: color,
      selected: on || icon != null,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        children: [
          Icon(
            icon ??
                (many
                    ? (on
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded)
                    : (on
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded)),
            color: on || icon != null ? Nuit.fort : Nuit.soft,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text.user(text)),
        ],
      ),
    ),
  );
}

/// Un quiz : l'élève répond, le professeur lit les résultats, le parent regarde.
class QuizPage extends StatefulWidget {
  const QuizPage({
    super.key,
    required this.item,
    this.quizzes = const Quizzes(),
    this.students = const [],
    this.student,
    this.onEdit,
  });
  final String item;
  final Quizzes quizzes;

  /// Les enfants du parent dans cette classe.
  final List<Line> students;

  /// La copie d'un élève, ouverte par le professeur.
  final String? student;

  /// Change les questions, tant que personne n'a commencé.
  final Future<void> Function(Line quiz)? onEdit;

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> with SchoolReads {
  late String? _who =
      widget.student ?? widget.students.firstOrNull?['id']?.toString();
  Line _quiz = {};
  final _answers = <String, List<Object>>{};
  final _fields = <String, TextEditingController>{};
  Timer? _tick;
  Duration _ahead = Duration.zero;
  bool _busy = false, _again = false, _ended = false;

  bool get _parent => widget.students.isNotEmpty;
  bool get _teacher => _quiz['teacher'] == true;
  List<Line> get _questions => _list(_quiz['questions']);
  String get _key => 'colombe_quiz_${widget.item}';

  /// Je peux répondre maintenant.
  bool get _open =>
      !_teacher &&
      !_parent &&
      _quiz['over'] != true &&
      (_quiz['done'] != true || _again || _quiz['started_at'] != null);

  Duration? get _left {
    final start = DateTime.tryParse(_t(_quiz['started_at']));
    final minutes = _quiz['minutes'] as num?;
    if (start == null || minutes == null) return null;
    return start
        .add(Duration(minutes: minutes.toInt()))
        .difference(DateTime.now().add(_ahead));
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _beat());
  }

  @override
  void dispose() {
    _tick?.cancel();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _beat() {
    final left = _left;
    if (!mounted || left == null || !_open) return;
    setState(() {});
    // À la fin du temps, la copie part toute seule, une fois.
    if (left.isNegative && !_ended && !_busy) {
      _ended = true;
      unawaited(_send(ask: false));
    }
  }

  @override
  Future<void> read() async {
    _quiz = await widget.quizzes.open(widget.item, _who);
    if (DateTime.tryParse(_t(_quiz['now'])) case final now?) {
      _ahead = now.difference(DateTime.now());
    }
    if (_open && _answers.isEmpty && _questions.isNotEmpty) {
      // Une panne de courant ne fait pas perdre les réponses.
      try {
        final kept = (await SharedPreferences.getInstance()).getString(_key);
        if (kept != null) {
          (jsonDecode(kept) as Map).forEach(
            (k, v) => _answers['$k'] = List<Object>.from(v as List),
          );
        }
      } catch (_) {
        // Rien de gardé : la copie commence vide.
      }
    }
  }

  void _set(String question, List<Object> answer) {
    setState(() {
      if (answer.isEmpty) {
        _answers.remove(question);
      } else {
        _answers[question] = answer;
      }
    });
    unawaited(
      SharedPreferences.getInstance().then(
        (p) => p.setString(_key, jsonEncode(_answers)),
      ),
    );
  }

  Future<void> _try(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(quizError(error))));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _begin() => _try(() async {
    await widget.quizzes.start(widget.item);
    _again = true;
    _ended = false;
  });

  Future<void> _send({bool ask = true}) async {
    final empty = _questions.where((q) => !_answers.containsKey(q['id']));
    if (ask &&
        !await sure(
          'Rendre le quiz ?',
          empty.isEmpty
              ? 'Tu as répondu à toutes les questions.'
              : 'Il reste ${empty.length} question(s) sans réponse.',
          'Rendre',
        )) {
      return;
    }
    await _try(() async {
      final done = await widget.quizzes.submit(widget.item, {..._answers});
      _again = false;
      _answers.clear();
      for (final c in _fields.values) {
        c.clear();
      }
      await (await SharedPreferences.getInstance()).remove(_key);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Quiz rendu : ${points(done['score'])} sur ${points(done['max'])}',
          ),
        ),
      );
    });
  }

  Widget _answer(Line q) {
    final id = _t(q['id']), mine = _answers[id] ?? const <Object>[];
    if (q['kind'] == 'text') {
      final field = _fields[id] ??= TextEditingController(
        text: mine.isEmpty ? '' : _t(mine.first),
      );
      return TextField(
        controller: field,
        maxLength: 300,
        decoration: InputDecoration(
          hintText: tr('Ta réponse'),
          counterText: '',
        ),
        onChanged: (v) => _set(id, v.trim().isEmpty ? const [] : [v.trim()]),
      );
    }
    final many = q['kind'] == 'many';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (many)
          const Text(
            'Choisis toutes les bonnes réponses.',
            style: TextStyle(color: Nuit.soft),
          ),
        for (final (i, choice) in (q['choices'] as List).indexed)
          _Choice(
            _t(choice),
            on: mine.contains(i),
            many: many,
            onTap: _busy
                ? null
                : () => _set(
                    id,
                    many
                        ? [
                            for (final x in mine)
                              if (x != i) x,
                            if (!mine.contains(i)) i,
                          ]
                        : [i],
                  ),
          ),
      ],
    );
  }

  /// La correction : ce qui est juste, ce qui a été répondu, et pourquoi.
  Widget _corrected(int n, Line q) {
    final answer = (q['answer'] as List?) ?? const [];
    final given = q['given'] as List?;
    final seen = q.containsKey('right'), right = q['right'] == true;
    final copies = _list(_quiz['copies'])
        .where((c) => c['score'] != null)
        .length;
    return _Question(
      n,
      q,
      top: seen
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  right ? Icons.check_circle_rounded : Icons.cancel_rounded,
                  size: 20,
                  color: right ? Nuit.bon : Nuit.alerte,
                ),
                const SizedBox(width: 6),
                Text(right ? 'Juste' : 'Faux', style: _bold),
              ],
            )
          : _teacher && copies > 0
          ? Text('Réussie par ${q['good']} sur $copies')
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (q['kind'] == 'text') ...[
            if (seen)
              Text.user(
                '${tr('Réponse donnée')} : ${given == null || given.isEmpty ? '—' : given.first}',
              ),
            Text.user('${tr('Bonne réponse')} : ${answer.join(' / ')}'),
          ] else
            for (final (i, choice) in (q['choices'] as List).indexed)
              _Choice(
                _t(choice),
                on: given?.contains(i) ?? false,
                many: q['kind'] == 'many',
                color: answer.contains(i) ? Nuit.vert : Nuit.rouge,
                icon: answer.contains(i)
                    ? Icons.check_rounded
                    : (given?.contains(i) ?? false)
                    ? Icons.close_rounded
                    : null,
              ),
          if (_t(q['why']).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text.user(
                _t(q['why']),
                style: const TextStyle(color: Nuit.soft),
              ),
            ),
          if (_teacher && _who == null && _quiz['locked'] == true)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => _fix(q),
                child: const Text('Corriger la bonne réponse'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _fix(Line q) async {
    final List<Object> answer;
    if (q['kind'] == 'text') {
      final data = await schoolForm(context, 'Bonne réponse', [
        SchoolField(
          'text',
          'Une réponse acceptée par ligne',
          lines: 5,
          initial: (q['answer'] as List).join('\n'),
        ),
      ]);
      if (data == null) return;
      answer = _lines(data['text']!);
    } else {
      final picked = await showDialog<List<Object>>(
        context: context,
        builder: (_) => _FixDialog(q),
      );
      if (picked == null || picked.isEmpty) return;
      answer = picked;
    }
    await _try(() => widget.quizzes.fix(_t(q['id']), answer));
  }

  Future<void> _more(Line pupil) async {
    if (await sure(
      'Donner un essai de plus ?',
      '${pupil['name']} pourra recommencer. Sa meilleure note compte.',
      'Donner',
    )) {
      await _try(() => widget.quizzes.again(widget.item, _t(pupil['id'])));
    }
  }

  Widget _head() {
    final due = DateTime.tryParse(_t(_quiz['due_at']))?.toLocal();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.user(
          _t(_quiz['title']),
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
        ),
        if (_t(_quiz['pupil']).isNotEmpty) Text.user(_t(_quiz['pupil'])),
        if (_t(_quiz['body']).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text.user(_t(_quiz['body'])),
          ),
        const SizedBox(height: 6),
        Text.user(
          [
            '${_quiz['count']} ${tr('question(s)')}',
            '${points(_quiz['max'])} ${tr('point(s)')}',
            if (_quiz['minutes'] != null) '${_quiz['minutes']} min',
            if (due != null)
              '${tr('À rendre pour')} ${shownDay(due)} ${due.hour} h ${due.minute.toString().padLeft(2, '0')}',
            if (_quiz['published'] == false) tr('Brouillon'),
          ].join(' · '),
          style: const TextStyle(color: Nuit.soft),
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _score() => GlowCard(
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        Text.user(
          '${points(_quiz['score'])} / ${points(_quiz['max'])}',
          style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800),
        ),
        Text(
          _quiz['over'] == true
              ? 'Cette note est dans les notes de la classe.'
              : 'La correction s’ouvre après le dernier essai ou la date limite.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Nuit.soft),
        ),
      ],
    ),
  );

  Widget _teacherView() {
    final copies = _list(_quiz['copies']);
    final done = copies.where((c) => c['score'] != null).toList();
    final max = num.tryParse(_t(_quiz['max'])) ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(),
        if (_quiz['locked'] != true && widget.onEdit != null)
          FilledButton.icon(
            onPressed: () async {
              await widget.onEdit!(_quiz);
              if (mounted) await load();
            },
            icon: const Icon(Icons.edit_rounded),
            label: const Text('Modifier le quiz'),
          ),
        if (done.isNotEmpty && max > 0)
          GlowRow(
            icon: Icons.bar_chart_rounded,
            color: Nuit.violet,
            title: '${done.length} copie(s) sur ${copies.length}',
            subtitle:
                'Moyenne : ${points(done.fold<num>(0, (n, c) => n + num.parse(_t(c['score']))) / done.length)} sur ${points(max)}',
          ),
        const SizedBox(height: 10),
        const Text('Questions', style: _bold),
        for (final (i, q) in _questions.indexed) _corrected(i + 1, q),
        const SizedBox(height: 14),
        const Text('Élèves', style: _bold),
        for (final c in copies)
          GlowCard(
            onTap: c['score'] == null
                ? null
                : () => go(
                    QuizPage(
                      item: widget.item,
                      quizzes: widget.quizzes,
                      student: _t(c['id']),
                    ),
                  ),
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.user(_t(c['name']), style: _bold),
                      Text(
                        c['score'] != null
                            ? '${points(c['score'])} sur ${points(max)}'
                            : c['started_at'] != null
                            ? 'En train de répondre'
                            : 'Pas encore rendu',
                        style: const TextStyle(color: Nuit.soft),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Donner un essai de plus'),
                  onPressed:
                      _busy || (c['score'] == null && c['started_at'] == null)
                      ? null
                      : () => _more(c),
                  icon: const Icon(Icons.replay_rounded),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _pupilView() {
    final done = _quiz['done'] == true;
    final hidden =
        _questions.isEmpty &&
        !_parent &&
        _quiz['over'] != true &&
        _quiz['minutes'] != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.students.length > 1)
          SchoolChoice(
            label: 'Enfant',
            rows: widget.students,
            value: _who,
            onChanged: (v) {
              setState(() {
                _who = v;
                loading = true;
              });
              load();
            },
          ),
        _head(),
        if (done) _score(),
        if (!done && (_parent || _quiz['over'] == true))
          SchoolEmpty(
            Icons.quiz_rounded,
            _quiz['over'] == true
                ? 'La date est passée'
                : 'Ce quiz n’est pas encore rendu',
            _quiz['over'] == true
                ? 'Ce quiz n’a pas été rendu. Parles-en au professeur.'
                : 'Le résultat arrivera ici.',
          ),
        if (hidden)
          EnvolButton(
            label: done ? 'Recommencer' : 'Commencer',
            busy: _busy,
            onPressed: _begin,
          )
        else if (_open) ...[
          for (final (i, q) in _questions.indexed)
            _Question(i + 1, q, child: _answer(q)),
          const SizedBox(height: 14),
          EnvolButton(label: 'Rendre le quiz', busy: _busy, onPressed: _send),
        ] else if (done && _quiz['over'] != true && !_parent)
          OutlinedButton.icon(
            onPressed: _quiz['minutes'] != null
                ? _begin
                : () => setState(() => _again = true),
            icon: const Icon(Icons.replay_rounded),
            label: Text('Recommencer (${_quiz['left']} essai(s) de plus)'),
          )
        else if (done && _quiz['over'] == true)
          for (final (i, q) in _questions.indexed) _corrected(i + 1, q),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = _open ? _left : null;
    return Scaffold(
      appBar: AppBar(
        title: const GlowTitle('Quiz'),
        actions: [
          if (left != null)
            Padding(
              padding: const EdgeInsets.only(right: 18),
              child: Text.user(
                clock(left),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: left.inSeconds < 60 ? Nuit.alerte : Nuit.text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
      body: SpaceBody(
        child: state(
          () => _teacher && _who == null
              ? _teacherView()
              : _teacher
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _head(),
                    _score(),
                    for (final (i, q) in _questions.indexed)
                      _corrected(i + 1, q),
                  ],
                )
              : _pupilView(),
        ),
      ),
    );
  }
}

List<Object> _lines(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

class _FixDialog extends StatefulWidget {
  const _FixDialog(this.q);
  final Line q;

  @override
  State<_FixDialog> createState() => _FixDialogState();
}

class _FixDialogState extends State<_FixDialog> {
  late List<Object> _answer = List<Object>.from(widget.q['answer'] as List);

  @override
  Widget build(BuildContext context) {
    final many = widget.q['kind'] == 'many';
    return AlertDialog(
      title: const Text('Bonne réponse'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Toutes les copies seront recomptées.'),
            for (final (i, c) in (widget.q['choices'] as List).indexed)
              _Choice(
                _t(c),
                on: _answer.contains(i),
                many: many,
                onTap: () => setState(
                  () => _answer = !many
                      ? [i]
                      : _answer.contains(i)
                      ? [
                          for (final x in _answer)
                            if (x != i) x,
                        ]
                      : [..._answer, i],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _answer.isEmpty
              ? null
              : () => Navigator.pop(context, _answer),
          child: const Text('Valider'),
        ),
      ],
    );
  }
}

/// Le professeur écrit son quiz : quelques questions, et la note vient seule.
class QuizEditorPage extends StatefulWidget {
  const QuizEditorPage({
    super.key,
    required this.classes,
    this.quiz,
    this.quizzes = const Quizzes(),
    this.workshop = const Workshop(),
  });
  final Workshop workshop;

  /// Mes classes, chacune avec ses matières : `{id, name, subjects: [{id, name}]}`.
  final List<Line> classes;
  final Line? quiz;
  final Quizzes quizzes;

  @override
  State<QuizEditorPage> createState() => _QuizEditorPageState();
}

class _QuizEditorPageState extends State<QuizEditorPage> {
  late final String _id = _t(widget.quiz?['id'] ?? newSchoolId());
  late final _title = TextEditingController(text: _t(widget.quiz?['title']));
  late String? _class =
      (widget.quiz?['class_id'] ?? widget.classes.firstOrNull?['id'])
          ?.toString();
  late String? _subject =
      (widget.quiz?['subject_id'] ?? _subjects.firstOrNull?['id'])?.toString();
  late final _questions = _list(widget.quiz?['questions']);
  late Map<String, String> _rules = {
    'body': _t(widget.quiz?['body']),
    'due': _t(widget.quiz?['due_at']),
    'tries': _t(widget.quiz?['tries'] ?? 1),
    'minutes': _t(widget.quiz?['minutes']),
  };
  bool _busy = false, _changed = false;

  List<Line> get _subjects => _list(
    widget.classes.where((c) => c['id'] == _class).firstOrNull?['subjects'],
  );

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _question([int? at]) async {
    final q = await Navigator.push<Line>(
      context,
      MaterialPageRoute(
        builder: (_) => QuestionPage(at == null ? null : _questions[at]),
      ),
    );
    if (q == null || !mounted) return;
    setState(() {
      _changed = true;
      at == null ? _questions.add(q) : _questions[at] = q;
    });
  }

  /// COLOMBE IA propose des questions ; le professeur les relit et les corrige.
  Future<void> _prepare() async {
    String name(List<Line> from, String? id) =>
        _t(from.where((x) => x['id'] == id).firstOrNull?['name']);
    final data = await schoolForm(context, 'Préparer avec COLOMBE IA', [
      const SchoolField('topic', 'Sujet du quiz'),
      SchoolField(
        'level',
        'Classe ou niveau',
        initial: name(widget.classes, _class),
      ),
      const SchoolField(
        'count',
        'Nombre de questions (3 à 20)',
        kind: FieldKind.number,
        initial: '10',
      ),
    ]);
    if (data == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final made = await widget.workshop.make('quiz', {
        ...data,
        'count': num.tryParse(data['count']!)?.round() ?? 10,
        'subject': name(_subjects, _subject),
      });
      if (!mounted) return;
      setState(() {
        _changed = true;
        if (_title.text.trim().isEmpty) _title.text = _t(made['title']);
        _questions.addAll(
          _list(made['questions'])
              .where((q) => questionProblem(q) == null)
              .take(100 - _questions.length),
        );
      });
      _say('Relisez chaque question et sa réponse avant d’envoyer.');
    } catch (error) {
      if (mounted) _say(workshopError(error));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _settings() async {
    final data = await schoolForm(context, 'Règles du quiz', [
      SchoolField(
        'body',
        'Consigne',
        optional: true,
        lines: 4,
        initial: _rules['body']!,
      ),
      SchoolField(
        'due',
        'À rendre pour',
        optional: true,
        kind: FieldKind.moment,
        initial: _rules['due']!,
      ),
      SchoolField(
        'minutes',
        'Durée en minutes (vide = sans limite)',
        optional: true,
        kind: FieldKind.number,
        initial: _rules['minutes']!,
      ),
      SchoolField(
        'tries',
        'Nombre d’essais (la meilleure note compte)',
        kind: FieldKind.number,
        initial: _rules['tries']!,
      ),
    ]);
    if (data != null) {
      setState(() {
        _changed = true;
        _rules = data;
      });
    }
  }

  void _say(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _save(bool publish) async {
    if (_title.text.trim().isEmpty) return _say('Donnez un titre au quiz.');
    if (_class == null || _subject == null) {
      return _say('Choisissez la classe et la matière.');
    }
    if (_questions.isEmpty) return _say('Ajoutez au moins une question.');
    setState(() => _busy = true);
    try {
      await widget.quizzes.save({
        'p_id': _id,
        'p_class': _class,
        'p_subject': _subject,
        'p_title': _title.text.trim(),
        'p_body': _rules['body'],
        'p_due': _rules['due']!.isEmpty ? null : _rules['due'],
        'p_tries': num.tryParse(_rules['tries']!)?.round() ?? 1,
        'p_minutes': num.tryParse(_rules['minutes']!)?.round(),
        'p_publish': publish,
        'p_questions': [
          for (final q in _questions)
            {
              for (final k in const [
                'kind',
                'body',
                'choices',
                'answer',
                'points',
                'why',
              ])
                k: q[k],
            },
        ],
      });
      if (!mounted) return;
      _say(publish ? 'Quiz envoyé à la classe.' : 'Brouillon enregistré.');
      setState(() => _changed = false);
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _say(quizError(error));
      }
    }
  }

  Future<void> _leave() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Quitter sans enregistrer ?'),
        content: const Text('Les questions écrites seront perdues.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Rester'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitter'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _changed = false);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final total = _questions.fold<num>(
      0,
      (n, q) => n + (num.tryParse(_t(q['points'])) ?? 1),
    );
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (done, _) {
        if (!done) _leave();
      },
      child: SpacePage(
        title: widget.quiz == null ? 'Nouveau quiz' : 'Modifier le quiz',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _title,
              maxLength: 180,
              decoration: InputDecoration(
                labelText: tr('Titre du quiz'),
                counterText: '',
              ),
              onChanged: (_) => _changed = true,
            ),
            const SizedBox(height: 6),
            if (widget.classes.length > 1)
              SchoolChoice(
                label: 'Classe',
                rows: widget.classes,
                value: _class,
                onChanged: (v) => setState(() {
                  _class = v;
                  if (!_subjects.any((s) => s['id'] == _subject)) {
                    _subject = _subjects.firstOrNull?['id']?.toString();
                  }
                }),
              ),
            if (_subjects.length > 1)
              SchoolChoice(
                label: 'Matière',
                rows: _subjects,
                value: _subject,
                onChanged: (v) => setState(() => _subject = v),
              ),
            GlowRow(
              icon: Icons.tune_rounded,
              color: Nuit.violet,
              title: 'Date, durée et essais',
              subtitle: [
                _rules['due']!.isEmpty
                    ? tr('Sans date')
                    : shownDay(DateTime.parse(_rules['due']!).toLocal()),
                _rules['minutes']!.isEmpty
                    ? tr('sans limite de temps')
                    : '${_rules['minutes']} min',
                '${_rules['tries']} ${tr('essai(s)')}',
              ].join(' · '),
              onTap: _settings,
            ),
            GlowRow(
              icon: Icons.auto_awesome_rounded,
              color: Nuit.cyan,
              title: 'Préparer avec COLOMBE IA',
              subtitle: _busy
                  ? 'Préparation…'
                  : 'Elle propose, vous relisez et corrigez',
              onTap: _busy ? null : _prepare,
            ),
            const SizedBox(height: 10),
            for (final (i, q) in _questions.indexed)
              GlowCard(
                onTap: () => _question(i),
                child: ListTile(
                  title: Text.user(
                    '${i + 1}. ${q['body']}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text.user(
                    '${tr(quizKinds[q['kind']]!)} · ${points(q['points'])} ${tr('point(s)')}',
                  ),
                  trailing: IconButton(
                    tooltip: tr('Retirer'),
                    onPressed: () => setState(() {
                      _changed = true;
                      _questions.removeAt(i);
                    }),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _questions.length >= 100 ? null : _question,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Ajouter une question'),
            ),
            const SizedBox(height: 16),
            if (_questions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Total : ${points(total)} point(s)',
                  textAlign: TextAlign.center,
                  style: _bold,
                ),
              ),
            EnvolButton(
              label: 'Envoyer à la classe',
              busy: _busy,
              onPressed: () => _save(true),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => _save(false),
              child: const Text('Garder en brouillon'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Une question, ses choix, et la bonne réponse touchée du doigt.
class QuestionPage extends StatefulWidget {
  const QuestionPage(this.question, {super.key});
  final Line? question;

  @override
  State<QuestionPage> createState() => _QuestionPageState();
}

class _QuestionPageState extends State<QuestionPage> {
  late final Line _q = widget.question ?? const {};
  late String _kind = _t(_q['kind'] ?? 'one');
  late final _body = TextEditingController(text: _t(_q['body']));
  late final _points = TextEditingController(text: points(_q['points'] ?? 1));
  late final _why = TextEditingController(text: _t(_q['why']));
  late final _accepted = TextEditingController(
    text: _kind == 'text' ? (_q['answer'] as List? ?? const []).join('\n') : '',
  );
  late final List<TextEditingController> _choices = [
    for (final c in (_q['choices'] as List?) ?? const [])
      TextEditingController(text: _t(c)),
  ];
  late final Set<TextEditingController> _right = {
    if (_kind != 'text')
      for (final i in (_q['answer'] as List?) ?? const [])
        _choices[(i as num).toInt()],
  };

  @override
  void initState() {
    super.initState();
    while (_choices.length < 2) {
      _choices.add(TextEditingController());
    }
  }

  @override
  void dispose() {
    for (final c in [_body, _points, _why, _accepted, ..._choices]) {
      c.dispose();
    }
    super.dispose();
  }

  void _trueFalse() => setState(() {
    _kind = 'one';
    while (_choices.length > 2) {
      _choices.removeLast();
    }
    _choices[0].text = tr('Vrai');
    _choices[1].text = tr('Faux');
    _right.clear();
  });

  void _done() {
    final kept = [
      for (final c in _choices)
        if (c.text.trim().isNotEmpty) c,
    ];
    final worth = num.tryParse(_points.text.trim().replaceAll(',', '.'));
    final q = <String, dynamic>{
      'kind': _kind,
      'body': _body.text.trim(),
      'choices': _kind == 'text'
          ? <String>[]
          : [for (final c in kept) c.text.trim()],
      'answer': _kind == 'text'
          ? _lines(_accepted.text)
          : [
              for (final (i, c) in kept.indexed)
                if (_right.contains(c)) i,
            ],
      'points': worth,
      'why': _why.text.trim(),
    };
    final problem =
        questionProblem(q) ??
        (worth == null || worth <= 0 || worth > 100
            ? 'Écrivez les points, de 1 à 100.'
            : null);
    if (problem != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    Navigator.pop(context, q);
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Question',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _body,
          minLines: 2,
          maxLines: 6,
          maxLength: 1000,
          decoration: InputDecoration(
            labelText: tr('La question'),
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final MapEntry(:key, :value) in quizKinds.entries)
              ChoiceChip(
                label: Text(value),
                selected: _kind == key,
                onSelected: (_) => setState(() {
                  _kind = key;
                  if (key == 'one' && _right.length > 1) _right.clear();
                }),
              ),
            ActionChip(
              label: const Text('Vrai ou faux'),
              onPressed: _trueFalse,
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_kind == 'text')
          TextField(
            controller: _accepted,
            minLines: 2,
            maxLines: 6,
            decoration: InputDecoration(
              labelText: tr('Bonne réponse'),
              helperText: tr(
                'Une réponse acceptée par ligne. Les accents et les majuscules ne comptent pas.',
              ),
              helperMaxLines: 3,
            ),
          )
        else ...[
          const Text(
            'Touche le rond devant la bonne réponse.',
            style: TextStyle(color: Nuit.soft),
          ),
          for (final (i, c) in _choices.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Bonne réponse'),
                    isSelected: _right.contains(c),
                    onPressed: () => setState(() {
                      if (_kind == 'one') _right.clear();
                      _right.contains(c) ? _right.remove(c) : _right.add(c);
                    }),
                    icon: Icon(
                      _right.contains(c)
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: _right.contains(c) ? Nuit.bon : Nuit.soft,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: c,
                      maxLength: 300,
                      decoration: InputDecoration(
                        hintText: '${tr('Choix')} ${i + 1}',
                        counterText: '',
                      ),
                    ),
                  ),
                  if (_choices.length > 2)
                    IconButton(
                      tooltip: tr('Retirer'),
                      onPressed: () => setState(() {
                        _choices.remove(c);
                        _right.remove(c);
                      }),
                      icon: const Icon(Icons.close_rounded, color: Nuit.soft),
                    ),
                ],
              ),
            ),
          if (_choices.length < 8)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _choices.add(TextEditingController())),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Ajouter un choix'),
              ),
            ),
        ],
        const SizedBox(height: 14),
        TextField(
          controller: _points,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('Points')),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _why,
          minLines: 1,
          maxLines: 4,
          maxLength: 1000,
          decoration: InputDecoration(
            labelText: tr('Explication (facultatif)'),
            helperText: tr('L’élève la lit avec la correction.'),
            counterText: '',
          ),
        ),
        const SizedBox(height: 18),
        EnvolButton(label: 'Garder la question', onPressed: _done),
      ],
    ),
  );
}
