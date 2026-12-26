import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../widgets/colombe_avatar.dart';
import '../widgets/nuit.dart';
import '../widgets/school_orbit.dart';

typedef WizardRow = Map<String, dynamic>;

const schoolLevels = {
  'nursery': 'Maternelle',
  'primary': 'Primaire',
  'secondary': 'Secondaire',
  'university': 'Université',
};

/// Classes proposées. La direction garde, retire ou ajoute ce qu'elle veut.
List<String> suggestedClasses(String level, String country) => switch (level) {
  'nursery' => const ['1re maternelle', '2e maternelle', '3e maternelle'],
  'primary' => const [
    '1re primaire',
    '2e primaire',
    '3e primaire',
    '4e primaire',
    '5e primaire',
    '6e primaire',
  ],
  'secondary' when country == 'CD' => const [
    '7e éducation de base',
    '8e éducation de base',
    '1re humanités',
    '2e humanités',
    '3e humanités',
    '4e humanités',
  ],
  'secondary' => const [
    '1re secondaire',
    '2e secondaire',
    '3e secondaire',
    '4e secondaire',
    '5e secondaire',
    '6e secondaire',
  ],
  'university' => const [
    'Licence 1',
    'Licence 2',
    'Licence 3',
    'Master 1',
    'Master 2',
  ],
  _ => const [],
};

List<String> suggestedSubjects(String level) => switch (level) {
  'nursery' => const ['Langage', 'Éveil', 'Dessin et chant'],
  'primary' => const [
    'Français',
    'Mathématiques',
    'Sciences',
    'Histoire',
    'Géographie',
    'Éducation civique et morale',
    'Éducation physique',
  ],
  'secondary' => const [
    'Français',
    'Mathématiques',
    'Anglais',
    'Physique',
    'Chimie',
    'Biologie',
    'Histoire',
    'Géographie',
    'Informatique',
    'Éducation civique et morale',
    'Éducation physique',
  ],
  'university' => const ['Tronc commun', 'Méthodologie', 'Anglais'],
  _ => const [],
};

const _zones = {
  'CG': 'Africa/Brazzaville',
  'BI': 'Africa/Bujumbura',
  'RW': 'Africa/Kigali',
  'AO': 'Africa/Luanda',
  'CM': 'Africa/Douala',
  'CI': 'Africa/Abidjan',
  'SN': 'Africa/Dakar',
  'KE': 'Africa/Nairobi',
  'UG': 'Africa/Kampala',
  'TZ': 'Africa/Dar_es_Salaam',
  'ZM': 'Africa/Lusaka',
  'ZA': 'Africa/Johannesburg',
  'GA': 'Africa/Libreville',
  'CF': 'Africa/Bangui',
  'BE': 'Europe/Brussels',
  'FR': 'Europe/Paris',
  'NL': 'Europe/Amsterdam',
};

String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String shownDay(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Partage l'année en périodes qui se suivent, sans trou ni chevauchement.
List<({String name, DateTime start, DateTime end})> splitYear(
  DateTime start,
  DateTime end,
  int count,
) {
  final days = DateTime.utc(
    end.year,
    end.month,
    end.day,
  ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
  DateTime at(int offset) =>
      DateTime(start.year, start.month, start.day + offset);
  return [
    for (var i = 0; i < count; i++)
      (
        name: '${count == 2 ? 'Semestre' : 'Trimestre'} ${i + 1}',
        start: at(i == 0 ? 0 : (days + 1) * i ~/ count),
        end: at((days + 1) * (i + 1) ~/ count - 1),
      ),
  ];
}

String newSchoolId() {
  final random = Random.secure();
  final b = List<int>.generate(16, (_) => random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

String schoolSetupError(Object error) {
  final text = error.toString();
  for (final entry in const {
    'school_exists': 'Une école porte déjà ce nom dans ce pays.',
    'school_invalid': 'Vérifiez le nom, le pays et le niveau de l’école.',
    'director_invalid':
        'Ce compte ne peut pas diriger l’école. Choisissez une autre personne.',
    'year_invalid': 'Vérifiez les dates de l’année scolaire.',
    'terms_invalid': 'Vérifiez les dates des périodes.',
    'classes_invalid': 'Gardez au moins une classe et une matière.',
    'Forbidden':
        'La double vérification a expiré ou ce compte n’a pas ce droit.',
  }.entries) {
    if (text.contains(entry.key)) return entry.value;
  }
  return 'Création impossible. Vérifiez la connexion et réessayez : aucun doublon ne sera créé.';
}

/// Créer une école : l'école, le directeur, puis les classes.
class SchoolWizardPage extends StatefulWidget {
  const SchoolWizardPage({
    super.key,
    required this.countries,
    required this.me,
    required this.find,
    required this.create,
    this.today,
  });
  final List<WizardRow> countries;
  final WizardRow me;
  final Future<List<WizardRow>> Function(String query) find;
  final Future<void> Function(WizardRow params) create;
  final DateTime? today;

  @override
  State<SchoolWizardPage> createState() => _SchoolWizardPageState();
}

class _SchoolWizardPageState extends State<SchoolWizardPage> {
  final _id = newSchoolId();
  final _name = TextEditingController(), _address = TextEditingController();
  final _search = TextEditingController();
  final _class = TextEditingController(), _subject = TextEditingController();
  final _scroll = ScrollController();
  int _step = 0;
  String? _country;
  String _congo = 'Africa/Kinshasa';
  final _levels = <String>{};
  WizardRow? _director;
  List<WizardRow> _people = [];
  Timer? _delay;
  int _searchId = 0;
  bool _searching = false, _busy = false, _done = false;
  String? _error;
  late DateTime _start, _end;
  int _periods = 3, _trial = 90;
  final _classes = <String, bool>{}, _subjects = <String, bool>{};
  String _prepared = '';

  @override
  void initState() {
    super.initState();
    final today = widget.today ?? DateTime.now();
    final year = today.month >= 7 ? today.year : today.year - 1;
    _start = DateTime(year, 9, 1);
    _end = DateTime(year + 1, 7, 2);
    if (widget.countries.any((c) => c['code'] == 'CD')) _country = 'CD';
    _director = widget.me;
  }

  @override
  void dispose() {
    _delay?.cancel();
    for (final c in [_name, _address, _search, _class, _subject]) {
      c.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  String get _zone => _country == 'CD' ? _congo : _zones[_country] ?? 'UTC';
  String get _yearName => _start.year == _end.year
      ? '${_start.year}'
      : '${_start.year}-${_end.year}';

  void _prepare() {
    final key = '$_country ${(_levels.toList()..sort()).join()}';
    if (key == _prepared) return;
    _prepared = key;
    _classes.clear();
    _subjects.clear();
    for (final level in schoolLevels.keys.where(_levels.contains)) {
      for (final c in suggestedClasses(level, _country ?? '')) {
        _classes[c] = true;
      }
      for (final s in suggestedSubjects(level)) {
        _subjects[s] = true;
      }
    }
  }

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _next() {
    String? error;
    if (_step == 0) {
      if (_name.text.trim().length < 2) {
        error = 'Écrivez le nom officiel de l’école.';
      } else if (_country == null) {
        error = 'Choisissez un pays.';
      } else if (_levels.isEmpty) {
        error = 'Choisissez au moins un niveau.';
      }
    } else if (_step == 1 && _director == null) {
      error = 'Choisissez le directeur.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (_step == 1) _prepare();
    _go(_step + 1);
  }

  void _searchChanged(String value) {
    _delay?.cancel();
    final search = ++_searchId;
    if (value.trim().length < 2) {
      setState(() {
        _people = [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _delay = Timer(const Duration(milliseconds: 350), () async {
      try {
        final people = await widget.find(value.trim());
        if (!mounted || search != _searchId) return;
        setState(() {
          _people = people;
          _searching = false;
          _error = null;
        });
      } catch (_) {
        if (!mounted || search != _searchId) return;
        setState(() {
          _searching = false;
          _error = 'Recherche impossible. Vérifiez la connexion.';
        });
      }
    });
  }

  Future<void> _pick(bool start) async {
    final initial = start ? _start : _end;
    final day = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(initial.year - 2),
      lastDate: DateTime(initial.year + 3),
    );
    if (day == null || !mounted) return;
    setState(() => start ? _start = day : _end = day);
  }

  void _add(TextEditingController input, Map<String, bool> list) {
    final value = input.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (value.isEmpty) return;
    final known = list.keys
        .where((k) => k.toLowerCase() == value.toLowerCase())
        .firstOrNull;
    setState(() => list[known ?? value] = true);
    input.clear();
  }

  Future<void> _create() async {
    final classes = [
      for (final e in _classes.entries)
        if (e.value) e.key,
    ];
    final subjects = [
      for (final e in _subjects.entries)
        if (e.value) e.key,
    ];
    final length = _end.difference(_start).inDays;
    if (classes.isEmpty || subjects.isEmpty || length < 30 || length > 550) {
      setState(
        () => _error = classes.isEmpty || subjects.isEmpty
            ? 'Gardez au moins une classe et une matière.'
            : 'Vérifiez les dates de l’année scolaire.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.create({
        'p_id': _id,
        'p_country': _country,
        'p_name': _name.text.trim(),
        'p_address': _address.text.trim(),
        'p_timezone': _zone,
        'p_levels': [..._levels],
        'p_admin': _director!['id'],
        'p_year': _yearName,
        'p_starts': isoDay(_start),
        'p_ends': isoDay(_end),
        'p_terms': [
          for (final t in splitYear(_start, _end, _periods))
            {
              'name': t.name,
              'starts_on': isoDay(t.start),
              'ends_on': isoDay(t.end),
            },
        ],
        'p_classes': classes,
        'p_subjects': subjects,
        'p_trial_days': _trial,
      });
      if (mounted) setState(() => _done = true);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (mounted) setState(() => _error = schoolSetupError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: GlowTitle(text, size: 19),
  );

  List<Widget> _school() => [
    TextField(
      controller: _name,
      textCapitalization: TextCapitalization.words,
      maxLength: 180,
      decoration: const InputDecoration(
        labelText: 'Nom officiel',
        counterText: '',
      ),
    ),
    const SizedBox(height: 12),
    DropdownButtonFormField<String>(
      initialValue: _country,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Pays'),
      items: [
        for (final c in widget.countries)
          DropdownMenuItem(
            value: c['code'].toString(),
            child: Text(c['name'].toString(), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => setState(() => _country = v),
    ),
    if (_country == 'CD') ...[
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        children: [
          for (final z in const {
            'Africa/Kinshasa': 'Heure de Kinshasa',
            'Africa/Lubumbashi': 'Heure de Lubumbashi et Goma',
          }.entries)
            ChoiceChip(
              label: Text(z.value),
              selected: _congo == z.key,
              onSelected: (_) => setState(() => _congo = z.key),
            ),
        ],
      ),
    ],
    const SizedBox(height: 12),
    TextField(
      controller: _address,
      maxLength: 300,
      decoration: const InputDecoration(
        labelText: 'Ville et adresse (facultatif)',
        counterText: '',
      ),
    ),
    _heading('Niveaux'),
    GlowGrid(
      height: 118,
      children: [
        for (final (id, name, icon, color) in schoolLevelLooks)
          _LevelCard(
            name: name,
            icon: icon,
            color: color,
            selected: _levels.contains(id),
            onTap: () => setState(
              () => _levels.contains(id) ? _levels.remove(id) : _levels.add(id),
            ),
          ),
      ],
    ),
  ];

  Widget _person(WizardRow p, {String? note}) {
    final selected = _director?['id'] == p['id'];
    final created = DateTime.tryParse(p['created_at']?.toString() ?? '');
    return GlowCard(
      color: selected ? Nuit.vert : Nuit.cyan,
      selected: selected,
      onTap: () => setState(() => _director = p),
      child: ListTile(
        leading: ColombeAvatar(
          name: (p['display_name'] ?? '').toString(),
          photoUrl: p['avatar_url']?.toString(),
          design: p['avatar_design'] as int?,
        ),
        title: Text((p['display_name'] ?? 'Utilisateur').toString()),
        subtitle: Text(
          note ??
              [
                if (p['username'] != null) '@${p['username']}',
                if (created != null)
                  'Compte créé le ${shownDay(created.toLocal())}',
              ].join(' · '),
        ),
        trailing: Icon(
          selected ? Icons.check_circle : Icons.circle_outlined,
          color: Colors.white,
        ),
      ),
    );
  }

  List<Widget> _directorStep() => [
    const Text(
      'Le directeur accepte les élèves, les enseignants et les parents.',
    ),
    const SizedBox(height: 12),
    _person(widget.me, note: 'C’est moi'),
    if (_director != null &&
        _director!['id'] != widget.me['id'] &&
        !_people.any((p) => p['id'] == _director!['id']))
      _person(_director!),
    const SizedBox(height: 12),
    TextField(
      controller: _search,
      onChanged: _searchChanged,
      decoration: const InputDecoration(
        labelText: 'Chercher une autre personne par son nom',
        prefixIcon: Icon(Icons.search),
      ),
    ),
    const SizedBox(height: 8),
    if (_searching) const LinearProgressIndicator(),
    for (final p in _people)
      if (p['id'] != widget.me['id']) _person(p),
    if (!_searching && _people.isEmpty && _search.text.trim().length >= 2)
      const Text(
        'Aucun compte à ce nom. Le directeur doit d’abord créer son compte COLOMBE.',
      ),
    const SizedBox(height: 8),
    const Text(
      'Le directeur devra aussi activer la double vérification.',
      style: TextStyle(fontSize: 13),
    ),
  ];

  Widget _choices(
    Map<String, bool> list,
    TextEditingController input,
    String label,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final e in list.entries)
            FilterChip(
              label: Text(e.key),
              selected: e.value,
              onSelected: (on) => setState(() => list[e.key] = on),
            ),
        ],
      ),
      const SizedBox(height: 10),
      TextField(
        controller: input,
        maxLength: 80,
        onSubmitted: (_) => _add(input, list),
        decoration: InputDecoration(
          labelText: label,
          counterText: '',
          suffixIcon: IconButton(
            tooltip: 'Ajouter',
            onPressed: () => _add(input, list),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ),
      ),
    ],
  );

  List<Widget> _classStep() => [
    Text(
      '${_name.text.trim()} · ${[for (final l in schoolLevels.entries)
        if (_levels.contains(l.key)) l.value].join(', ')}',
      style: const TextStyle(fontWeight: FontWeight.w600),
    ),
    _heading('Année scolaire $_yearName'),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: () => _pick(true),
          icon: const Icon(Icons.event_outlined),
          label: Text('Début : ${shownDay(_start)}'),
        ),
        OutlinedButton.icon(
          onPressed: () => _pick(false),
          icon: const Icon(Icons.event_outlined),
          label: Text('Fin : ${shownDay(_end)}'),
        ),
        for (final n in const {3: '3 trimestres', 2: '2 semestres'}.entries)
          ChoiceChip(
            label: Text(n.value),
            selected: _periods == n.key,
            onSelected: (_) => setState(() => _periods = n.key),
          ),
      ],
    ),
    const SizedBox(height: 8),
    if (_end.isAfter(_start))
      for (final t in splitYear(_start, _end, _periods))
        Text('${t.name} : ${shownDay(t.start)} → ${shownDay(t.end)}'),
    _heading('Classes'),
    const Text('Touchez une classe pour la retirer ou la remettre.'),
    const SizedBox(height: 8),
    _choices(_classes, _class, 'Ajouter une classe (ex. 6e primaire B)'),
    _heading('Matières'),
    _choices(_subjects, _subject, 'Ajouter une matière'),
    _heading('Période d’essai'),
    const Text('Les cours, devoirs et bulletins sont ouverts pendant l’essai.'),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      children: [
        for (final d in const {30: '1 mois', 90: '3 mois', 365: '1 an'}.entries)
          ChoiceChip(
            label: Text(d.value),
            selected: _trial == d.key,
            onSelected: (_) => setState(() => _trial = d.key),
          ),
      ],
    ),
  ];

  Widget _success() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 24),
      const Center(
        child: GlowIcon(Icons.verified_rounded, color: Nuit.vert, size: 104),
      ),
      const SizedBox(height: 12),
      Text(
        '${_name.text.trim()} est créée',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 16),
      Text(
        'Directeur : ${_director!['display_name']}\n'
        '${_classes.values.where((v) => v).length} classe(s) · ${_subjects.values.where((v) => v).length} matière(s)',
        textAlign: TextAlign.center,
      ),
      _heading('Et maintenant'),
      const Text(
        '1. Les élèves et enseignants ouvrent Établissements, choisissent le pays et l’école, puis demandent une adhésion.\n'
        '2. Le directeur ouvre son espace et accepte chaque demande avec le bon rôle.\n'
        '3. Il affecte chaque enseignant à une classe et à une matière.\n'
        '4. Les parents choisissent « Je suis parent : suivre mon enfant ».',
      ),
      const SizedBox(height: 24),
      EnvolButton(
        label: 'Terminer',
        onPressed: () => Navigator.pop(context, _id),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    const titles = ['1. L’école', '2. Le directeur', '3. Les classes'];
    return PopScope(
      canPop: _done || (_step == 0 && !_busy),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _go(_step - 1);
      },
      child: Scaffold(
        appBar: AppBar(
          title: GlowTitle(_done ? 'École créée' : titles[_step]),
          automaticallyImplyLeading: !_done,
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(20),
              children: _done
                  ? [_success()]
                  : [
                      _Steps(current: _step),
                      const SizedBox(height: 20),
                      ...switch (_step) {
                        0 => _school(),
                        1 => _directorStep(),
                        _ => _classStep(),
                      },
                      const SizedBox(height: 20),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      EnvolButton(
                        label: _step == 2 ? 'Créer l’école' : 'Continuer',
                        busy: _busy,
                        onPressed: _step == 2 ? _create : _next,
                      ),
                    ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Les trois étapes, reliées par une ligne qui s'allume.
class _Steps extends StatelessWidget {
  const _Steps({required this.current});
  final int current;

  static const _looks = [
    (Icons.domain_rounded, Nuit.cyan),
    (Icons.workspace_premium_rounded, Nuit.violet),
    (Icons.auto_awesome_mosaic_rounded, Nuit.orange),
  ];

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Étape ${current + 1} sur 3',
    child: ExcludeSemantics(
      child: Row(
        children: [
          for (final (i, (icon, color)) in _looks.indexed) ...[
            if (i > 0)
              Expanded(
                child: Container(
                  height: 3,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    gradient: i <= current ? Nuit.envol : null,
                    color: i <= current ? null : const Color(0x33FFFFFF),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 250),
              opacity: i <= current ? 1 : .35,
              child: GlowIcon(
                i < current ? Icons.check_rounded : icon,
                color: color,
                size: i == current ? 58 : 44,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({
    required this.name,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String name;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GlowCard(
      color: color,
      selected: selected,
      edge: false,
      margin: EdgeInsets.zero,
      onTap: onTap,
      child: Stack(
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlowIcon(icon, color: color, size: 46),
                const SizedBox(height: 8),
                Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          Positioned(
            right: 9,
            top: 9,
            child: Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 22,
            ),
          ),
        ],
      ),
    ),
  );
}
