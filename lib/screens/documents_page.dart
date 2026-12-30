import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;

import '../services/campus.dart';
import '../services/grades.dart';
import '../services/registry.dart';
import '../services/school_docs_pdf.dart';
import '../services/school_photos.dart';
import '../services/school_plan.dart';
import '../services/university.dart';
import '../services/xlsx.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_choice.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show shownDay;
import 'university_page.dart' show recordPdf;

String _t(Object? value) => value?.toString() ?? '';
String _day(Object? value) {
  final day = DateTime.tryParse(_t(value));
  return day == null ? '' : shownDay(day);
}

/// Les papiers de l'école, prêts à imprimer : cartes, attestations, listes.
class DocumentsPage extends StatefulWidget {
  const DocumentsPage({
    super.key,
    required this.registry,
    required this.grades,
    required this.plan,
    required this.classes,
    required this.year,
    this.terms = const [],
    this.results = true,
    this.photos = const {},
    this.university,
    this.save,
    this.now = DateTime.now,
  });
  final Registry registry;
  final Grades grades;
  final SchoolPlan plan;
  final List<Line> classes, terms;
  final String year;

  /// Voit les places et les moyennes.
  final bool results;
  final Map<String, String> photos;

  /// Pour une université : le relevé des crédits.
  final University? university;

  /// Remplacé dans les essais.
  final Future<void> Function(String name, Uint8List bytes, String type)? save;
  final DateTime Function() now;

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> with SchoolReads {
  late String? _class = widget.classes.firstOrNull?['id']?.toString();
  List<Line> _people = [];
  Line _school = {};
  bool _admin = false, _busy = false;

  String get _name => _t(
    widget.classes.where((c) => _t(c['id']) == _class).firstOrNull?['name'],
  );
  List<Line> get _pupils => [
    for (final p in _people)
      if (p['role'] == 'student' && (p['classes'] as List).contains(_class)) p,
  ];

  @override
  Future<void> read() async {
    final found = await widget.registry.people();
    _people = List<Line>.from(found['people'] as List);
    _admin = found['admin'] == true;
    _school = await widget.registry.identity();
  }

  Future<SchoolHead> _head() async => (
    name: _t(_school['name']),
    motto: _t(_school['motto']),
    address: [
      for (final k in ['address', 'phone', 'email'])
        if (_t(_school[k]).isNotEmpty) _t(_school[k]),
    ].join(' - '),
    approval: _t(_school['approval']),
    logo: await Registry.image(_school['logo_path']),
    // Le cachet ne sort que des mains de la direction.
    stamp: _admin ? await Registry.image(_school['stamp_path']) : null,
  );

  Future<void> _make(Future<(String, Uint8List, String)> Function() job) async {
    setState(() => _busy = true);
    try {
      final (name, bytes, type) = await job();
      final file = name.replaceAll(RegExp(r'[^\w .-]', unicode: true), ' ');
      if (widget.save != null) {
        await widget.save!(file, bytes, type);
      } else {
        await FilePicker.saveFile(fileName: file, bytes: bytes, mimeType: type);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError
                  ? error.message
                  : 'Ce papier n’a pas pu être fait. Réessayez.',
            ),
          ),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  static const _pdf = 'application/pdf';

  void _cards() => _make(() async {
    final cards = <PupilCard>[];
    for (final p in _pupils) {
      Uint8List? photo;
      if (widget.photos[_t(p['id'])] case final path?) {
        try {
          photo = await SchoolPhotos.load(path);
        } catch (_) {
          // Sans photo, la carte garde un cadre vide.
        }
      }
      cards.add((
        name: _t(p['name']),
        number: _t(p['number']),
        klass: _name,
        born: _day(p['born_on']),
        photo: photo,
      ));
    }
    return (
      'cartes $_name.pdf',
      await compute(cardsPdf, (await _head(), widget.year, cards)),
      _pdf,
    );
  });

  void _list() => _make(() async {
    final head = await _head();
    return (
      'liste $_name.pdf',
      await compute(tablePdf, (
        head,
        title: 'Liste de la classe $_name - ${widget.year}',
        note: '',
        columns: ['N°', 'Nom', 'Sexe', 'Né(e) le', 'Matricule', 'Observation'],
        widths: <double>[.5, 3, .7, 1.2, 1.2, 1.8],
        rows: [
          for (final (i, p) in _pupils.indexed)
            [
              '${i + 1}',
              _t(p['name']),
              _t(p['sex']),
              _day(p['born_on']),
              _t(p['number']),
              '',
            ],
        ],
      )),
      _pdf,
    );
  });

  void _excel() => _make(() async {
    final rows = <List<Object?>>[
      [
        'N°',
        'Nom',
        'Sexe',
        'Né(e) le',
        'Matricule',
        'Numéro national',
        'Classe',
        'Compte',
      ],
      for (final (i, p) in _pupils.indexed)
        [
          i + 1,
          _t(p['name']),
          _t(p['sex']),
          _day(p['born_on']),
          _t(p['number']),
          _t(p['national']),
          _name,
          p['account'] == true ? 'Oui' : 'Non',
        ],
    ];
    return ('liste $_name.xlsx', xlsx(_name, rows), xlsxType);
  });

  /// Une période, ou toute l'année : les places et les moyennes.
  Future<(String, List<Line>)?> _ranking() async {
    final data = await schoolForm(context, 'Quelle période ?', [
      SchoolField(
        'term',
        'Période',
        options: {
          for (final t in widget.terms) _t(t['id']): _t(t['name']),
          'year': 'Toute l’année',
        },
        initial: _t(widget.terms.firstOrNull?['id'] ?? 'year'),
      ),
    ]);
    if (data == null) return null;
    final year = data['term'] == 'year';
    final found = year
        ? await widget.plan.yearEnd(_class!)
        : await widget.grades.results(_class!, data['term']!);
    final rows = [
      for (final p in List<Line>.from(found['pupils'] as List))
        if (p['rank'] != null) p,
    ]..sort((a, b) => (a['rank'] as num).compareTo(b['rank'] as num));
    if (rows.isEmpty) throw StateError('Aucune note pour cette période.');
    return (
      year
          ? widget.year
          : _t(
              widget.terms
                  .where((t) => _t(t['id']) == data['term'])
                  .first['name'],
            ),
      rows,
    );
  }

  Future<void> _honours(bool excel) async {
    (String, List<Line>)? found;
    try {
      found = await _ranking();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError ? error.message : campusError(error),
            ),
          ),
        );
      }
      return;
    }
    if (found == null || !mounted) return;
    final (period, rows) = found;
    await _make(() async {
      if (excel) {
        return (
          'palmares $_name.xlsx',
          xlsx('Palmarès $_name', [
            ['Place', 'Nom', 'Total', 'Maximum', '%'],
            for (final p in rows)
              [
                p['rank'],
                _t(p['name']),
                p['total'],
                p['total_max'],
                p['percent'],
              ],
          ]),
          xlsxType,
        );
      }
      return (
        'palmares $_name.pdf',
        await compute(tablePdf, (
          await _head(),
          title: 'Palmarès de la classe $_name - $period',
          note: '',
          columns: ['Place', 'Nom', 'Points', '%'],
          widths: <double>[.7, 3.6, 1.6, 1],
          rows: [
            for (final p in rows)
              [
                _t(p['rank']),
                _t(p['name']),
                '${points(p['total'])} / ${points(p['total_max'])}',
                points(p['percent']),
              ],
          ],
        )),
        _pdf,
      );
    });
  }

  Future<void> _record() async {
    final data = await schoolForm(context, 'Relevé de notes', [
      SchoolField(
        'who',
        'Étudiant',
        options: {for (final p in _pupils) _t(p['id']): _t(p['name'])},
      ),
    ]);
    if (data == null) return;
    await _make(() async {
      final record = await widget.university!.record(data['who']!);
      if ((record['rows'] as List).isEmpty) {
        throw StateError('Aucun résultat publié pour cet étudiant.');
      }
      return (
        'releve ${record['name']}.pdf',
        await recordPdf(widget.registry, record, stamp: _admin),
        _pdf,
      );
    });
  }

  Future<void> _attestation() async {
    final data = await schoolForm(context, 'Attestation', [
      SchoolField(
        'who',
        'Élève',
        options: {for (final p in _pupils) _t(p['id']): _t(p['name'])},
      ),
      const SchoolField(
        'kind',
        'Type',
        options: {
          'in': 'Attestation de fréquentation',
          'enrol': 'Attestation d’inscription',
          'good': 'Attestation de bonne conduite',
        },
        initial: 'in',
      ),
      SchoolField('place', 'Fait à', initial: _t(_school['address'])),
    ]);
    if (data == null) return;
    final p = _pupils.firstWhere((p) => _t(p['id']) == data['who']);
    final girl = p['sex'] == 'F', born = _day(p['born_on']);
    final e = girl
        ? 'e'
        : p['sex'] == 'M'
        ? ''
        : '(e)';
    final who = [
      _t(p['name']),
      if (born.isNotEmpty) 'né$e le $born',
      if (_t(p['number']).isNotEmpty) 'matricule ${p['number']}',
      if (_t(p['national']).isNotEmpty) 'numéro national ${p['national']}',
    ].join(', ');
    final what = switch (data['kind']) {
      'enrol' =>
        'est inscrit$e en classe de $_name pour l’année scolaire ${widget.year}.',
      'good' =>
        'fréquente la classe de $_name pendant l’année scolaire ${widget.year} et y fait preuve d’une bonne conduite.',
      _ =>
        'fréquente régulièrement la classe de $_name pendant l’année scolaire ${widget.year}.',
    };
    await _make(
      () async => (
        'attestation ${p['name']}.pdf',
        await compute(attestationPdf, (
          await _head(),
          title: switch (data['kind']) {
            'enrol' => 'Attestation d’inscription',
            'good' => 'Attestation de bonne conduite',
            _ => 'Attestation de fréquentation',
          },
          body:
              'La direction de ${_school['name']} atteste que $who, $what\n\nLa présente attestation est délivrée à la demande de la famille, pour servir et valoir ce que de droit.',
          made: 'Fait à ${data['place']}, le ${shownDay(widget.now())}',
        )),
        _pdf,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Documents')),
    body: SpaceBody(
      child: state(() {
        if (_class == null) {
          return const SchoolEmpty(
            Icons.folder_rounded,
            'Aucune classe',
            'Créez d’abord les classes de cette année.',
          );
        }
        final count = _pupils.length;
        final ready = count > 0 && !_busy;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SchoolChoice(
              label: 'Classe',
              rows: widget.classes,
              value: _class,
              onChanged: (v) => setState(() => _class = v),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _busy
                  ? const LinearProgressIndicator()
                  : Text(
                      '$count élève(s) dans cette classe',
                      style: const TextStyle(color: Nuit.soft),
                    ),
            ),
            for (final (icon, color, title, text, act) in [
              (
                Icons.badge_rounded,
                Nuit.bleu,
                'Cartes d’élève',
                'Photo, matricule et code à scanner, à découper',
                _cards,
              ),
              (
                Icons.verified_rounded,
                Nuit.vert,
                'Attestation',
                _admin
                    ? 'Fréquentation, inscription, conduite, avec le cachet'
                    : 'Fréquentation, inscription, conduite, à signer',
                _attestation,
              ),
              (
                Icons.format_list_numbered_rounded,
                Nuit.violet,
                'Liste de la classe',
                'PDF à imprimer',
                _list,
              ),
              (
                Icons.table_view_rounded,
                Nuit.vert,
                'Liste dans Excel',
                'Pour trier et compléter',
                _excel,
              ),
              if (widget.university != null)
                (
                  Icons.workspace_premium_rounded,
                  Nuit.bleu,
                  'Relevé de notes',
                  'Cours, crédits validés et moyenne',
                  _record,
                ),
              if (widget.results) ...[
                (
                  Icons.emoji_events_rounded,
                  Nuit.orange,
                  'Palmarès',
                  'Les places de la classe, en PDF',
                  () => _honours(false),
                ),
                (
                  Icons.table_chart_rounded,
                  Nuit.vert,
                  'Palmarès dans Excel',
                  'Points, maximum et pourcentage',
                  () => _honours(true),
                ),
              ],
            ])
              GlowRow(
                icon: icon,
                color: color,
                title: title,
                subtitle: text,
                onTap: ready ? act : null,
              ),
            const SizedBox(height: 8),
            Text(
              _t(_school['logo_path']).isEmpty
                  ? 'Ajoutez le logo et le cachet dans « Identité de l’école » : ils apparaîtront sur chaque papier.'
                  : 'Le palmarès montre les notes de tous : réfléchissez avant de l’afficher.',
              style: const TextStyle(color: Nuit.soft),
            ),
          ],
        );
      }),
    ),
  );
}
