import 'package:material_ui/material_ui.dart';

import '../services/account_service.dart';
import '../widgets/nuit.dart';
import '../widgets/qr_code.dart';
import '../widgets/school_spaces.dart';

/// « Mon code » : le nom d'utilisateur à montrer pour être retrouvé.
class MyCodePage extends StatefulWidget {
  const MyCodePage({super.key, this.api = const SupabaseAccountApi()});
  final AccountApi api;

  @override
  State<MyCodePage> createState() => _MyCodePageState();
}

class _MyCodePageState extends State<MyCodePage> {
  late Future<AccountInfo> _info = widget.api.load();

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Mon code',
    child: FutureBuilder<AccountInfo>(
      future: _info,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return GlowRow(
            icon: Icons.cloud_off_rounded,
            color: Nuit.rouge,
            title: 'Chargement impossible',
            subtitle: 'Toucher pour réessayer',
            onTap: () => setState(() => _info = widget.api.load()),
          );
        }
        final username = snapshot.data!.username;
        if (username == null) {
          return const GlowRow(
            icon: Icons.alternate_email_rounded,
            color: Nuit.orange,
            title: 'Pas encore de code',
            subtitle:
                'Choisis ton nom d’utilisateur dans Profil, puis Mon compte.',
          );
        }
        return Column(
          children: [
            const SizedBox(height: 12),
            QrCode(data: '@$username'),
            const SizedBox(height: 16),
            SelectableText(
              '@$username',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'Montre-le pour que l’on te retrouve sur COLOMBE.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Nuit.soft),
            ),
          ],
        );
      },
    ),
  );
}
