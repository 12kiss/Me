import '../ui.dart';

import '../services/language_service.dart';

import '../screens/school_wizard_page.dart' show isoDay, shownDay;

enum FieldKind { text, day, moment, time, number }

class SchoolField {
  const SchoolField(
    this.key,
    this.label, {
    this.options,
    this.optional = false,
    this.initial = '',
    this.kind = FieldKind.text,
    this.lines = 1,
  });

  /// Plus d'une ligne : un texte long, comme le contenu d'une leçon.
  final int lines;
  final FieldKind kind;
  final String key;
  final String label;
  final Map<String, String>? options;
  final bool optional;
  final String initial;
}

Future<Map<String, String>?> schoolForm(
  BuildContext context,
  String title,
  List<SchoolField> fields,
) {
  return showDialog<Map<String, String>>(
    context: context,
    builder: (_) => _SchoolForm(title: title, fields: fields),
  );
}

class _SchoolForm extends StatefulWidget {
  const _SchoolForm({required this.title, required this.fields});
  final String title;
  final List<SchoolField> fields;
  @override
  State<_SchoolForm> createState() => _SchoolFormState();
}

class _SchoolFormState extends State<_SchoolForm> {
  final _formKey = GlobalKey<FormState>();
  final _values = <String, String>{};
  final _controllers = <String, TextEditingController>{};
  @override
  void initState() {
    super.initState();
    for (final field in widget.fields) {
      _values[field.key] = field.initial;
      if (field.options == null) {
        _controllers[field.key] = TextEditingController(text: _shown(field));
      }
    }
  }

  static String _shown(SchoolField field) {
    final at = DateTime.tryParse(field.initial)?.toLocal();
    return switch (field.kind) {
      FieldKind.day when at != null => shownDay(at),
      FieldKind.moment when at != null =>
        '${shownDay(at)} à ${at.hour} h ${at.minute.toString().padLeft(2, '0')}',
      _ => field.initial,
    };
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  bool _dated(SchoolField field) =>
      field.kind == FieldKind.day ||
      field.kind == FieldKind.moment ||
      field.kind == FieldKind.time;

  /// Le calendrier remplit le champ ; la valeur envoyée garde le format du serveur.
  Future<void> _pickDate(SchoolField field) async {
    if (field.kind == FieldKind.time) {
      final parts = (_values[field.key] ?? '').split(':');
      final hour = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(
          hour: int.tryParse(parts.first) ?? 8,
          minute: parts.length < 2 ? 0 : int.tryParse(parts[1]) ?? 0,
        ),
      );
      if (hour == null || !mounted) return;
      _values[field.key] = _controllers[field.key]!.text =
          '${hour.hour.toString().padLeft(2, '0')}:${hour.minute.toString().padLeft(2, '0')}';
      return;
    }
    final current =
        DateTime.tryParse(_values[field.key] ?? '')?.toLocal() ??
        DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(current.year - 5),
      lastDate: DateTime(current.year + 6),
    );
    if (day == null || !mounted) return;
    if (field.kind == FieldKind.day) {
      _values[field.key] = isoDay(day);
      _controllers[field.key]!.text = shownDay(day);
      return;
    }
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    _values[field.key] = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    ).toUtc().toIso8601String();
    _controllers[field.key]!.text =
        '${shownDay(day)} à ${time.hour} h ${time.minute.toString().padLeft(2, '0')}';
  }

  String? _check(SchoolField field, String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return field.optional ? null : 'Champ obligatoire';
    if (field.kind == FieldKind.number &&
        (num.tryParse(text.replaceAll(',', '.')) ?? -1) < 0) {
      return 'Écrivez un nombre';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(translate(context, widget.title)),
    content: SizedBox(
      width: 420,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in widget.fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: field.options == null
                      ? TextFormField(
                          controller: _controllers[field.key],
                          minLines: field.lines > 1
                              ? (field.lines < 3 ? field.lines : 3)
                              : null,
                          maxLines: field.lines,
                          readOnly: _dated(field),
                          onTap: _dated(field) ? () => _pickDate(field) : null,
                          keyboardType: field.kind == FieldKind.number
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                )
                              : null,
                          decoration: InputDecoration(
                            labelText: translate(context, field.label),
                            suffixIcon: _dated(field)
                                ? Icon(
                                    field.kind == FieldKind.time
                                        ? Icons.schedule_rounded
                                        : Icons.event_outlined,
                                  )
                                : null,
                          ),
                          validator: (value) => _check(field, value),
                        )
                      : DropdownButtonFormField<String>(
                          initialValue:
                              field.options!.containsKey(field.initial)
                              ? field.initial
                              : null,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: translate(context, field.label),
                          ),
                          items: [
                            if (field.optional)
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Aucun'),
                              ),
                            for (final entry in field.options!.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(
                                  translate(context, entry.value),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              _values[field.key] = value ?? '',
                          validator: (value) =>
                              !field.optional &&
                                  (value == null || value.isEmpty)
                              ? 'Choisissez une valeur'
                              : null,
                        ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(translate(context, 'Annuler')),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          for (final field in widget.fields) {
            final controller = _controllers[field.key];
            if (controller == null || _dated(field)) continue;
            final text = controller.text.trim();
            _values[field.key] = field.kind == FieldKind.number
                ? text.replaceAll(',', '.')
                : text;
          }
          Navigator.pop(context, Map<String, String>.from(_values));
        },
        child: Text(translate(context, 'Valider')),
      ),
    ],
  );
}
