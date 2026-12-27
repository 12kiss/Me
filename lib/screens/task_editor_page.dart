import 'package:material_ui/material_ui.dart';

import '../services/calendar.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';

/// Ajouter ou modifier une tâche privée.
class TaskEditorPage extends StatefulWidget {
  const TaskEditorPage({
    super.key,
    this.task,
    required this.day,
    required this.hour,
    required this.save,
  });
  final MyTask? task;
  final DateTime day;
  final int hour;
  final Future<void> Function(MyTask) save;

  @override
  State<TaskEditorPage> createState() => _TaskEditorPageState();
}

class _TaskEditorPageState extends State<TaskEditorPage> {
  late final _title = TextEditingController(text: widget.task?.title);
  late final _details = TextEditingController(text: widget.task?.details);
  late DateTime _due =
      widget.task?.due ??
      DateTime(widget.day.year, widget.day.month, widget.day.day, widget.hour);
  late bool _allDay = widget.task?.allDay ?? false;
  late String _category = widget.task?.category ?? 'personnel';
  late String _repeat = widget.task?.repeat ?? 'none';
  late int? _remind = widget.task == null ? 30 : widget.task!.remind;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (date == null || !mounted) return;
    setState(
      () => _due = DateTime(
        date.year,
        date.month,
        date.day,
        _due.hour,
        _due.minute,
      ),
    );
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_due),
    );
    if (time == null || !mounted) return;
    setState(
      () => _due = DateTime(
        _due.year,
        _due.month,
        _due.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      showMsg(context, 'Écris d’abord ce que tu dois faire.', isError: true);
      return;
    }
    final task = MyTask(
      id: widget.task?.id,
      title: _title.text.trim(),
      details: _details.text.trim(),
      category: _category,
      due: _allDay ? DateTime(_due.year, _due.month, _due.day) : _due,
      allDay: _allDay,
      repeat: _repeat,
      // Sur une journée entière, le rappel arrive à 8 h, le jour même ou la veille.
      remind: _allDay && _remind != null && _remind != 1440 ? 0 : _remind,
    );
    setState(() => _busy = true);
    try {
      await widget.save(task);
      if (mounted) Navigator.pop(context, task);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMsg(
        context,
        '$error'.contains('too_many_tasks')
            ? 'Tu as déjà 500 tâches. Supprime les anciennes d’abord.'
            : 'Enregistrement impossible. Vérifie Internet, puis réessaie.',
        isError: true,
      );
    }
  }

  Widget _choices<T>(
    String title,
    Map<T, String> values,
    T chosen,
    ValueChanged<T> pick,
  ) => Padding(
    padding: const EdgeInsets.only(top: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final MapEntry(:key, :value) in values.entries)
              ChoiceChip(
                label: Text(value),
                selected: chosen == key,
                onSelected: (_) => setState(() => pick(key)),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.task == null ? 'Nouvelle tâche' : 'Modifier la tâche',
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
              children: [
                TextField(
                  controller: _title,
                  autofocus: widget.task == null,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Que dois-tu faire ?',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _details,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 1000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Détails, si tu veux',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 16),
                GlowCard(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.event_rounded),
                        title: const Text('Date'),
                        trailing: Text(
                          words.formatMediumDate(_due),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onTap: _pickDate,
                      ),
                      if (!_allDay)
                        ListTile(
                          leading: const Icon(Icons.schedule_rounded),
                          title: const Text('Heure'),
                          trailing: Text(
                            '${_due.hour.toString().padLeft(2, '0')}:${_due.minute.toString().padLeft(2, '0')}',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onTap: _pickTime,
                        ),
                      SwitchListTile(
                        secondary: const Icon(Icons.wb_sunny_rounded),
                        title: const Text('Toute la journée'),
                        value: _allDay,
                        onChanged: (on) => setState(() => _allDay = on),
                      ),
                    ],
                  ),
                ),
                _choices(
                  'Catégorie',
                  MyTask.categories,
                  _category,
                  (value) => _category = value,
                ),
                _choices(
                  'Revient',
                  MyTask.repeats,
                  _repeat,
                  (value) => _repeat = value,
                ),
                _choices<int?>(
                  'Rappel',
                  _allDay
                      ? const {
                          null: 'Aucun',
                          0: 'À 8 h',
                          1440: 'La veille à 8 h',
                        }
                      : MyTask.reminders,
                  _allDay && _remind != null && _remind != 1440 ? 0 : _remind,
                  (value) => _remind = value,
                ),
                const SizedBox(height: 26),
                EnvolButton(
                  label: 'Enregistrer',
                  busy: _busy,
                  onPressed: _save,
                ),
                const SizedBox(height: 10),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_rounded, size: 15, color: Nuit.soft),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Privé : ni l’école ni tes contacts ne la voient.',
                        style: TextStyle(fontSize: 12.5, color: Nuit.soft),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
