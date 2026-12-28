import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../ui.dart';

import '../widgets/nuit.dart';
import 'shown_page.dart';

/// Pourquoi l'écran n'a pas pu être partagé, en mots simples.
String screenProblem(Object error) =>
    '$error'.contains(
      RegExp('NotAllowed|permission|denied', caseSensitive: false),
    )
    ? 'Tu n’as pas autorisé le partage de l’écran.'
    : 'Le partage d’écran ne marche pas ici. Essaie avec l’application Android ou un ordinateur.';

/// L'écran que COLOMBE IA regarde. Seule la dernière image compte.
class SharedScreen {
  SharedScreen._(this._stream);
  final MediaStream? _stream;
  Uint8List? _last;
  bool _closed = false;

  /// Rend l'écran partagé, ou null si la personne a renoncé.
  static Future<SharedScreen?> open(BuildContext context) async {
    if (ScreenShare._android) {
      final yes = await ScreenShare._channel.invokeMethod<bool>('watch');
      return yes == true ? SharedScreen._(null) : null;
    }
    final stream = await ScreenShare.open(context);
    return stream == null ? null : SharedScreen._(stream);
  }

  /// Ce que l'écran montre maintenant, ou null si le partage est fini.
  Future<Uint8List?> look() async {
    if (_closed) return null;
    if (_stream == null) {
      // La première image met un instant à arriver.
      for (var i = 0; i < 15; i++) {
        final seen = await ScreenShare._channel.invokeMethod<Uint8List>('look');
        if (seen != null) return _last = seen;
        if (_last != null) return null;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      return null;
    }
    try {
      return _last = await lookAt(_stream);
    } on TimeoutException {
      // Rien n'a bougé depuis la dernière image.
      return _last;
    }
  }

  void whenEnded(VoidCallback done) =>
      _stream?.getVideoTracks().firstOrNull?.onEnded = done;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await (_stream == null
        ? ScreenShare._hideNotice()
        : ScreenShare.close(_stream));
  }
}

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

  /// Demande l'accord, puis rend l'écran choisi (« '' » : le système choisit),
  /// ou null si la personne a renoncé. [finish] range l'avis à la fin.
  static Future<String?> prepare(BuildContext context) async {
    if (_desktop) return _choose(context);
    if (_android) {
      if (!await Helper.requestCapturePermission()) return null;
      await _channel.invokeMethod<bool>('start');
    }
    return '';
  }

  static Future<void> finish() => _hideNotice();

  /// L'écran reste allumé pendant un cours en direct.
  static Future<void> awake(bool on) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('awake', on);
    } catch (_) {
      // Une version plus ancienne ne connaît pas cette demande.
    }
  }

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
