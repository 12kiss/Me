import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';
import '../widgets/qr_code.dart';
import '../widgets/school_spaces.dart' show SpacePage;

const colombeWebAddress = 'https://colombeapp.com/app/';

/// Ouvrir COLOMBE sur un autre appareil. Le code ne contient que l'adresse
/// du site : photographié par quelqu'un d'autre, il n'ouvre pas le compte.
class AddDevicePage extends StatelessWidget {
  const AddDevicePage({super.key, required this.email});
  final String email;

  Widget _step(int number, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: Nuit.violet,
          child: Text(
            '$number',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(text),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Ajouter un appareil',
    child: Column(
      children: [
        const SizedBox(height: 4),
        const QrCode(data: colombeWebAddress),
        const SizedBox(height: 20),
        _step(
          1,
          'Sur l’autre appareil, scanne ce code, ou ouvre colombeapp.com/app',
        ),
        _step(
          2,
          email.isEmpty
              ? 'Connecte-toi avec la même adresse e-mail.'
              : 'Connecte-toi avec la même adresse : $email',
        ),
        _step(3, 'L’appareil apparaît ensuite dans ta liste.'),
        GlowRow(
          icon: Icons.copy_rounded,
          color: Nuit.cyan,
          title: 'Copier le lien',
          subtitle: 'colombeapp.com/app',
          onTap: () async {
            await Clipboard.setData(
              const ClipboardData(text: colombeWebAddress),
            );
            if (context.mounted) showMsg(context, 'Lien copié.');
          },
        ),
        const SizedBox(height: 8),
        const Text(
          'Ne donne jamais ton mot de passe à quelqu’un d’autre.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Nuit.soft),
        ),
      ],
    ),
  );
}
