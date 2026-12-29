import '../services/campus.dart';
import '../services/university.dart' show universityError;
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show newSchoolId, shownDay;

String _t(Object? value) => value?.toString() ?? '';
String _day(Object? value) {
  final at = DateTime.tryParse(_t(value))?.toLocal();
  return at == null ? '' : shownDay(at);
}

/// Les questions d'un cours : on cherche d'abord, on demande ensuite.
class ForumView extends StatefulWidget {
  const ForumView({super.key, required this.campus, required this.course});
  final Campus campus;
  final String course;

  @override
  State<ForumView> createState() => _ForumViewState();
}

class _ForumViewState extends State<ForumView> with SchoolReads {
  List<Line> _rows = [];
  String _query = '';
  bool _more = false;

  @override
  Future<void> read() async {
    final asked = _query;
    final rows = await widget.campus.forum(widget.course, asked, 0);
    if (asked != _query) return;
    _rows = rows;
    _more = rows.length == 50;
  }

  Future<void> _ask() async {
    final data = await schoolForm(context, 'Poser une question', [
      SchoolField('title', 'Ta question', initial: _query),
      const SchoolField(
        'body',
        'Explique un peu plus',
        optional: true,
        lines: 6,
      ),
    ]);
    if (data == null) return;
    try {
      await widget.campus.ask(
        newSchoolId(),
        widget.course,
        data['title']!,
        data['body']!,
      );
      _query = '';
      await load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(universityError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => state(
    () => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          decoration: InputDecoration(
            hintText: tr('Chercher une question'),
            prefixIcon: const Icon(Icons.search_rounded),
          ),
          onChanged: (v) {
            _query = v.trim();
            load();
          },
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _ask,
          icon: const Icon(Icons.help_rounded),
          label: const Text('Poser une question'),
        ),
        const SizedBox(height: 8),
        if (_rows.isEmpty)
          SchoolEmpty(
            Icons.question_answer_rounded,
            _query.isEmpty ? 'Aucune question' : 'Rien trouvé',
            _query.isEmpty
                ? 'Une question posée ici aide aussi les autres.'
                : 'Pose ta question : le professeur est prévenu.',
          ),
        for (final q in _rows)
          GlowRow(
            icon: q['solved'] == true
                ? Icons.check_circle_rounded
                : Icons.help_rounded,
            color: q['solved'] == true ? Nuit.vert : Nuit.rose,
            title: _t(q['title']),
            subtitle: [
              _t(q['author']),
              '${q['answers']} ${tr('réponse(s)')}',
              if (q['solved'] == true) tr('résolue'),
              _day(q['created_at']),
            ].join(' · '),
            onTap: () =>
                go(QuestionPageView(campus: widget.campus, id: _t(q['id']))),
          ),
        if (_more)
          OutlinedButton(
            onPressed: () async {
              final next = await widget.campus.forum(
                widget.course,
                _query,
                _rows.length,
              );
              if (!mounted) return;
              setState(() {
                _rows.addAll(next);
                _more = next.length == 50;
              });
            },
            child: const Text('Voir la suite'),
          ),
      ],
    ),
  );
}

/// Une question et ses réponses ; la bonne passe en tête.
class QuestionPageView extends StatefulWidget {
  const QuestionPageView({super.key, required this.campus, required this.id});
  final Campus campus;
  final String id;

  @override
  State<QuestionPageView> createState() => _QuestionPageViewState();
}

class _QuestionPageViewState extends State<QuestionPageView> with SchoolReads {
  Line _q = {};
  final _input = TextEditingController();
  bool _busy = false;

  /// La même réponse, renvoyée après une coupure, n'est publiée qu'une fois.
  String _next = newSchoolId();

  @override
  Future<void> read() async => _q = await widget.campus.question(widget.id);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<bool> _do(Future<void> Function() action) async {
    setState(() => _busy = true);
    var ok = true;
    try {
      await action();
      await load();
    } catch (error) {
      ok = false;
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(universityError(error))));
      }
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    if (await _do(() => widget.campus.answer(_next, widget.id, text))) {
      _input.clear();
      _next = newSchoolId();
    }
  }

  Future<void> _hide([String? answer]) async {
    if (!await sure(
      answer == null ? 'Retirer cette question ?' : 'Retirer cette réponse ?',
      'Elle disparaît pour tout le cours.',
      'Retirer',
    )) {
      return;
    }
    if (answer != null) {
      await _do(() => widget.campus.forumAct('hide', widget.id, answer));
      return;
    }
    try {
      await widget.campus.forumAct('hide', widget.id);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(universityError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final guide = _q['guide'] == true, mine = _q['mine'] == true;
    return Scaffold(
      appBar: AppBar(
        title: const GlowTitle('Question'),
        actions: [
          if (guide || mine)
            IconButton(
              tooltip: tr('Retirer'),
              onPressed: _hide,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: SpaceBody(
        child: state(
          () => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text.user(
                _t(_q['title']),
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text.user(
                '${_q['author']} · ${_day(_q['created_at'])}',
                style: const TextStyle(color: Nuit.soft),
              ),
              if (_t(_q['body']).isNotEmpty) ...[
                const SizedBox(height: 10),
                SelectionArea(child: Text.user(_t(_q['body']))),
              ],
              const SizedBox(height: 14),
              for (final a in List<Line>.from(_q['answers'] as List))
                GlowCard(
                  color: Nuit.vert,
                  selected: a['id'] == _q['solved_by'],
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (a['id'] == _q['solved_by'])
                        const Text(
                          'Bonne réponse',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      Text.user(
                        [
                          _t(a['author']),
                          if (a['teacher'] == true) tr('Enseignant'),
                          _day(a['created_at']),
                        ].join(' · '),
                        style: const TextStyle(color: Nuit.soft),
                      ),
                      const SizedBox(height: 4),
                      SelectionArea(child: Text.user(_t(a['body']))),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed:
                                _busy ||
                                    a['mine'] == true ||
                                    a['thanked'] == true
                                ? null
                                : () => _do(
                                    () => widget.campus.forumAct(
                                      'thank',
                                      widget.id,
                                      _t(a['id']),
                                    ),
                                  ),
                            icon: const Icon(Icons.thumb_up_alt_rounded),
                            label: Text('Merci (${a['thanks']})'),
                          ),
                          if (guide || mine)
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _do(
                                      () => widget.campus.forumAct(
                                        'solve',
                                        widget.id,
                                        _t(a['id']),
                                      ),
                                    ),
                              child: Text(
                                a['id'] == _q['solved_by']
                                    ? 'Enlever la marque'
                                    : 'C’est la bonne réponse',
                              ),
                            ),
                          if (guide || a['mine'] == true)
                            IconButton(
                              tooltip: tr('Retirer'),
                              onPressed: _busy
                                  ? null
                                  : () => _hide(_t(a['id'])),
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Nuit.soft,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _input,
                minLines: 2,
                maxLines: 8,
                maxLength: 5000,
                decoration: InputDecoration(
                  hintText: tr('Ta réponse'),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              EnvolButton(label: 'Répondre', busy: _busy, onPressed: _send),
            ],
          ),
        ),
      ),
    );
  }
}
