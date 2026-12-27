import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/nuit.dart';

/// Pourquoi l'écran n'a pas pu être partagé, en mots simples.
String screenProblem(Object error) =>
    '$error'.contains(
      RegExp('NotAllowed|permission|denied', caseSensitive: false),
    )
    ? 'Tu n’as pas autorisé le partage de l’écran.'
    : 'Le partage d’écran ne marche pas ici. Essaie avec l’application Android ou un ordinateur.';

/// Partager son écran, sur chaque appareil à sa façon.
class ScreenShare {
  static const _channel = MethodChannel('colombe/screen');

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _desktop =>
      !kIsWeb &&
      const {
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      }.contains(defaultTargetPlatform);

  /// Rend l'écran choisi, ou null si la personne a renoncé.
  static Future<MediaStream?> open(BuildContext context) async {
    final Object video;
    if (_desktop) {
      final id = await _choose(context);
      if (id == null) return null;
      video = {
        'deviceId': {'exact': id},
        'mandatory': {'frameRate': 15.0},
      };
    } else {
      video = {'frameRate': 15};
    }
    if (_android) {
      // Android veut l'accord d'abord, puis l'avis visible, puis l'image.
      if (!await Helper.requestCapturePermission()) return null;
      await _channel.invokeMethod<bool>('start');
    }
    try {
      return await navigator.mediaDevices.getDisplayMedia({
        'video': video,
        'audio': false,
      });
    } catch (_) {
      await _hideNotice();
      rethrow;
    }
  }

  static Future<void> close(MediaStream? stream) async {
    if (stream == null) return;
    try {
      for (final track in stream.getTracks()) {
        await track.stop();
      }
      await stream.dispose();
    } catch (_) {
      // Déjà arrêté.
    }
    await _hideNotice();
  }

  static Future<void> _hideNotice() async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {
      // L'avis est déjà parti.
    }
  }

  /// Sur ordinateur : tout l'écran, ou une seule fenêtre.
  static Future<String?> _choose(BuildContext context) async {
    final sources = await desktopCapturer.getSources(
      types: [SourceType.Screen, SourceType.Window],
    );
    if (!context.mounted) return null;
    if (sources.isEmpty) throw StateError('écran');
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Que veux-tu montrer ?'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, source) in sources.indexed)
                  GlowRow(
                    icon: source.type == SourceType.Screen
                        ? Icons.desktop_windows_rounded
                        : Icons.web_asset_rounded,
                    color: Nuit.at(i),
                    title: source.type == SourceType.Screen
                        ? (sources
                                      .where((s) => s.type == SourceType.Screen)
                                      .length >
                                  1
                              ? 'Écran ${i + 1}'
                              : 'Tout l’écran')
                        : source.name,
                    onTap: () => Navigator.pop(context, source.id),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
        ],
      ),
    );
  }
}
