import 'package:material_ui/material_ui.dart';

import '../config/supabase_config.dart';
import '../services/contact_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart';
import '../widgets/student_life.dart' show LifeLoader, LifeRow;
import 'contact_pages.dart' show askContactMessage;

const proStates = {
  'pending': 'En vérification',
  'verified': 'Vérifié',
  'refused': 'À corriger',
};

/// Profil Pro : les enseignants vérifiés, et le mien.
class ProPage extends StatelessWidget {
  const ProPage({super.key});

  Future<List<LifeRow>> _load() async =>
      List<LifeRow>.from(await supabase.rpc('colombe_pro_directory') as List);

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Profil Pro',
    child: Column(
      children: [
        GlowRow(
          icon: Icons.star_rounded,
          color: Nuit.orange,
          title: 'Mon Profil Pro',
          subtitle: 'Pour les enseignants',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const MyProPage()),
          ),
        ),
        const SizedBox(height: 14),
        const GlowTitle('Enseignants vérifiés', size: 19),
        const SizedBox(height: 6),
        LifeLoader(
          load: _load,
          builder: (context, rows, _) => Column(
            children: [
              if (rows.isEmpty)
                const GlowRow(
                  icon: Icons.verified_rounded,
                  color: Nuit.violet,
                  title: 'Aucun enseignant vérifié pour le moment',
                ),
              for (final row in rows) ProCard(row: row),
            ],
          ),
        ),
      ],
    ),
  );
}

class ProCard extends StatelessWidget {
  const ProCard({super.key, required this.row, this.preview = false});
  final LifeRow row;
  final bool preview;

  Future<void> _write(BuildContext context) async {
    final name = row['name'].toString();
    final message = await askContactMessage(context, name);
    if (message == null || !context.mounted) return;
    try {
      await ContactService.request(row['user_id'].toString(), message);
      if (context.mounted) showMsg(context, 'Demande envoyée à $name.');
    } catch (error) {
      if (context.mounted) {
        showMsg(context, ContactService.friendlyError(error), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) => SpacePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ColombeAvatar(
              name: row['name'].toString(),
              photoUrl: row['avatar_url']?.toString(),
              design: (row['avatar_design'] as num?)?.toInt(),
              radius: 28,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          row['name'].toString(),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (!preview)
                        const Padding(
                          padding: EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.verified_rounded,
                            color: Nuit.aqua,
                            size: 19,
                            semanticLabel: 'Vérifié',
                          ),
                        ),
                    ],
                  ),
                  Text(
                    '${row['title']}${row['city'].toString().isEmpty ? '' : ' · ${row['city']}'}',
                    style: const TextStyle(color: Nuit.soft),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final subject in row['subjects'] as List)
              Chip(label: Text(subject.toString())),
          ],
        ),
        if (row['bio'].toString().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(row['bio'].toString()),
          ),
        if (!preview &&
            row['user_id'].toString() != supabase.auth.currentUser?.id)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: FilledButton.icon(
              onPressed: () => _write(context),
              icon: const Icon(Icons.chat_bubble_rounded),
              label: const Text('Demander un cours'),
            ),
          ),
      ],
    ),
  );
}

class MyProPage extends StatelessWidget {
  const MyProPage({super.key});

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Mon Profil Pro',
    child: LifeLoader(
      load: () => supabase
          .from('pro_profiles')
          .select()
          .eq('user_id', supabase.auth.currentUser!.id),
      builder: (context, rows, refresh) =>
          _ProForm(row: rows.firstOrNull, onChanged: refresh),
    ),
  );
}

class _ProForm extends StatefulWidget {
  const _ProForm({required this.row, required this.onChanged});
  final LifeRow? row;
  final VoidCallback onChanged;

  @override
  State<_ProForm> createState() => _ProFormState();
}

class _ProFormState extends State<_ProForm> {
  late final _title = TextEditingController(
    text: widget.row?['title']?.toString(),
  );
  late final _subjects = TextEditingController(
    text: ((widget.row?['subjects'] as List?) ?? const []).join(', '),
  );
  late final _city = TextEditingController(
    text: widget.row?['city']?.toString(),
  );
  late final _bio = TextEditingController(text: widget.row?['bio']?.toString());
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_title, _subjects, _city, _bio]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      showMsg(context, done);
      widget.onChanged();
    } catch (error) {
      if (mounted) {
        showMsg(
          context,
          '$error'.contains('pro_invalid')
              ? 'Écris ton métier et une à six matières.'
              : 'Action impossible. Vérifie la connexion.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.row?['status']?.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state != null)
          GlowRow(
            icon: state == 'verified'
                ? Icons.verified_rounded
                : Icons.hourglass_top_rounded,
            color: state == 'verified' ? Nuit.vert : Nuit.orange,
            title: proStates[state]!,
            subtitle: 'Une modification repasse par la vérification',
          )
        else
          const Text(
            'COLOMBE vérifie chaque profil avant de le montrer. C’est pour protéger les élèves.',
            style: TextStyle(color: Nuit.soft),
          ),
        const SizedBox(height: 14),
        TextField(
          controller: _title,
          maxLength: 80,
          decoration: const InputDecoration(
            labelText: 'Ton métier',
            helperText: 'Exemple : professeur de mathématiques',
          ),
        ),
        TextField(
          controller: _subjects,
          maxLength: 200,
          decoration: const InputDecoration(
            labelText: 'Matières',
            helperText: 'Sépare-les par une virgule',
          ),
        ),
        TextField(
          controller: _city,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Ville'),
        ),
        TextField(
          controller: _bio,
          maxLength: 600,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(labelText: 'Présente-toi'),
        ),
        const SizedBox(height: 8),
        EnvolButton(
          label: 'Envoyer pour vérification',
          busy: _busy,
          onPressed: _busy
              ? null
              : () => _run(
                  () => supabase.rpc(
                    'colombe_save_pro',
                    params: {
                      'p_title': _title.text.trim(),
                      'p_subjects': [
                        for (final s in _subjects.text.split(','))
                          if (s.trim().isNotEmpty) s.trim(),
                      ],
                      'p_city': _city.text.trim(),
                      'p_bio': _bio.text.trim(),
                    },
                  ),
                  'Profil envoyé.',
                ),
        ),
        if (state != null)
          TextButton(
            onPressed: _busy
                ? null
                : () => _run(
                    () => supabase.rpc('colombe_delete_pro'),
                    'Profil Pro retiré.',
                  ),
            child: const Text('Retirer mon Profil Pro'),
          ),
      ],
    );
  }
}
