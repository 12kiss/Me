import '../ui.dart';

import '../config/supabase_config.dart';
import '../screens/school_wizard_page.dart' show newSchoolId;
import '../utils/ui_helpers.dart';
import 'nuit.dart';
import 'school_spaces.dart';

typedef LifeRow = Map<String, dynamic>;

String lifeError(Object error) {
  final text = error.toString();
  if (text.contains('Forbidden')) {
    return 'Tu n’as pas ce droit, ou la double vérification a expiré.';
  }
  if (text.contains('check constraint') || text.contains('invalid')) {
    return 'Vérifie ce que tu as écrit.';
  }
  return 'Action impossible. Vérifie la connexion.';
}

String lifeDay(Object? value) {
  final d = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  return d == null
      ? ''
      : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// « 07:30:00 » devient « 07 h 30 ».
String lifeHour(Object? value) {
  final parts = value?.toString().split(':') ?? const [];
  return parts.length < 2 ? '—' : '${parts[0]} h ${parts[1]}';
}

/// La vie d'un élève : encouragements, discipline, journée et fiche santé.
/// La base ne donne à chacun que ce qui le concerne.
class StudentLife extends StatelessWidget {
  const StudentLife({
    super.key,
    required this.school,
    required this.student,
    required this.name,
    this.staff = false,
    this.parent = false,
  });
  final String school, student, name;
  final bool staff, parent;

  void _go(BuildContext context, Widget page) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) => Column(
    children: [
      GlowRow(
        icon: Icons.emoji_events_rounded,
        color: Nuit.rose,
        title: staff || parent
            ? 'Félicitations et discipline'
            : 'Félicitations',
        subtitle: 'Encourager les progrès',
        onTap: () => _go(
          context,
          StudentNotesPage(
            school: school,
            student: student,
            name: name,
            staff: staff,
          ),
        ),
      ),
      if (staff || parent) ...[
        GlowRow(
          icon: Icons.wb_sunny_rounded,
          color: Nuit.orange,
          title: 'Journée de l’enfant',
          subtitle: 'Arrivée, repas, sieste et départ',
          onTap: () => _go(
            context,
            NurseryPage(
              school: school,
              student: student,
              name: name,
              staff: staff,
            ),
          ),
        ),
        GlowRow(
          icon: Icons.health_and_safety_rounded,
          color: Nuit.rouge,
          title: 'Santé et personnes autorisées',
          subtitle: parent
              ? 'Rempli par toi, vu par son école'
              : 'Rempli par le parent',
          onTap: () => _go(
            context,
            ChildCardPage(
              school: school,
              student: student,
              name: name,
              parent: parent,
            ),
          ),
        ),
      ],
    ],
  );
}

/// Charge des lignes, montre l'attente, l'erreur, puis le contenu.
class LifeLoader extends StatefulWidget {
  const LifeLoader({super.key, required this.load, required this.builder});
  final Future<List<LifeRow>> Function() load;
  final Widget Function(
    BuildContext context,
    List<LifeRow> rows,
    VoidCallback refresh,
  )
  builder;

  @override
  State<LifeLoader> createState() => _LifeLoaderState();
}

class _LifeLoaderState extends State<LifeLoader> {
  late Future<List<LifeRow>> _rows = widget.load();

  void _refresh() => setState(() => _rows = widget.load());

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _rows,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(30),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (snapshot.hasError) {
        return GlowRow(
          icon: Icons.cloud_off_rounded,
          color: Nuit.rouge,
          title: 'Chargement impossible',
          subtitle: 'Toucher pour réessayer',
          onTap: _refresh,
        );
      }
      return widget.builder(context, snapshot.data!, _refresh);
    },
  );
}

class StudentNotesPage extends StatelessWidget {
  const StudentNotesPage({
    super.key,
    required this.school,
    required this.student,
    required this.name,
    required this.staff,
  });
  final String school, student, name;
  final bool staff;

  Future<void> _add(
    BuildContext context,
    String kind,
    VoidCallback refresh,
  ) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _NoteForm(school: school, student: student, kind: kind),
    );
    if (done == true) refresh();
  }

  Future<void> _cancel(
    BuildContext context,
    LifeRow row,
    VoidCallback refresh,
  ) async {
    try {
      await supabase.rpc(
        'colombe_cancel_student_note',
        params: {'p_id': row['id']},
      );
      refresh();
    } catch (error) {
      if (context.mounted) showMsg(context, lifeError(error), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: name,
    child: LifeLoader(
      load: () => supabase
          .from('school_student_notes')
          .select()
          .eq('school_id', school)
          .eq('student_id', student)
          .order('created_at', ascending: false)
          .limit(100),
      builder: (context, rows, refresh) => Column(
        children: [
          if (staff)
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _add(context, 'praise', refresh),
                    icon: const Icon(Icons.emoji_events_rounded),
                    label: const Text('Féliciter'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _add(context, 'discipline', refresh),
                    icon: const Icon(Icons.gavel_rounded),
                    label: const Text('Discipline'),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 10),
          if (rows.isEmpty)
            const GlowRow(
              icon: Icons.emoji_events_rounded,
              color: Nuit.violet,
              title: 'Rien pour le moment',
            ),
          for (final row in rows)
            GlowRow(
              icon: row['kind'] == 'praise'
                  ? Icons.emoji_events_rounded
                  : Icons.gavel_rounded,
              color: row['cancelled_at'] != null
                  ? Colors.blueGrey
                  : row['kind'] == 'praise'
                  ? Nuit.vert
                  : Nuit.rouge,
              title: row['title'].toString(),
              subtitle: [
                if (row['cancelled_at'] != null) 'Annulé',
                lifeDay(row['created_at']),
                if (row['body'].toString().isNotEmpty) row['body'].toString(),
              ].join(' · '),
              trailing: staff && row['cancelled_at'] == null
                  ? IconButton(
                      tooltip: tr('Annuler'),
                      icon: const Icon(Icons.undo_rounded),
                      onPressed: () => _cancel(context, row, refresh),
                    )
                  : null,
            ),
        ],
      ),
    ),
  );
}

class _NoteForm extends StatefulWidget {
  const _NoteForm({
    required this.school,
    required this.student,
    required this.kind,
  });
  final String school, student, kind;

  @override
  State<_NoteForm> createState() => _NoteFormState();
}

class _NoteFormState extends State<_NoteForm> {
  final _id = newSchoolId();
  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().length < 2) {
      setState(() => _error = 'Écris un titre.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.rpc(
        'colombe_add_student_note',
        params: {
          'p_id': _id,
          'p_school': widget.school,
          'p_student': widget.student,
          'p_kind': widget.kind,
          'p_title': _title.text.trim(),
          'p_body': _body.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = lifeError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      20 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlowTitle(widget.kind == 'praise' ? 'Féliciter' : 'Discipline'),
          Text(
            widget.kind == 'praise'
                ? 'L’élève et ses parents seront prévenus.'
                : 'Vu par la direction, le professeur et les parents. Pas par l’élève.',
            style: const TextStyle(color: Nuit.soft),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: tr('Titre'),
              errorText: tr(_error),
            ),
          ),
          TextField(
            controller: _body,
            maxLength: 500,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(labelText: tr('Détails (facultatif)')),
          ),
          EnvolButton(
            label: 'Enregistrer',
            busy: _busy,
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
    ),
  );
}

class NurseryPage extends StatelessWidget {
  const NurseryPage({
    super.key,
    required this.school,
    required this.student,
    required this.name,
    required this.staff,
  });
  final String school, student, name;
  final bool staff;

  static const meals = {
    'all': 'A bien mangé',
    'some': 'A mangé un peu',
    'none': 'N’a pas mangé',
  };

  Future<void> _edit(
    BuildContext context,
    LifeRow? today,
    VoidCallback refresh,
  ) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) =>
          _NurseryForm(school: school, student: student, today: today),
    );
    if (done == true) refresh();
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Journée de $name',
    child: LifeLoader(
      load: () => supabase
          .from('school_nursery_days')
          .select()
          .eq('school_id', school)
          .eq('student_id', student)
          .order('day', ascending: false)
          .limit(31),
      builder: (context, rows, refresh) {
        final day = DateTime.now().toIso8601String().substring(0, 10);
        final today = rows.where((r) => r['day'] == day).firstOrNull;
        return Column(
          children: [
            if (staff)
              EnvolButton(
                label: today == null
                    ? 'Noter la journée'
                    : 'Modifier aujourd’hui',
                onPressed: () => _edit(context, today, refresh),
              ),
            const SizedBox(height: 12),
            if (rows.isEmpty)
              const GlowRow(
                icon: Icons.wb_sunny_rounded,
                color: Nuit.orange,
                title: 'Aucune journée notée',
              ),
            for (final row in rows) NurseryCard(row: row),
          ],
        );
      },
    ),
  );
}

class NurseryCard extends StatelessWidget {
  const NurseryCard({super.key, required this.row});
  final LifeRow row;

  Widget _line(IconData icon, Color color, String text) => Padding(
    padding: const EdgeInsets.only(top: 9),
    child: Row(
      children: [
        GlowIcon(icon, color: color, size: 32),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => SpacePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          lifeDay(row['day']),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        if (row['arrived_at'] != null)
          _line(
            Icons.login_rounded,
            Nuit.vert,
            'Arrivée à ${lifeHour(row['arrived_at'])}',
          ),
        if (row['meal'] != null)
          _line(
            Icons.restaurant_rounded,
            Nuit.orange,
            NurseryPage.meals[row['meal']] ?? '',
          ),
        if (row['nap_minutes'] != null)
          _line(
            Icons.bedtime_rounded,
            Nuit.violet,
            'Sieste de ${row['nap_minutes']} minutes',
          ),
        if (row['left_at'] != null)
          _line(
            Icons.logout_rounded,
            Nuit.cyan,
            'Départ à ${lifeHour(row['left_at'])}${(row['left_with'] ?? '').toString().isEmpty ? '' : ' avec ${row['left_with']}'}',
          ),
        if ((row['note'] ?? '').toString().isNotEmpty)
          _line(Icons.edit_note_rounded, Nuit.rose, row['note'].toString()),
      ],
    ),
  );
}

class _NurseryForm extends StatefulWidget {
  const _NurseryForm({required this.school, required this.student, this.today});
  final String school, student;
  final LifeRow? today;

  @override
  State<_NurseryForm> createState() => _NurseryFormState();
}

class _NurseryFormState extends State<_NurseryForm> {
  late String? _arrived = widget.today?['arrived_at']?.toString();
  late String? _left = widget.today?['left_at']?.toString();
  late String? _meal = widget.today?['meal']?.toString();
  late final _with = TextEditingController(
    text: widget.today?['left_with']?.toString(),
  );
  late final _nap = TextEditingController(
    text: widget.today?['nap_minutes']?.toString(),
  );
  late final _note = TextEditingController(
    text: widget.today?['note']?.toString(),
  );
  List<String> _allowed = const [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAllowed();
  }

  Future<void> _loadAllowed() async {
    try {
      final card = await supabase
          .from('school_child_cards')
          .select('pickup')
          .eq('school_id', widget.school)
          .eq('student_id', widget.student)
          .maybeSingle();
      if (mounted && card != null) {
        setState(() => _allowed = List<String>.from(card['pickup'] as List));
      }
    } catch (_) {
      // Sans la fiche, on écrit le nom à la main.
    }
  }

  @override
  void dispose() {
    _with.dispose();
    _nap.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<String?> _hour(String? current) async {
    final parts = current?.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: parts == null
          ? TimeOfDay.now()
          : TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
    );
    return picked == null
        ? current
        : '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.rpc(
        'colombe_save_nursery_day',
        params: {
          'p_school': widget.school,
          'p_student': widget.student,
          'p_day': DateTime.now().toIso8601String().substring(0, 10),
          'p_arrived': _arrived,
          'p_left': _left,
          'p_left_with': _with.text.trim(),
          'p_meal': _meal,
          'p_nap': int.tryParse(_nap.text.trim()),
          'p_note': _note.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = lifeError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final who = _with.text.trim();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const GlowTitle('Aujourd’hui'),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final hour = await _hour(_arrived);
                        if (mounted) setState(() => _arrived = hour);
                      },
                      child: Text('Arrivée · ${lifeHour(_arrived)}'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final hour = await _hour(_left);
                        if (mounted) setState(() => _left = hour);
                      },
                      child: Text('Départ · ${lifeHour(_left)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final MapEntry(:key, :value)
                      in NurseryPage.meals.entries)
                    ChoiceChip(
                      label: Text(value),
                      selected: _meal == key,
                      onSelected: (on) =>
                          setState(() => _meal = on ? key : null),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nap,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('Sieste, en minutes'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _with,
                maxLength: 80,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: tr('Reparti avec')),
              ),
              if (_allowed.isNotEmpty)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final person in _allowed)
                      ActionChip(
                        label: Text.user(person),
                        onPressed: () => setState(() => _with.text = person),
                      ),
                  ],
                ),
              if (who.isNotEmpty && !_allowed.contains(who))
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '⚠️ Cette personne n’est pas dans la liste du parent. Appelle le parent avant de laisser partir l’enfant.',
                    style: TextStyle(color: Nuit.attention),
                  ),
                ),
              TextField(
                controller: _note,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: tr('Un mot pour le parent'),
                  errorText: tr(_error),
                ),
              ),
              EnvolButton(
                label: 'Enregistrer',
                busy: _busy,
                onPressed: _busy ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChildCardPage extends StatelessWidget {
  const ChildCardPage({
    super.key,
    required this.school,
    required this.student,
    required this.name,
    required this.parent,
  });
  final String school, student, name;
  final bool parent;

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Fiche de $name',
    child: LifeLoader(
      load: () => supabase
          .from('school_child_cards')
          .select()
          .eq('school_id', school)
          .eq('student_id', student),
      builder: (context, rows, refresh) => parent
          ? _ChildCardForm(
              school: school,
              student: student,
              card: rows.firstOrNull,
            )
          : ChildCardView(card: rows.firstOrNull),
    ),
  );
}

class ChildCardView extends StatelessWidget {
  const ChildCardView({super.key, required this.card});
  final LifeRow? card;

  @override
  Widget build(BuildContext context) {
    final card = this.card;
    if (card == null) {
      return const GlowRow(
        icon: Icons.health_and_safety_rounded,
        color: Nuit.violet,
        title: 'Le parent n’a pas encore rempli la fiche',
      );
    }
    String text(String key) =>
        card[key].toString().isEmpty ? 'Rien de signalé' : card[key].toString();
    final pickup = List<String>.from(card['pickup'] as List);
    return Column(
      children: [
        GlowRow(
          icon: Icons.warning_amber_rounded,
          color: Nuit.rouge,
          title: 'Allergies',
          subtitle: text('allergies'),
        ),
        GlowRow(
          icon: Icons.medical_information_rounded,
          color: Nuit.orange,
          title: 'Santé',
          subtitle: text('health'),
        ),
        GlowRow(
          icon: Icons.verified_user_rounded,
          color: Nuit.vert,
          title: 'Peuvent venir chercher l’enfant',
          subtitle: pickup.isEmpty
              ? 'Personne n’est indiqué'
              : pickup.join('\n'),
        ),
        GlowRow(
          icon: Icons.photo_library_rounded,
          color: Nuit.bleu,
          title: 'Photos',
          subtitle: card['photos_ok'] == true
              ? 'Le parent est d’accord'
              : 'Le parent n’a pas donné son accord',
        ),
        Text(
          'Mis à jour le ${lifeDay(card['updated_at'])}',
          style: const TextStyle(fontSize: 12, color: Nuit.soft),
        ),
      ],
    );
  }
}

class _ChildCardForm extends StatefulWidget {
  const _ChildCardForm({
    required this.school,
    required this.student,
    required this.card,
  });
  final String school, student;
  final LifeRow? card;

  @override
  State<_ChildCardForm> createState() => _ChildCardFormState();
}

class _ChildCardFormState extends State<_ChildCardForm> {
  late final _allergies = TextEditingController(
    text: widget.card?['allergies']?.toString(),
  );
  late final _health = TextEditingController(
    text: widget.card?['health']?.toString(),
  );
  late final _pickup = TextEditingController(
    text: ((widget.card?['pickup'] as List?) ?? const []).join('\n'),
  );
  late bool _photos = widget.card?['photos_ok'] == true;
  bool _busy = false;

  @override
  void dispose() {
    _allergies.dispose();
    _health.dispose();
    _pickup.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final people = [
      for (final line in _pickup.text.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    if (people.length > 6) {
      showMsg(context, 'Six personnes au maximum.', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await supabase.rpc(
        'colombe_save_child_card',
        params: {
          'p_school': widget.school,
          'p_student': widget.student,
          'p_allergies': _allergies.text.trim(),
          'p_health': _health.text.trim(),
          'p_pickup': people,
          'p_photos': _photos,
        },
      );
      if (mounted) showMsg(context, 'Fiche enregistrée.');
    } catch (error) {
      if (mounted) showMsg(context, lifeError(error), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController text, String label, String help) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: text,
          maxLength: 500,
          minLines: 2,
          maxLines: 6,
          decoration: InputDecoration(
            labelText: tr(label),
            helperText: tr(help),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Seuls la direction, les professeurs de ton enfant et ses parents voient cette fiche.',
        style: TextStyle(color: Nuit.soft),
      ),
      const SizedBox(height: 16),
      _field(_allergies, 'Allergies', 'Aliments, médicaments, piqûres'),
      _field(_health, 'Santé', 'Ce que l’école doit savoir'),
      _field(_pickup, 'Qui peut venir chercher', 'Une personne par ligne'),
      SwitchListTile(
        value: _photos,
        onChanged: (on) => setState(() => _photos = on),
        title: const Text('L’école peut prendre des photos'),
        subtitle: const Text('Tu peux changer d’avis à tout moment'),
      ),
      const SizedBox(height: 12),
      EnvolButton(
        label: 'Enregistrer',
        busy: _busy,
        onPressed: _busy ? null : _save,
      ),
    ],
  );
}
