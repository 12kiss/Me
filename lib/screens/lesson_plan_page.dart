import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../config/supabase_config.dart';
import '../services/campus.dart';
import '../services/lesson_plan_pdf.dart';
import '../services/workshop.dart';
import '../utils/ui_helpers.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show newSchoolId;

String _t(Object? value) => value?.toString() ?? '';

/// Les fiches de préparation : COLOMBE IA propose, l'enseignant corrige et imprime.
class LessonPlansPage extends StatefulWidget {
  const LessonPlansPage({
    super.key,
    this.school = '',
    this.workshop = const Workshop(),
    this.user,
  });
  final String school;
  final Workshop workshop;
  final String? user;

  @override
  State<LessonPlansPage> createState() => _LessonPlansPageState();
}

class _LessonPlansPageState extends State<LessonPlansPage> {
  static const _shelf = WorkshopShelf('fiches');
  late final String _user = widget.user ?? supabase.auth.currentUser?.id ?? '';
  List<Line> _plans = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final plans = await _shelf.all(_user);
    if (mounted) setState(() => _plans = plans);
  }

  Future<void> _new() async {
    final data = await schoolForm(context, 'Nouvelle fiche de leçon', const [
      SchoolField('subject', 'Matière'),
      SchoolField('topic', 'Sujet de la leçon'),
      SchoolField('level', 'Classe ou niveau'),
      SchoolField(
        'minutes',
        'Durée en minutes',
        kind: FieldKind.number,
        initial: '45',
      ),
    ]);
    if (data == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final made = await widget.workshop.make('fiche', {
        ...data,
        'minutes': num.tryParse(data['minutes']!)?.round() ?? 45,
      });
      final plan = {
        ...made,
        'id': newSchoolId(),
        'subject': data['subject'],
        'level': data['level'],
        'minutes': data['minutes'],
        'reference': '',
      };
      await _shelf.keep(_user, plan);
      await _read();
      if (mounted) await _open(plan);
    } catch (error) {
      if (mounted) showMsg(context, workshopError(error), isError: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _open(Line plan) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LessonPlanPage(
          plan: plan,
          school: widget.school,
          onKeep: (p) => _shelf.keep(_user, p),
          onDrop: () => _shelf.drop(_user, plan['id']),
        ),
      ),
    );
    await _read();
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Fiches de leçon',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'COLOMBE IA prépare une fiche complète. Relisez-la, corrigez-la et ajoutez la référence du programme.',
          style: TextStyle(color: Nuit.soft),
        ),
        const SizedBox(height: 14),
        EnvolButton(
          label: _busy ? 'Préparation…' : 'Nouvelle fiche',
          busy: _busy,
          onPressed: _new,
        ),
        const SizedBox(height: 14),
        if (_plans.isEmpty)
          const SchoolEmpty(
            Icons.menu_book_rounded,
            'Aucune fiche',
            'Vos fiches restent sur cet appareil, même sans Internet.',
          ),
        for (final (i, p) in _plans.indexed)
          GlowRow(
            icon: Icons.menu_book_rounded,
            color: Nuit.at(i),
            title: _t(p['title']),
            subtitle: '${p['subject']} · ${p['level']} · ${p['minutes']} min',
            onTap: () => _open(p),
          ),
      ],
    ),
  );
}

class LessonPlanPage extends StatefulWidget {
  const LessonPlanPage({
    super.key,
    required this.plan,
    required this.onKeep,
    required this.onDrop,
    this.school = '',
  });
  final Line plan;
  final String school;
  final Future<void> Function(Line plan) onKeep;
  final Future<void> Function() onDrop;

  @override
  State<LessonPlanPage> createState() => _LessonPlanPageState();
}

class _LessonPlanPageState extends State<LessonPlanPage> {
  late final Line _plan = {...widget.plan};
  List<Line> get _steps => [
    for (final s in _plan['steps'] as List) Line.from(s as Map),
  ];

  Future<void> _change(String title, List<SchoolField> fields, int? at) async {
    final data = await schoolForm(context, title, fields);
    if (data == null) return;
    setState(() {
      if (at == null) {
        _plan.addAll(data);
      } else {
        final steps = _steps;
        steps[at] = {...steps[at], ...data};
        _plan['steps'] = steps;
      }
    });
    await widget.onKeep(_plan);
  }

  void _head() => _change('La fiche', [
    SchoolField('title', 'Titre', initial: _t(_plan['title'])),
    SchoolField(
      'reference',
      'Référence du programme ou du manuel',
      initial: _t(_plan['reference']),
      optional: true,
    ),
    SchoolField(
      'objective',
      'Objectif',
      initial: _t(_plan['objective']),
      lines: 4,
    ),
    SchoolField(
      'material',
      'Matériel',
      initial: _t(_plan['material']),
      optional: true,
      lines: 3,
    ),
    SchoolField(
      'homework',
      'Travail à domicile',
      initial: _t(_plan['homework']),
      optional: true,
      lines: 4,
    ),
  ], null);

  void _step(int i) => _change(_t(_steps[i]['name']), [
    SchoolField(
      'minutes',
      'Durée en minutes',
      kind: FieldKind.number,
      initial: _t(_steps[i]['minutes']),
    ),
    for (final (key, label) in const [
      ('teacher', 'L’enseignant'),
      ('pupils', 'Les élèves'),
      ('board', 'Au tableau'),
    ])
      SchoolField(
        key,
        label,
        initial: _t(_steps[i][key]),
        optional: true,
        lines: 6,
      ),
  ], i);

  Future<void> _print() async {
    try {
      final bytes = await compute(lessonPlanPdf, (widget.school, _plan));
      await FilePicker.saveFile(
        fileName:
            'fiche ${_t(_plan['title']).replaceAll(RegExp(r'[^\w .-]', unicode: true), ' ')}.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
      );
    } catch (_) {
      if (mounted) showMsg(context, 'Export PDF impossible.', isError: true);
    }
  }

  Future<void> _drop() async {
    await widget.onDrop();
    if (mounted) Navigator.pop(context);
  }

  Widget _part(String label, Object? text) => _t(text).isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: Nuit.soft, fontSize: 13),
              ),
              Text.user(_t(text)),
            ],
          ),
        );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const GlowTitle('Fiche de leçon'),
      actions: [
        IconButton(
          tooltip: tr('Imprimer'),
          onPressed: _print,
          icon: const Icon(Icons.print_rounded),
        ),
        IconButton(
          tooltip: tr('Supprimer'),
          onPressed: _drop,
          icon: const Icon(Icons.delete_outline_rounded),
        ),
      ],
    ),
    body: SpaceBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Touchez une partie pour la corriger. COLOMBE IA peut se tromper.',
            style: TextStyle(color: Nuit.soft),
          ),
          const SizedBox(height: 10),
          GlowCard(
            padding: const EdgeInsets.all(16),
            onTap: _head,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text.user(
                  _t(_plan['title']),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text.user(
                  '${_plan['subject']} · ${_plan['level']}',
                  style: const TextStyle(color: Nuit.soft),
                ),
                _part('Objectif', _plan['objective']),
                _part('Matériel', _plan['material']),
                _part('Référence', _plan['reference']),
                _part('Travail à domicile', _plan['homework']),
              ],
            ),
          ),
          for (final (i, s) in _steps.indexed)
            GlowCard(
              padding: const EdgeInsets.all(16),
              onTap: () => _step(i),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text.user(
                    '${i + 1}. ${s['name']} · ${s['minutes']} min',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  _part('L’enseignant', s['teacher']),
                  _part('Les élèves', s['pupils']),
                  _part('Au tableau', s['board']),
                ],
              ),
            ),
          const SizedBox(height: 14),
          EnvolButton(label: 'Imprimer la fiche', onPressed: _print),
        ],
      ),
    ),
  );
}
