import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_update_service.dart';
import 'nuit.dart';

/// À l'ouverture, cherche une version plus récente et la propose.
/// Le téléchargement attend un accord : il peut coûter cher en données mobiles.
Future<void> offerUpdate(BuildContext context) async {
  if (kIsWeb || !(Platform.isAndroid || Platform.isWindows)) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final last = DateTime.fromMillisecondsSinceEpoch(
      prefs.getInt('colombe_update_check') ?? 0,
    );
    if (DateTime.now().difference(last) < const Duration(hours: 6)) return;
    final info = await AppUpdateService.checkForUpdates();
    await prefs.setInt(
      'colombe_update_check',
      DateTime.now().millisecondsSinceEpoch,
    );
    if (!info.isUpdateAvailable || !context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => UpdateSheet(info: info),
    );
  } catch (_) {
    // Sans réseau, on cherchera à la prochaine ouverture.
  }
}

class UpdateSheet extends StatefulWidget {
  const UpdateSheet({super.key, required this.info});
  final AppUpdateInfo info;

  @override
  State<UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<UpdateSheet> {
  double? _progress;
  bool _busy = false;
  String? _problem;

  Future<void> _install() async {
    setState(() {
      _busy = true;
      _progress = 0;
      _problem = null;
    });
    try {
      final file = await AppUpdateService.downloadUpdate(
        widget.info,
        onProgress: (received, total) {
          final value = total <= 0 ? 0.0 : (received / total).clamp(0.0, 1.0);
          if (mounted && (value - (_progress ?? 0) > .01 || value == 1)) {
            setState(() => _progress = value);
          }
        },
      );
      if (Platform.isWindows) {
        await AppUpdateService.startWindowsUpdate(file);
      } else {
        await AppUpdateService.openAndroidInstaller(file);
        if (mounted) Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = 'La mise à jour n’a pas pu se faire. Vérifie la connexion puis réessaie.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const GlowIcon(
            Icons.rocket_launch_rounded,
            color: Nuit.violet,
            size: 74,
          ),
          const SizedBox(height: 14),
          GlowTitle('COLOMBE ${widget.info.latestVersion}', size: 24),
          const SizedBox(height: 6),
          Text(
            'Une nouvelle version est prête (${(widget.info.sizeBytes / 1048576).ceil()} Mo).',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          if (_busy) ...[
            LinearProgressIndicator(
              value: _progress,
              minHeight: 9,
              borderRadius: BorderRadius.circular(9),
              color: Nuit.aqua,
            ),
            const SizedBox(height: 8),
            Text('${((_progress ?? 0) * 100).round()} %'),
          ] else ...[
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  _problem!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFFF9BC2)),
                ),
              ),
            EnvolButton(label: 'Mettre à jour', onPressed: _install),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Plus tard'),
            ),
          ],
        ],
      ),
    ),
  );
}
