import '../ui.dart';

import '../services/campus.dart';

/// Une liste où l'on choisit une classe, une matière ou une période.
class SchoolChoice extends StatelessWidget {
  const SchoolChoice({
    super.key,
    required this.label,
    required this.rows,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final List<Line> rows;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 8),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label $value ${rows.length}'),
      initialValue: rows.any((r) => r['id'] == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: tr(label)),
      items: [
        for (final row in rows)
          DropdownMenuItem(
            value: row['id'].toString(),
            child: Text.user(
              row['name'].toString(),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    ),
  );
}

/// Les classes de l'année en cours d'abord ; une ancienne porte son année.
List<Line> namedClasses(List<Line> classes) => [
  for (final c in classes)
    if (c['current'] == true) c,
  for (final c in classes)
    if (c['current'] != true) {...c, 'name': '${c['name']} · ${c['year']}'},
];

/// La période d'aujourd'hui, sinon la dernière commencée, dans cette année.
String? currentTerm(List<Line> terms, Object? year, String today) {
  final mine = terms.where((t) => t['year_id'] == year).toList();
  final started = mine.where(
    (t) => t['starts_on'].toString().compareTo(today) <= 0,
  );
  return (started.isEmpty ? mine.firstOrNull : started.last)?['id']?.toString();
}
