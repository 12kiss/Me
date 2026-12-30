import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../services/access_pdf.dart';
import '../services/every_row.dart';
import '../services/campus.dart';
import '../services/registry.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show shownDay;

String _t(Object? value) => value?.toString() ?? '';

const _sexes = {'M': 'Garçon', 'F': 'Fille'};

/// Le registre : les élèves d'un côté, le personnel de l'autre.
class PeoplePage extends StatefulWidget {
  const PeoplePage({
    super.key,
    required this.registry,
    required this.school,
    this.onFollow,
  });
  final Registry registry;
  final String school;

  /// Ouvre le suivi d'un élève : présences, notes et discipline.
  final void Function(String student, String klass)? onFollow;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> with SchoolReads {
  Line _data = {};
  List<Line> _classes = [];
  String _part = 'student', _class = '', _query = '';

  bool get _manage => _data['manage'] == true;
  bool get _admin => _data['admin'] == true;
  List<Line> get _people =>
      List<Line>.from((_data['people'] as List?) ?? const []);
  Map<String, String> get _names => {
    for (final c in _classes) _t(c['id']): _t(c['name']),
  };

  /// Où l'on inscrit : l'année en cours, ou toutes si aucune ne court.
  Map<String, String> get _open {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final now = {
      for (final c in _classes)
        if (c['school_years'] case final Map year)
          if ('${year['starts_on']}'.compareTo(today) <= 0 &&
              '${year['ends_on']}'.compareTo(today) >= 0)
            _t(c['id']): _t(c['name']),
    };
    return now.isEmpty ? _names : now;
  }

  @override
  Future<void> read() async {
    _data = await widget.registry.people();
    _classes = await widget.registry.classes();
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<bool> _do(Future<void> Function() action, [String? done]) async {
    try {
      await action();
      await load();
      if (mounted && done != null) _say(done);
      return true;
    } catch (error) {
      if (mounted) _say(registryError(error));
      return false;
    }
  }

  List<Line> get _shown => [
    for (final p in _people)
      if (switch (_part) {
            'student' =>
              p['role'] == 'student' &&
                  (_class.isEmpty ||
                      (_class == '-'
                          ? (p['classes'] as List).isEmpty
                          : (p['classes'] as List).contains(_class))),
            'former' => p['role'] == 'former',
            _ => staffRoles.contains(p['role']),
          } &&
          '${p['name']} ${p['number'] ?? ''} ${p['national'] ?? ''}'
              .toLowerCase()
              .contains(_query.toLowerCase()))
        p,
  ];

  List<SchoolField> _pupilFields([Line? p]) => [
    SchoolField('name', 'Nom, postnom et prénom', initial: _t(p?['name'])),
    SchoolField(
      'number',
      p == null ? 'Matricule (vide = automatique)' : 'Matricule',
      initial: _t(p?['number']),
      optional: true,
    ),
    // À l'inscription, l'élève n'a souvent pas encore ce numéro.
    if (p != null)
      SchoolField(
        'national',
        'Numéro national (SERNIE)',
        initial: _t(p['national']),
        optional: true,
      ),
    SchoolField(
      'sex',
      'Sexe',
      options: _sexes,
      initial: _t(p?['sex']),
      optional: true,
    ),
    SchoolField(
      'born',
      'Date de naissance',
      kind: FieldKind.day,
      initial: _t(p?['born_on']),
      optional: true,
    ),
  ];

  SchoolField _classField([String initial = '']) => SchoolField(
    'class',
    'Classe',
    options: _open,
    initial: initial == '-' ? '' : initial,
  );

  Future<void> _add() async {
    final data = await schoolForm(context, 'Inscrire un élève', [
      ..._pupilFields(),
      _classField(_class),
    ]);
    if (data == null) return;
    await _do(() async {
      final done = await widget.registry.add(data['class']!, [
        {
          'name': data['name'],
          'number': data['number'],
          'sex': data['sex'],
          'born_on': data['born'],
        },
      ]);
      if (done['added'] == 0) {
        throw Exception('pupil_exists');
      }
    }, 'Élève inscrit.');
  }

  Future<void> _import() async {
    final data = await schoolForm(context, 'Coller une liste', [
      _classField(_class),
      const SchoolField('list', 'Nom ; M ou F ; date ; matricule', lines: 10),
    ]);
    if (data == null || !mounted) return;
    final list = readPupils(data['list']!);
    if (list.wrong.isNotEmpty || list.rows.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Lignes à corriger'),
          content: SingleChildScrollView(
            child: Text.user(list.wrong.take(12).join('\n')),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('J’ai compris'),
            ),
          ],
        ),
      );
      return;
    }
    if (!await sure(
      'Inscrire ${list.rows.length} élève(s) ?',
      'Dans la classe : ${_names[data['class']]}. Un nom déjà présent dans la classe est ignoré.',
      'Inscrire',
    )) {
      return;
    }
    Line? done;
    if (await _do(
          () async =>
              done = await widget.registry.addAll(data['class']!, list.rows),
        ) &&
        mounted) {
      final again = (done!['already'] as List).length;
      _say(
        again == 0
            ? '${done!['added']} élève(s) inscrit(s).'
            : '${done!['added']} élève(s) inscrit(s), $again déjà là.',
      );
    }
  }

  Future<void> _printCodes() async {
    final users = [for (final p in _shown) _t(p['id'])];
    if (users.isEmpty) return;
    await _do(() async {
      final codes = [
        for (final some in packs(users, 300))
          ...await widget.registry.codes(some),
      ];
      final bytes = await compute(accessPdf, (
        widget.school,
        [
          for (final c in codes)
            (
              name: _t(c['name']),
              number: _t(c['number']),
              klass: _names[_class] ?? '',
              pupil: shownCode(c['pupil']),
              parent: shownCode(c['parent']),
            ),
        ],
      ));
      await FilePicker.saveFile(
        fileName: 'codes-COLOMBE.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
      );
    });
  }

  Future<void> _codes(Line p) async {
    List<Line> found = [];
    if (!await _do(
          () async => found = await widget.registry.codes([_t(p['id'])]),
        ) ||
        !mounted ||
        found.isEmpty) {
      return;
    }
    final c = found.first;
    Widget line(String who, String code) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(who),
      subtitle: SelectableText(
        shownCode(code),
        style: const TextStyle(
          fontSize: 21,
          letterSpacing: 2,
          fontWeight: FontWeight.w800,
          color: Nuit.fort,
        ),
      ),
      trailing: IconButton(
        tooltip: tr('Copier'),
        icon: const Icon(Icons.copy_rounded),
        onPressed: () {
          Clipboard.setData(ClipboardData(text: shownCode(code)));
          _say('Code copié.');
        },
      ),
    );
    final renew = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text.user(_t(p['name'])),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (c['pupil'] != null) line('Pour l’élève', _t(c['pupil'])),
            line('Pour ses parents', _t(c['parent'])),
            const SizedBox(height: 8),
            const Text(
              'Dans COLOMBE : École, puis « J’ai un code ». Donnez-le seulement à la famille.',
              style: TextStyle(color: Nuit.soft),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Changer les codes'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
    if (renew == true && mounted) {
      await _do(
        () => widget.registry.codes([_t(p['id'])], renew: true),
        'Les anciens codes ne marchent plus.',
      );
      if (mounted) await _codes(p);
    }
  }

  Future<void> _move(Line p) async {
    final now = List<String>.from(p['classes'] as List);
    final data = await schoolForm(context, 'Changer de classe', [
      if (now.isNotEmpty)
        SchoolField(
          'from',
          'Quitte',
          options: {for (final c in now) c: _names[c] ?? ''},
          initial: now.first,
          optional: true,
        ),
      SchoolField(
        'to',
        'Entre en',
        options: {
          for (final c in _open.entries)
            if (!now.contains(c.key)) c.key: c.value,
        },
        optional: now.isNotEmpty,
      ),
    ]);
    if (data == null) return;
    final from = data['from'] ?? '', to = data['to'] ?? '';
    if (from.isEmpty && to.isEmpty) return;
    await _do(
      () => widget.registry.move(
        _t(p['id']),
        from.isEmpty ? null : from,
        to.isEmpty ? null : to,
      ),
      'Classe mise à jour.',
    );
  }

  Future<void> _leave(Line p) async {
    final data = await schoolForm(context, 'Départ de l’école', const [
      SchoolField('why', 'Raison (facultatif)', optional: true, lines: 2),
    ]);
    if (data == null || !mounted) return;
    if (!await sure(
      'Fermer l’accès de ${p['name']} ?',
      'Ses notes, ses présences et ses paiements restent dans l’école.',
      'Fermer l’accès',
    )) {
      return;
    }
    await _do(
      () => widget.registry.leave(_t(p['id']), data['why']!),
      'Accès fermé.',
    );
  }

  Future<void> _role(Line p) async {
    final data = await schoolForm(context, 'Rôle de ${p['name']}', [
      SchoolField(
        'role',
        'Rôle',
        options: {for (final r in staffRoles) r: memberRoles[r]!},
        initial: _t(p['role']),
      ),
    ]);
    if (data == null || data['role'] == p['role'] || !mounted) return;
    if (!await sure(
      'Changer ce rôle ?',
      'Ses classes et ses permissions particulières seront remises à zéro.',
      'Changer',
    )) {
      return;
    }
    await _do(
      () => widget.registry.setRole(_t(p['id']), data['role']!),
      'Rôle changé.',
    );
  }

  Future<void> _show(Line p) async {
    final pupil = p['role'] == 'student', former = p['role'] == 'former';
    final classes = List<String>.from(p['classes'] as List);
    final born = DateTime.tryParse(_t(p['born_on']));
    final actions = <(IconData, String, VoidCallback)>[
      if (pupil && classes.isNotEmpty && widget.onFollow != null)
        (
          Icons.insights_rounded,
          'Présences, notes et discipline',
          () => widget.onFollow!(_t(p['id']), classes.first),
        ),
      if (pupil && _manage) ...[
        (
          Icons.edit_rounded,
          'Modifier sa fiche',
          () async {
            final data = await schoolForm(
              context,
              'Fiche de l’élève',
              _pupilFields(p),
            );
            if (data != null) {
              await _do(
                () => widget.registry.save(_t(p['id']), data),
                'Fiche enregistrée.',
              );
            }
          },
        ),
        (Icons.swap_horiz_rounded, 'Changer de classe', () => _move(p)),
        (Icons.key_rounded, 'Codes d’accès', () => _codes(p)),
        (Icons.logout_rounded, 'Il quitte l’école', () => _leave(p)),
      ],
      if (former && _manage && p['left_role'] == 'student')
        (Icons.login_rounded, 'Il revient', () => _move(p)),
      if (!pupil && !former && _admin) ...[
        (Icons.badge_rounded, 'Changer son rôle', () => _role(p)),
        (Icons.logout_rounded, 'Il quitte l’école', () => _leave(p)),
      ],
    ];
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text.user(
                _t(p['name']),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  tr(memberRoles[former ? p['left_role'] : p['role']] ?? ''),
                  if (_t(p['number']).isNotEmpty) _t(p['number']),
                  if (_t(p['national']).isNotEmpty) 'N° ${p['national']}',
                  if (_sexes[p['sex']] case final s?) tr(s),
                  if (born != null) shownDay(born),
                  for (final c in classes) _names[c] ?? '',
                ].join(' · '),
                style: const TextStyle(color: Nuit.soft),
              ),
              if (pupil)
                Text(
                  p['account'] == true
                      ? 'Il a un compte COLOMBE.'
                      : 'Pas encore de compte : l’école suit tout pour lui.',
                  style: const TextStyle(color: Nuit.soft),
                ),
              if (former && _t(p['left_reason']).isNotEmpty)
                Text.user(_t(p['left_reason'])),
              const SizedBox(height: 10),
              for (final (icon, label, act) in actions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon, color: Nuit.aqua),
                  title: Text(label),
                  onTap: () {
                    Navigator.pop(context);
                    act();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const GlowTitle('Élèves et personnel'),
      actions: [
        if (_manage && _part == 'student')
          IconButton(
            tooltip: tr('Imprimer les codes de la liste'),
            onPressed: _printCodes,
            icon: const Icon(Icons.print_rounded),
          ),
      ],
    ),
    body: SpaceBody(
      child: state(() {
        final shown = _shown;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (key, label) in [
                    ('student', 'Élèves'),
                    ('staff', 'Personnel'),
                    if (_manage) ('former', 'Partis'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: _part == key,
                        onSelected: (_) => setState(() => _part = key),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (_part == 'student') ...[
              if (_manage && _classes.isNotEmpty) ...[
                EnvolButton(label: 'Inscrire un élève', onPressed: _add),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _import,
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: const Text('Coller une liste'),
                ),
                const SizedBox(height: 12),
              ],
              DropdownButtonFormField<String>(
                initialValue: _class,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Classe')),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Toute l’école'),
                  ),
                  for (final c in _open.entries)
                    DropdownMenuItem(value: c.key, child: Text.user(c.value)),
                  const DropdownMenuItem(
                    value: '-',
                    child: Text('Sans classe'),
                  ),
                ],
                onChanged: (v) => setState(() => _class = v ?? ''),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              decoration: InputDecoration(
                hintText: tr('Nom ou matricule'),
                prefixIcon: const Icon(Icons.search_rounded),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '${shown.length} personne(s)',
                style: const TextStyle(color: Nuit.soft),
              ),
            ),
            if (shown.isEmpty)
              SchoolEmpty(
                Icons.groups_rounded,
                'Personne ici',
                _part == 'student' && _manage
                    ? 'Inscrivez un élève, même s’il n’a pas de téléphone.'
                    : 'Changez la recherche ou la classe.',
              ),
            for (final p in shown.take(200))
              GlowRow(
                icon: switch (p['role']) {
                  'student' => Icons.school_rounded,
                  'former' => Icons.logout_rounded,
                  'cashier' => Icons.payments_rounded,
                  'admin' => Icons.workspace_premium_rounded,
                  _ => Icons.co_present_rounded,
                },
                color: Nuit.of(_t(p['name'])),
                title: _t(p['name']),
                subtitle: [
                  if (p['role'] != 'student')
                    tr(
                      memberRoles[p['role'] == 'former'
                              ? p['left_role']
                              : p['role']] ??
                          '',
                    ),
                  if (_t(p['number']).isNotEmpty) _t(p['number']),
                  for (final c in p['classes'] as List) _names[c] ?? '',
                  if (p['account'] != true) tr('sans compte'),
                ].join(' · '),
                onTap: () => _show(p),
              ),
            if (shown.length > 200)
              const Text('Cherchez un nom pour voir les autres.'),
          ],
        );
      }),
    ),
  );
}

/// « J'ai un code » : l'élève prend sa fiche, le parent suit son enfant.
Future<bool> askSchoolCode(BuildContext context) async {
  final data = await schoolForm(context, 'J’ai un code de l’école', const [
    SchoolField('code', 'Code (ex. ABCDE-FGHJK)'),
    SchoolField(
      'relation',
      'Je suis',
      options: {
        'student': 'L’élève',
        'mother': 'Sa mère',
        'father': 'Son père',
        'guardian': 'Son tuteur ou sa tutrice',
      },
      initial: 'student',
    ),
  ]);
  if (data == null) return false;
  try {
    final me = data['relation'] == 'student';
    final found = await Registry.useCode(
      data['code']!,
      me ? 'guardian' : data['relation']!,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            found['kind'] == 'pupil'
                ? 'Bienvenue à ${found['school_name']}, ${found['name']} !'
                : 'Vous suivez maintenant ${found['name']}.',
          ),
        ),
      );
    }
    return true;
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(registryError(error))));
    }
    return false;
  }
}
