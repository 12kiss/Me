import 'package:material_ui/material_ui.dart';

/// Chiffres en direct : connectés, pays et activité des enseignants.
class LiveDashboard extends StatelessWidget {
  const LiveDashboard({super.key, required this.data});
  final Map<String, dynamic> data;

  List<Map<String, dynamic>> _rows(String key) => [
    for (final row in data[key] as List? ?? const [])
      Map<String, dynamic>.from(row as Map),
  ];

  @override
  Widget build(BuildContext context) {
    final countries = _rows('countries');
    final teachers = _rows('teachers');
    final online = countries.where((c) => (c['online'] as num) > 0).length;
    final most = countries.fold<num>(
      1,
      (max, c) => (c['accounts'] as num) > max ? c['accounts'] as num : max,
    );
    Widget title(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 22, 0, 8),
      child: Text(
        text,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Figure('Personnes connectées', data['online'], 'Depuis 5 minutes'),
            _Figure('Pays connectés', online, 'Depuis 5 minutes'),
            _Figure('Actifs', data['today'], 'En 24 heures'),
            _Figure('Comptes', data['accounts'], 'Au total'),
          ],
        ),
        title('Pays'),
        if (countries.isEmpty)
          const Text('Personne n’a encore indiqué son pays dans son compte.'),
        for (final country in countries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(width: 120, child: Text(country['name'].toString())),
                Expanded(
                  child: LinearProgressIndicator(
                    value: (country['accounts'] as num) / most,
                    minHeight: 12,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(width: 12),
                Text('${country['online']} / ${country['accounts']}'),
              ],
            ),
          ),
        title('Classement des enseignants'),
        const Text(
          '30 derniers jours. 2 points par cours ou devoir publié, 1 point par copie corrigée. Ce score mesure l’activité, pas la qualité de l’enseignement.',
        ),
        if (teachers.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Aucun enseignant n’est encore rattaché à une école.'),
          ),
        for (final teacher in teachers)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(child: Text('${teacher['rank']}')),
            title: Text(teacher['name'].toString()),
            subtitle: Text(
              '${teacher['school']} · ${teacher['published']} publiés, ${teacher['graded']} corrigés',
            ),
            trailing: Text(
              '${teacher['points']}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        const Divider(height: 36),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, this.note);
  final String label;
  final Object? value;
  final String note;

  @override
  Widget build(BuildContext context) => Container(
    width: 164,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      color: Theme.of(context).colorScheme.surface,
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        Text(
          '${value ?? 0}',
          style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold),
        ),
        Text(note, style: const TextStyle(fontSize: 13)),
      ],
    ),
  );
}
