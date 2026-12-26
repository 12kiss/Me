import 'package:material_ui/material_ui.dart';

import '../config/supabase_config.dart';
import '../screens/school_chat_page.dart';
import 'nuit.dart';

/// Les groupes de classe, sous les groupes personnels.
class SchoolGroups extends StatefulWidget {
  const SchoolGroups({super.key});

  @override
  State<SchoolGroups> createState() => _SchoolGroupsState();
}

class _SchoolGroupsState extends State<SchoolGroups> {
  late Future<List<Map<String, dynamic>>> _classes = _load();

  /// La base ne renvoie que les classes de la personne.
  Future<List<Map<String, dynamic>>> _load() => supabase
      .from('school_classes')
      .select('id, school_id, name')
      .order('name')
      .limit(100);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const GlowTitle('École et cours', size: 18),
        const SizedBox(height: 6),
        FutureBuilder(
          future: _classes,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return GlowRow(
                icon: Icons.cloud_off_rounded,
                color: Nuit.rouge,
                title: 'Chargement impossible',
                subtitle: 'Toucher pour réessayer',
                onTap: () => setState(() => _classes = _load()),
              );
            }
            final rows = snapshot.data!;
            if (rows.isEmpty) {
              return const GlowRow(
                icon: Icons.lock_rounded,
                color: Nuit.violet,
                title: 'Aucun accès pour le moment',
                subtitle: 'Ton école doit valider ton inscription',
              );
            }
            return Column(
              children: [
                for (final c in rows)
                  GlowRow(
                    icon: Icons.school_rounded,
                    color: Nuit.of(c['name'].toString()),
                    title: c['name'].toString(),
                    subtitle: 'Groupe de classe',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SchoolChatPage(
                          school: c['school_id'].toString(),
                          classId: c['id'].toString(),
                          title: c['name'].toString(),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}
