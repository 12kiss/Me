import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;

import '../services/campus.dart';
import '../services/grades.dart' show points, readMark;
import '../services/registry.dart';
import '../services/school_docs_pdf.dart';
import '../services/university.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show isoDay, newSchoolId, shownDay;

String _t(Object? value) => value?.toString() ?? '';
String _day(Object? value) {
  final at = DateTime.tryParse(_t(value))?.toLocal();
  return at == null ? '' : shownDay(at);
}

const _bold = TextStyle(fontWeight: FontWeight.w800);

/// Agir, relire, et dire ce qui n'a pas marché : commun à ces pages.
mixin _Acts<T extends StatefulWidget> on SchoolReads<T> {
  bool busy = false;

  void say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> run(Future<void> Function() action, [String? done]) async {
    setState(() => busy = true);
    var ok = true;
    try {
      await action();
      await load();
      if (done != null) say(done);
    } catch (error) {
      ok = false;
      say(universityError(error));
    }
    if (mounted) setState(() => busy = false);
    return ok;
  }
}

/// Le relevé officiel, prêt à imprimer. Le cachet vient de la direction.
Future<Uint8List> recordPdf(
  Registry registry,
  Line record, {
  required bool stamp,
}) async {
  final school = await registry.identity();
  return compute(tablePdf, (
    (
      name: _t(school['name']),
      motto: _t(school['motto']),
      address: _t(school['address']),
      approval: _t(school['approval']),
      logo: await Registry.image(school['logo_path']),
      stamp: stamp ? await Registry.image(school['stamp_path']) : null,
    ),
    title: 'Relevé de notes - ${record['name']}',
    note: [
      if (_t(record['number']).isNotEmpty) 'Matricule : ${record['number']}',
      if (_day(record['born_on']).isNotEmpty)
        'Né(e) le ${_day(record['born_on'])}',
      'Crédits validés : ${points(record['validated'])} sur ${points(record['credits'])}',
      'Moyenne : ${points(record['average'])} / 20',
      'Fait le ${shownDay(DateTime.now())}',
    ].join('\n'),
    columns: ['Année', 'Cours', 'Crédits', 'Note / 20', 'Résultat'],
    widths: <double>[1.3, 3.4, .9, 1, 1.3],
    rows: [
      for (final r in List<Line>.from(record['rows'] as List))
        [
          _t(r['year']),
          _t(r['title']),
          points(r['credits']),
          points(r['score']),
          r['validated'] == true ? 'Validé' : 'Non validé',
        ],
    ],
  ));
}

/// Les crédits d'un étudiant, vus par lui, sa famille ou l'administration.
class CreditsView extends StatefulWidget {
  const CreditsView({
    super.key,
    required this.university,
    required this.registry,
    required this.student,
    this.stamp = false,
  });
  final University university;
  final Registry registry;
  final String student;
  final bool stamp;

  @override
  State<CreditsView> createState() => _CreditsViewState();
}

class _CreditsViewState extends State<CreditsView>
    with SchoolReads, _Acts<CreditsView> {
  Line _data = {};

  @override
  Future<void> read() async =>
      _data = await widget.university.record(widget.student);

  Future<void> _print() => run(() async {
    final bytes = await recordPdf(widget.registry, _data, stamp: widget.stamp);
    await FilePicker.saveFile(
      fileName: 'releve-COLOMBE.pdf',
      bytes: bytes,
      mimeType: 'application/pdf',
    );
  });

  @override
  Widget build(BuildContext context) => state(() {
    final rows = List<Line>.from((_data['rows'] as List?) ?? const []);
    if (rows.isEmpty) {
      return const SchoolEmpty(
        Icons.workspace_premium_rounded,
        'Pas encore de résultat',
        'Les cours terminés et leurs crédits arrivent ici.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlowCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Text.user(
                '${points(_data['validated'])} / ${points(_data['credits'])}',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Text('crédits validés'),
              Text(
                'Moyenne ${points(_data['average'])} sur 20',
                style: const TextStyle(color: Nuit.soft),
              ),
            ],
          ),
        ),
        for (final r in rows)
          GlowRow(
            icon: r['validated'] == true
                ? Icons.verified_rounded
                : Icons.replay_rounded,
            color: r['validated'] == true ? Nuit.vert : Nuit.orange,
            title: _t(r['title']),
            subtitle: [
              _t(r['year']),
              '${points(r['score'])} / 20',
              '${points(r['credits'])} ${tr('crédits')}',
              if (r['session'] == 'second') tr('deuxième session'),
              tr(r['validated'] == true ? 'validé' : 'non validé'),
            ].join(' · '),
          ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: busy ? null : _print,
          icon: const Icon(Icons.picture_as_pdf_rounded),
          label: const Text('Relevé en PDF'),
        ),
        if (!widget.stamp)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Pour un relevé avec le cachet, demande à la direction.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Nuit.soft),
            ),
          ),
      ],
    );
  });
}

/// Le parcours d'un étudiant : choisir ses cours, compter ses crédits.
class PathPage extends StatefulWidget {
  const PathPage({
    super.key,
    required this.university,
    required this.registry,
    required this.student,
  });
  final University university;
  final Registry registry;
  final String student;

  @override
  State<PathPage> createState() => _PathPageState();
}

class _PathPageState extends State<PathPage> with SchoolReads, _Acts<PathPage> {
  List<Line> _courses = [];
  bool _credits = false;

  @override
  Future<void> read() async => _courses = await widget.university.catalog();

  Widget _course(Line c) {
    final status = c['status'], seats = c['seats'] as num?;
    final full = seats != null && (c['taken'] as num) >= seats;
    final inside = status == 'pending' || status == 'accepted';
    return GlowCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.user(_t(c['title']), style: _bold),
          Text.user(
            [
              if (c['faculty'] != null) _t(c['faculty']),
              _t(c['class']),
              if (c['credits'] != null)
                '${points(c['credits'])} ${tr('crédits')}',
              if (c['teacher'] != null) _t(c['teacher']),
              if (seats != null) '${c['taken']} / $seats ${tr('places')}',
            ].join(' · '),
            style: const TextStyle(color: Nuit.soft),
          ),
          if (_t(c['about']).isNotEmpty) Text.user(_t(c['about'])),
          const SizedBox(height: 8),
          if (status == 'accepted')
            const Text(
              'Tu suis ce cours. Il est dans « Cours et modules ».',
              style: TextStyle(color: Nuit.bon),
            ),
          if (status == 'refused')
            const Text('Demande refusée', style: TextStyle(color: Nuit.alerte))
          else
            Align(
              alignment: Alignment.centerRight,
              child: inside
                  ? TextButton(
                      onPressed: busy
                          ? null
                          : () async {
                              if (await sure(
                                'Quitter ce cours ?',
                                'Tu pourras demander encore une fois.',
                                'Quitter',
                              )) {
                                await run(
                                  () => widget.university.register(
                                    _t(c['id']),
                                    false,
                                  ),
                                );
                              }
                            },
                      child: Text(
                        status == 'pending'
                            ? 'En attente · annuler'
                            : 'Quitter',
                      ),
                    )
                  : FilledButton(
                      onPressed: busy || full
                          ? null
                          : () => run(
                              () =>
                                  widget.university.register(_t(c['id']), true),
                              'Demande envoyée au professeur.',
                            ),
                      child: Text(full ? 'Complet' : 'M’inscrire'),
                    ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Mon parcours',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final (value, label) in const [
              (false, 'Cours à choisir'),
              (true, 'Mes crédits'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _credits == value,
                onSelected: (_) => setState(() => _credits = value),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_credits)
          CreditsView(
            university: widget.university,
            registry: widget.registry,
            student: widget.student,
          )
        else
          state(
            () => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Les cours de ta promotion sont déjà à toi. Ici, ceux que les autres promotions t’ouvrent.',
                  style: TextStyle(color: Nuit.soft),
                ),
                if (_courses.isEmpty)
                  const SchoolEmpty(
                    Icons.app_registration_rounded,
                    'Aucun cours ouvert',
                    'Un professeur peut ouvrir son cours aux autres promotions.',
                  ),
                for (final c in _courses) _course(c),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Pour le professeur : qui entre dans le cours, et qui valide les crédits.
class CourseDeskPage extends StatefulWidget {
  const CourseDeskPage({
    super.key,
    required this.university,
    required this.course,
    required this.title,
  });
  final University university;
  final String course, title;

  @override
  State<CourseDeskPage> createState() => _CourseDeskPageState();
}

class _CourseDeskPageState extends State<CourseDeskPage>
    with SchoolReads, _Acts<CourseDeskPage> {
  Line _data = {};
  final _scores = <String, TextEditingController>{};

  List<Line> _rows(String key) =>
      List<Line>.from((_data[key] as List?) ?? const []);

  @override
  Future<void> read() async {
    _data = await widget.university.desk(widget.course);
    for (final s in _rows('students')) {
      // Une note en train de s'écrire n'est jamais remplacée.
      _scores[_t(s['id'])] ??= TextEditingController(
        text: s['score'] == null ? '' : points(s['score']),
      );
    }
  }

  @override
  void dispose() {
    for (final c in _scores.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _settings() async {
    final data = await schoolForm(context, 'Inscriptions et crédits', [
      SchoolField(
        'open',
        'Les autres promotions',
        options: const {
          'true': 'Peuvent demander à suivre ce cours',
          'false': 'Ne peuvent pas s’inscrire',
        },
        initial: '${_data['open'] == true}',
      ),
      SchoolField(
        'seats',
        'Nombre de places (vide = sans limite)',
        optional: true,
        kind: FieldKind.number,
        initial: _t(_data['seats']),
      ),
      SchoolField(
        'credits',
        'Crédits du cours',
        optional: true,
        kind: FieldKind.number,
        initial: _t(_data['credits']),
      ),
    ]);
    if (data == null) return;
    await run(
      () => widget.university.settings(
        widget.course,
        data['open'] == 'true',
        num.tryParse(data['seats']!)?.round(),
        num.tryParse(data['credits']!),
      ),
    );
  }

  Future<void> _save(bool publish) async {
    final rows = <Line>[];
    for (final s in _rows('students')) {
      final text = _scores[_t(s['id'])]?.text.trim() ?? '';
      if (text.isEmpty) continue;
      final score = readMark(text, 20);
      if (score == null) {
        return say('La note de ${s['name']} doit être entre 0 et 20.');
      }
      rows.add({'student': s['id'], 'score': score});
    }
    if (rows.isEmpty) return say('Écrivez au moins une note.');
    if (publish &&
        !await sure(
          'Publier ces résultats ?',
          'Chaque étudiant voit sa note et ses crédits. À partir de 10 sur 20, le cours est validé.',
          'Publier',
        )) {
      return;
    }
    await run(
      () => widget.university.saveResults(widget.course, rows, publish),
      publish ? 'Résultats publiés.' : 'Notes gardées.',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text.user(widget.title)),
    body: SpaceBody(
      child: state(() {
        final requests = _rows('requests'), students = _rows('students');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GlowRow(
              icon: Icons.app_registration_rounded,
              color: Nuit.cyan,
              title: _data['open'] == true
                  ? 'Ouvert aux autres promotions'
                  : 'Réservé à la promotion',
              subtitle: [
                if (_data['seats'] != null) '${_data['seats']} ${tr('places')}',
                _data['credits'] == null
                    ? tr('crédits à fixer')
                    : '${points(_data['credits'])} ${tr('crédits')}',
              ].join(' · '),
              onTap: busy ? null : _settings,
            ),
            for (final r in requests)
              GlowCard(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.user(_t(r['name']), style: _bold),
                          Text(
                            r['status'] == 'pending'
                                ? 'Demande à suivre ce cours'
                                : 'Inscrit d’une autre promotion',
                            style: const TextStyle(color: Nuit.soft),
                          ),
                        ],
                      ),
                    ),
                    if (r['status'] == 'pending')
                      IconButton(
                        tooltip: tr('Accepter'),
                        onPressed: busy
                            ? null
                            : () => run(
                                () => widget.university.decide(
                                  widget.course,
                                  _t(r['id']),
                                  true,
                                ),
                              ),
                        icon: const Icon(Icons.check_rounded, color: Nuit.bon),
                      ),
                    IconButton(
                      tooltip: tr('Refuser'),
                      onPressed: busy
                          ? null
                          : () => run(
                              () => widget.university.decide(
                                widget.course,
                                _t(r['id']),
                                false,
                              ),
                            ),
                      icon: const Icon(Icons.close_rounded, color: Nuit.alerte),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            const Text('Note finale sur 20', style: _bold),
            const Text(
              'COLOMBE propose la moyenne des cotes. Tu peux la changer.',
              style: TextStyle(color: Nuit.soft),
            ),
            for (final s in students)
              GlowCard(
                padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.user(_t(s['name']), style: _bold),
                          if (s['published'] == true)
                            const Text(
                              'Publié',
                              style: TextStyle(color: Nuit.bon),
                            ),
                          if (s['idea'] != null)
                            TextButton(
                              onPressed: () => setState(
                                () => _scores[_t(s['id'])]!.text = points(
                                  s['idea'],
                                ),
                              ),
                              child: Text('Prendre ${points(s['idea'])}'),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 90,
                      child: TextField(
                        controller: _scores[_t(s['id'])],
                        enabled: _data['grades'] == true,
                        textAlign: TextAlign.center,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(hintText: '—'),
                      ),
                    ),
                  ],
                ),
              ),
            if (_data['grades'] == true && students.isNotEmpty) ...[
              const SizedBox(height: 12),
              EnvolButton(
                label: 'Publier les résultats',
                busy: busy,
                onPressed: () => _save(true),
              ),
              TextButton(
                onPressed: busy ? null : () => _save(false),
                child: const Text('Garder sans publier'),
              ),
            ],
          ],
        );
      }),
    ),
  );
}

/// Les mémoires que je peux voir : le mien, ceux que je dirige, ou tous.
class ThesesPage extends StatefulWidget {
  const ThesesPage({super.key, required this.university, required this.campus});
  final University university;
  final Campus campus;

  @override
  State<ThesesPage> createState() => _ThesesPageState();
}

/// Écrire ou changer le sujet : le même formulaire partout.
Future<Map<String, String>?> _subject(
  BuildContext context,
  List<Line> teachers, [
  Line? thesis,
]) => schoolForm(context, 'Sujet du mémoire', [
  SchoolField('title', 'Titre', initial: _t(thesis?['title']), lines: 2),
  SchoolField(
    'about',
    'De quoi parle-t-il ?',
    optional: true,
    lines: 6,
    initial: _t(thesis?['about']),
  ),
  SchoolField(
    'who',
    'Directeur du mémoire',
    optional: true,
    options: {for (final p in teachers) _t(p['id']): _t(p['name'])},
    initial: _t(thesis?['supervisor_id']),
  ),
]);

class _ThesesPageState extends State<ThesesPage>
    with SchoolReads, _Acts<ThesesPage> {
  Line _data = {};
  List<Line> _rows(String key) =>
      List<Line>.from((_data[key] as List?) ?? const []);

  @override
  Future<void> read() async => _data = await widget.university.theses();

  Future<void> _new() async {
    final data = await _subject(context, _rows('teachers'));
    if (data == null) return;
    await run(
      () => widget.university.saveThesis(
        newSchoolId(),
        data['title']!,
        data['about']!,
        data['who']!.isEmpty ? null : data['who'],
      ),
      'Sujet proposé.',
    );
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: _data['student'] == true ? 'Mon mémoire' : 'Mémoires',
    child: state(() {
      final list = _rows('theses');
      final free =
          _data['student'] == true &&
          list.every(
            (t) => t['state'] == 'defended' || t['state'] == 'refused',
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (list.isEmpty)
            SchoolEmpty(
              Icons.history_edu_rounded,
              'Aucun mémoire',
              _data['student'] == true
                  ? 'Propose ton sujet : ton directeur le lira ici.'
                  : 'Les sujets proposés par les étudiants arrivent ici.',
            ),
          for (final t in list)
            GlowRow(
              icon: Icons.history_edu_rounded,
              color: switch (t['state']) {
                'defended' => Nuit.vert,
                'refused' => Nuit.rouge,
                'submitted' => Nuit.orange,
                _ => Nuit.violet,
              },
              title: _t(t['title']),
              subtitle: [
                tr(thesisStates[t['state']] ?? ''),
                if (_data['student'] != true) _t(t['student']),
                if (t['supervisor'] != null) _t(t['supervisor']),
              ].join(' · '),
              onTap: () => go(
                ThesisPage(
                  university: widget.university,
                  campus: widget.campus,
                  id: _t(t['id']),
                  teachers: _rows('teachers'),
                ),
              ),
            ),
          if (free) ...[
            const SizedBox(height: 10),
            EnvolButton(
              label: 'Proposer un sujet',
              busy: busy,
              onPressed: _new,
            ),
          ],
        ],
      );
    }),
  );
}

/// Un mémoire : son état, ses chapitres et les remarques.
class ThesisPage extends StatefulWidget {
  const ThesisPage({
    super.key,
    required this.university,
    required this.campus,
    required this.id,
    this.teachers = const [],
  });
  final University university;
  final Campus campus;
  final String id;
  final List<Line> teachers;

  @override
  State<ThesisPage> createState() => _ThesisPageState();
}

class _ThesisPageState extends State<ThesisPage>
    with SchoolReads, _Acts<ThesisPage> {
  Line _t0 = {};
  final _input = TextEditingController();

  String get _role => _t(_t0['role']);
  String get _state => _t(_t0['state']);

  @override
  Future<void> read() async => _t0 = await widget.university.thesis(widget.id);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _edit() async {
    final data = await _subject(context, widget.teachers, _t0);
    if (data == null) return;
    await run(
      () => widget.university.saveThesis(
        widget.id,
        data['title']!,
        data['about']!,
        data['who']!.isEmpty ? null : data['who'],
      ),
    );
  }

  Future<void> _become(String state) async {
    if (state == 'defended') {
      final data = await schoolForm(context, 'Défense du mémoire', [
        SchoolField(
          'day',
          'Date',
          kind: FieldKind.day,
          initial: isoDay(DateTime.now()),
        ),
        const SchoolField('score', 'Note sur 20', kind: FieldKind.number),
      ]);
      if (data == null) return;
      await run(
        () => widget.university.thesisState(
          widget.id,
          state,
          day: data['day'],
          score: num.tryParse(data['score']!),
        ),
      );
      return;
    }
    await run(() => widget.university.thesisState(widget.id, state));
  }

  Future<void> _send({bool file = false}) => run(() async {
    String? path;
    if (file) {
      final picked = await Campus.pick(const {
        'pdf': 'application/pdf',
        'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      });
      if (picked == null) return;
      path = await widget.campus.upload(
        widget.id,
        picked.name,
        picked.bytes,
        picked.type,
      );
    }
    final text = _input.text.trim();
    if (path == null && text.isEmpty) return;
    try {
      await widget.university.thesisNote(newSchoolId(), widget.id, text, path);
    } catch (_) {
      if (path != null) await widget.campus.discard(path);
      rethrow;
    }
    _input.clear();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const GlowTitle('Mémoire'),
      actions: [
        if (_role == 'chef' ||
            _role == 'student' &&
                const {'proposed', 'refused'}.contains(_state))
          IconButton(
            tooltip: tr('Modifier'),
            onPressed: busy ? null : _edit,
            icon: const Icon(Icons.edit_rounded),
          ),
      ],
    ),
    body: SpaceBody(
      child: state(
        () => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text.user(
              _t(_t0['title']),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            Text.user(
              [
                tr(thesisStates[_state] ?? ''),
                _t(_t0['student']),
                if (_t0['supervisor'] != null)
                  '${tr('dirigé par')} ${_t0['supervisor']}',
                if (_t0['defended_on'] != null) _day(_t0['defended_on']),
                if (_t0['score'] != null) '${points(_t0['score'])} / 20',
              ].join(' · '),
              style: const TextStyle(color: Nuit.soft),
            ),
            if (_t(_t0['about']).isNotEmpty) ...[
              const SizedBox(height: 8),
              Text.user(_t(_t0['about'])),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final (from, who, next, label) in const [
                  ('proposed', 'guide', 'accepted', 'Accepter le sujet'),
                  ('proposed', 'guide', 'refused', 'Demander un autre sujet'),
                  ('accepted', 'student', 'submitted', 'Déposer le mémoire'),
                  ('submitted', 'guide', 'accepted', 'Rendre pour corriger'),
                  ('submitted', 'chef', 'defended', 'Noter la défense'),
                ])
                  if (_state == from &&
                      (_role == who || who == 'guide' && _role == 'chef'))
                    OutlinedButton(
                      onPressed: busy ? null : () => _become(next),
                      child: Text(label),
                    ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _input,
              minLines: 1,
              maxLines: 6,
              maxLength: 5000,
              decoration: InputDecoration(
                hintText: tr('Une remarque ou une question'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: busy ? null : _send,
                  icon: const Icon(Icons.send_rounded),
                  label: const Text('Envoyer'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _send(file: true),
                  icon: const Icon(Icons.attach_file_rounded),
                  label: const Text('Joindre un chapitre (PDF, Word)'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final n in List<Line>.from(_t0['notes'] as List))
              GlowCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.user(
                      '${n['author']} · ${_day(n['created_at'])}',
                      style: const TextStyle(color: Nuit.soft),
                    ),
                    if (_t(n['body']).isNotEmpty) Text.user(_t(n['body'])),
                    if (n['path'] != null)
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => run(
                                () => widget.campus.download(_t(n['path'])),
                              ),
                        icon: const Icon(Icons.download_rounded),
                        label: Text.user(
                          _t(n['path'])
                              .split('/')
                              .last
                              .replaceFirst(RegExp(r'^\d+_'), ''),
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
