import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/school_hours.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';

/// La direction règle une fois le début, la récréation et la fin des cours.
class SchoolHoursPage extends StatefulWidget {
  const SchoolHoursPage({
    super.key,
    required this.school,
    required this.classes,
    this.service = const SchoolHoursService(),
  });
  final String school;
  final Map<String, String> classes;
  final SchoolHoursService service;

  @override
  State<SchoolHoursPage> createState() => _SchoolHoursPageState();
}

class _SchoolHoursPageState extends State<SchoolHoursPage> {
  List<SchoolHours>? _hours;
  List<DayOff> _off = const [];
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final (hours, off) = await widget.service.load(widget.school);
      if (!mounted) return;
      setState(() {
        _hours = hours;
        _off = off;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _edit([SchoolHours? hours]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => HoursEditorPage(
          hours: hours,
          classes: widget.classes,
          save: (value) => widget.service.save(widget.school, value),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    await _load();
    if (mounted) showMsg(context, 'Horaires enregistrés.');
  }

  Future<void> _remove(String table, String id, String what) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer ?'),
        content: Text('« $what » sera retiré pour toute l’école.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await widget.service.remove(table, id);
      await _load();
    } catch (_) {
      if (mounted) showMsg(context, 'Suppression impossible.', isError: true);
    }
  }

  Future<void> _addOff() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2),
      helpText: 'Du premier au dernier jour sans cours',
      saveText: 'Choisir',
    );
    if (range == null || !mounted) return;
    final field = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nom du congé'),
        content: TextField(
          controller: field,
          autofocus: true,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Vacances de Pâques'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Ajouter'),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    if (name.trim().length < 2) {
      showMsg(context, 'Écris le nom du congé.', isError: true);
      return;
    }
    if (range.duration.inDays >= 120) {
      showMsg(context, 'Un congé dure moins de 4 mois.', isError: true);
      return;
    }
    try {
      await widget.service.addOff(widget.school, name, range.start, range.end);
      await _load();
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Vérifie Internet, puis réessaie.', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hours = _hours;
    final words = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: const GlowTitle('Horaires', size: 26)),
      body: hours == null
          ? Center(
              child: _failed
                  ? TextButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Réessayer'),
                    )
                  : const CircularProgressIndicator(),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
                  children: [
                    const Text(
                      'Règle les heures une fois. Les élèves et les enseignants sont prévenus du début, de la récréation et de la fin ; les parents, du début et de la fin.',
                      style: TextStyle(color: Nuit.soft, fontSize: 15),
                    ),
                    const SizedBox(height: 14),
                    for (final rule in hours)
                      GlowRow(
                        icon: Icons.schedule_rounded,
                        color: Nuit.bleu,
                        title:
                            '${rule.klass == null ? 'Toute l’école' : widget.classes[rule.klass] ?? 'Classe'} · ${rule.daysText}',
                        subtitle: [
                          '${SchoolHours.text(rule.starts)} à ${SchoolHours.text(rule.ends)}',
                          for (final (from, to) in rule.pauses)
                            'récréation ${SchoolHours.text(from)} à ${SchoolHours.text(to)}',
                        ].join(' · '),
                        onTap: () => _edit(rule),
                        trailing: IconButton(
                          tooltip: 'Supprimer',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => _remove(
                            'school_hours',
                            rule.id!,
                            'Horaires ${rule.daysText}',
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    FilledButton.icon(
                      onPressed: _edit,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Ajouter des horaires'),
                    ),
                    const SizedBox(height: 26),
                    const GlowTitle('Jours sans cours', size: 20),
                    const SizedBox(height: 4),
                    const Text(
                      'Congés et jours fériés : personne n’est dérangé ces jours-là.',
                      style: TextStyle(color: Nuit.soft),
                    ),
                    const SizedBox(height: 8),
                    for (final off in _off)
                      GlowRow(
                        icon: Icons.beach_access_rounded,
                        color: Nuit.orange,
                        title: off.name,
                        subtitle: off.from == off.to
                            ? words.formatMediumDate(off.from)
                            : '${words.formatMediumDate(off.from)} → ${words.formatMediumDate(off.to)}',
                        trailing: IconButton(
                          tooltip: 'Supprimer',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () =>
                              _remove('school_days_off', off.id, off.name),
                        ),
                      ),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: _addOff,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Ajouter un congé'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class HoursEditorPage extends StatefulWidget {
  const HoursEditorPage({
    super.key,
    this.hours,
    required this.classes,
    required this.save,
  });
  final SchoolHours? hours;
  final Map<String, String> classes;
  final Future<void> Function(SchoolHours) save;

  @override
  State<HoursEditorPage> createState() => _HoursEditorPageState();
}

class _HoursEditorPageState extends State<HoursEditorPage> {
  late String? _klass = widget.hours?.klass;
  late final Set<int> _days = {
    ...widget.hours?.weekdays ?? const {1, 2, 3, 4, 5},
  };
  late int _starts = widget.hours?.starts ?? 7 * 60 + 30;
  late int _ends = widget.hours?.ends ?? 12 * 60 + 30;
  late final List<(int, int)> _pauses = [
    ...widget.hours?.pauses ?? const [(600, 630)],
  ];
  bool _busy = false;
  String? _error;

  Future<int?> _ask(int minutes) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    return picked == null ? null : picked.hour * 60 + picked.minute;
  }

  Future<void> _save() async {
    final value = SchoolHours(
      id: widget.hours?.id,
      klass: _klass,
      weekdays: _days,
      starts: _starts,
      ends: _ends,
      pauses: _pauses,
    );
    if (value.problem case final problem?) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.save(value);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error'.contains('hours_overlap')
            ? 'Un de ces jours a déjà des horaires. Modifie-les, ou choisis d’autres jours.'
            : 'Vérifie Internet, puis réessaie.';
      });
    }
  }

  Widget _time(
    IconData icon,
    Color color,
    String title,
    int value,
    ValueChanged<int> set,
  ) => GlowRow(
    icon: icon,
    color: color,
    title: title,
    onTap: () async {
      final picked = await _ask(value);
      if (picked != null && mounted) setState(() => set(picked));
    },
    trailing: Text(
      SchoolHours.text(value),
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: GlowTitle(
        widget.hours == null ? 'Nouveaux horaires' : 'Modifier',
        size: 24,
      ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
          children: [
            DropdownButtonFormField<String?>(
              initialValue: widget.classes.containsKey(_klass) ? _klass : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Pour qui ?'),
              items: [
                const DropdownMenuItem(child: Text('Toute l’école')),
                for (final entry in widget.classes.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (value) => setState(() => _klass = value),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6, bottom: 14),
              child: Text(
                'Les horaires d’une classe remplacent ceux de l’école pour cette classe.',
                style: TextStyle(color: Nuit.soft, fontSize: 13.5),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var day = 1; day <= 7; day++)
                  FilterChip(
                    label: Text(SchoolHours.days[day - 1]),
                    selected: _days.contains(day),
                    onSelected: (on) =>
                        setState(() => on ? _days.add(day) : _days.remove(day)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _time(
              Icons.wb_sunny_rounded,
              Nuit.vert,
              'Début des cours',
              _starts,
              (value) => _starts = value,
            ),
            for (var i = 0; i < _pauses.length; i++) ...[
              _time(
                Icons.sports_soccer_rounded,
                Nuit.orange,
                i == 0 ? 'Récréation' : 'Deuxième pause',
                _pauses[i].$1,
                (value) => _pauses[i] = (value, _pauses[i].$2),
              ),
              _time(
                Icons.menu_book_rounded,
                Nuit.bleu,
                'Reprise',
                _pauses[i].$2,
                (value) => _pauses[i] = (_pauses[i].$1, value),
              ),
            ],
            _time(
              Icons.home_rounded,
              Nuit.rouge,
              'Fin des cours',
              _ends,
              (value) => _ends = value,
            ),
            Wrap(
              spacing: 8,
              children: [
                if (_pauses.length < 2)
                  TextButton.icon(
                    onPressed: () => setState(() {
                      final from = _pauses.isEmpty
                          ? (_starts + _ends) ~/ 2
                          : (_pauses.last.$2 + _ends) ~/ 2;
                      _pauses.add((from, from + 15));
                    }),
                    icon: const Icon(Icons.add_rounded),
                    label: Text(
                      _pauses.isEmpty
                          ? 'Ajouter une récréation'
                          : 'Ajouter une deuxième pause',
                    ),
                  ),
                if (_pauses.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => setState(_pauses.removeLast),
                    icon: const Icon(Icons.remove_rounded),
                    label: Text(
                      _pauses.length == 1
                          ? 'Sans récréation'
                          : 'Enlever la deuxième pause',
                    ),
                  ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Nuit.alerte, fontSize: 15),
                ),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Enregistrement…' : 'Enregistrer'),
            ),
          ],
        ),
      ),
    ),
  );
}
