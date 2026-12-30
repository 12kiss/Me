import '../ui.dart';

import '../screens/gradebook_page.dart';
import '../screens/roll_page.dart';
import '../services/grades.dart';
import '../services/school_offline.dart';
import 'nuit.dart';

const keptHere =
    'Gardé sur cet appareil. COLOMBE l’envoie dès le retour d’Internet.';

/// « Enregistré », ou gardé ici en attendant Internet.
String savedWords(String done) =>
    SchoolOffline.waiting.value > 0 ? keptHere : done;

/// Ce qui attend Internet, et ce qui demande une décision.
class OfflineNote extends StatelessWidget {
  const OfflineNote({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      SchoolOffline.waiting,
      SchoolOffline.offline,
      SchoolOffline.refused,
    ]),
    builder: (context, _) {
      final n = SchoolOffline.waiting.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (SchoolOffline.offline.value || n > 0)
            GlowRow(
              icon: Icons.cloud_off_rounded,
              color: Nuit.orange,
              title: SchoolOffline.offline.value
                  ? 'Sans Internet : continuez'
                  : 'Envoi en cours',
              subtitle: n == 0
                  ? 'Ce que vous enregistrez sera gardé ici, puis envoyé.'
                  : 'En attente d’envoi : $n. Ne vous déconnectez pas.',
              onTap: SchoolOffline.flush,
            ),
          for (final op in SchoolOffline.refused.value)
            GlowRow(
              icon: Icons.rule_rounded,
              color: Nuit.rouge,
              title: op['label'].toString(),
              subtitle: op['refused'].toString(),
              onTap: () => _decide(context, op),
            ),
        ],
      );
    },
  );

  Future<void> _decide(BuildContext context, Map<String, dynamic> op) async {
    final send = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text.user(op['label'].toString()),
        content: Text(op['refused'].toString()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abandonner le mien'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              op['changed'] == true ? 'Envoyer quand même' : 'Réessayer',
            ),
          ),
        ],
      ),
    );
    if (send != null) {
      await SchoolOffline.decide(op['id'].toString(), send: send);
    }
  }
}

/// L'espace École ne s'ouvre pas : l'appel et les cotes restent possibles.
class OfflineSchools extends StatefulWidget {
  const OfflineSchools({super.key, required this.onRetry, this.school});
  final VoidCallback onRetry;
  final String? school;

  @override
  State<OfflineSchools> createState() => _OfflineSchoolsState();
}

class _OfflineSchoolsState extends State<OfflineSchools> {
  late final _ready = SchoolOffline.ready();

  void _open(Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _ready,
    builder: (context, found) => ListView(
      padding: EdgeInsets.symmetric(
        horizontal: sideRoom(context),
        vertical: 16,
      ),
      children: [
        GlowRow(
          icon: Icons.cloud_off_rounded,
          color: Nuit.rouge,
          title: 'Chargement impossible',
          subtitle: 'Vérifiez Internet, puis touchez pour réessayer.',
          onTap: widget.onRetry,
        ),
        const OfflineNote(),
        for (final e in (found.data ?? const <String, String>{}).entries)
          if (widget.school == null || widget.school == e.key) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
              child: Text.user(
                e.value,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            GlowRow(
              icon: Icons.fact_check_rounded,
              color: Nuit.vert,
              title: 'Faire l’appel',
              subtitle: 'Possible sans Internet',
              onTap: () => _open(RollPage(grades: Grades(e.key))),
            ),
            GlowRow(
              icon: Icons.edit_note_rounded,
              color: Nuit.violet,
              title: 'Cotation',
              subtitle: 'Possible sans Internet',
              onTap: () => _open(GradebookPage(grades: Grades(e.key))),
            ),
          ],
      ],
    ),
  );
}
