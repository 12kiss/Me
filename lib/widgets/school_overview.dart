import '../ui.dart';

import 'nuit.dart';

class SchoolOverview extends StatelessWidget {
  const SchoolOverview({
    super.key,
    required this.name,
    required this.classes,
    required this.members,
    required this.attendance,
    required this.pending,
    required this.days,
    required this.onDaysChanged,
    required this.onReview,
    required this.nameFor,
    this.measured,
  });

  /// Compté par la base ; sinon, compté ici sur les lignes reçues.
  final ({int present, int all})? measured;

  final String name;
  final List<Map<String, dynamic>> classes, members, attendance, pending;
  final int days;
  final ValueChanged<int> onDaysChanged;
  final ValueChanged<Map<String, dynamic>> onReview;
  final String Function(String) nameFor;

  @override
  Widget build(BuildContext context) {
    final cutoff = DateTime.now().subtract(Duration(days: days - 1));
    final firstDay = DateTime(cutoff.year, cutoff.month, cutoff.day);
    final records = attendance.where((r) {
      final day = DateTime.tryParse(r['day']?.toString() ?? '');
      return day != null &&
          !day.isBefore(firstDay) &&
          !day.isAfter(DateTime.now());
    }).toList();
    final all = measured?.all ?? records.length;
    final present =
        measured?.present ??
        records
            .where((r) => r['status'] == 'present' || r['status'] == 'late')
            .length;
    final rate = all == 0 ? null : present / all;
    final students = members.where((r) => r['role'] == 'student').length;
    final teachers = members.where((r) => r['role'] == 'teacher').length;
    final metrics = [
      ('Élèves', '$students', Icons.school_outlined),
      ('Enseignants', '$teachers', Icons.people_outline),
      ('Classes', '${classes.length}', Icons.class_outlined),
      (
        'Présences',
        rate == null ? '—' : '${(rate * 100).round()} %',
        Icons.event_available_outlined,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6D28D9), Color(0xFFBE185D)],
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ESPACE ÉCOLE',
                style: TextStyle(
                  color: Color(0xFFFDE68A),
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'Vue d’ensemble de l’établissement',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Indicateurs',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            DropdownButton<int>(
              value: days,
              items: const [
                DropdownMenuItem(value: 7, child: Text('7 jours')),
                DropdownMenuItem(value: 30, child: Text('30 jours')),
              ],
              onChanged: (value) {
                if (value != null) onDaysChanged(value);
              },
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 700 ? 4 : 2;
            final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final metric in metrics)
                  SizedBox(
                    width: width,
                    child: GlowCard(
                      margin: EdgeInsets.zero,
                      color: Nuit.at(metrics.indexOf(metric)),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GlowIcon(
                              metric.$3,
                              color: Nuit.at(metrics.indexOf(metric)),
                              size: 38,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              metric.$2,
                              style: const TextStyle(
                                fontSize: 25,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(metric.$1),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Suivi des présences',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (rate != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: rate,
                      minHeight: 10,
                      color: Nuit.aqua,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$all présences enregistrées sur $days jours, retards inclus.',
                  ),
                ] else
                  Text('Aucune présence enregistrée sur $days jours.'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Demandes à traiter · ${pending.length}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (pending.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text('Aucune demande en attente.'),
                ),
              for (final request in pending)
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text(nameFor(request['user_id'].toString())),
                  subtitle: const Text('En attente'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => onReview(request),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'Gestion de l’établissement',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}
