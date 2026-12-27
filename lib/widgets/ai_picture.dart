import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/colombe_ai_service.dart';
import '../services/device_files.dart';
import 'media_content.dart';
import 'nuit.dart';

/// Une image demandée à l'assistant. Elle vit avec le message, pas avec l'écran.
class AiPicture extends ChangeNotifier {
  AiPicture(this.wish, {this.draw = ColombeAiService.draw});
  final String wish;
  final Future<({Uint8List bytes, int left})> Function(String) draw;
  late final name = 'COLOMBE IA ${DateTime.now().millisecondsSinceEpoch}.jpg';

  Uint8List? bytes;
  int left = 0;
  String? problem;

  /// Une nouvelle tentative a un sens : la panne peut être passagère.
  bool canRetry = false;
  bool _busy = false;

  Future<void> start() async {
    if (_busy || bytes != null) return;
    _busy = true;
    problem = null;
    notifyListeners();
    try {
      final result = await draw(wish);
      bytes = result.bytes;
      left = result.left;
      unawaited(DeviceFiles.keep(name, name, result.bytes));
    } catch (error) {
      final text = '$error';
      canRetry = false;
      if (text.contains('image_limit_reached')) {
        problem = 'Tu as créé tes 3 images du jour. Reviens demain.';
      } else if (text.contains('image_pause')) {
        problem =
            'Beaucoup d’images ont été créées aujourd’hui. Reviens demain.';
      } else if (text.contains('daily_limit_reached')) {
        problem = 'Tu as utilisé tes 30 questions du jour. Reviens demain.';
      } else if (text.contains('image_refused')) {
        problem = 'Je ne peux pas créer cette image. Essaie une autre idée.';
      } else {
        problem = 'L’image n’a pas pu être créée. Elle ne compte pas dans tes 3 images.';
        canRetry = true;
      }
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}

class AiPictureCard extends StatelessWidget {
  const AiPictureCard(this.picture, {super.key});
  final AiPicture picture;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: picture,
    builder: (context, _) {
      final bytes = picture.bytes;
      if (picture.problem case final problem?) {
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(problem, style: const TextStyle(color: Nuit.soft)),
              if (picture.canRetry)
                TextButton.icon(
                  onPressed: picture.start,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Réessayer'),
                ),
            ],
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 500),
                    child: bytes == null
                        ? const DecoratedBox(
                            key: ValueKey('attente'),
                            decoration: BoxDecoration(gradient: Nuit.carte),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(
                                    color: Colors.white,
                                  ),
                                  SizedBox(height: 14),
                                  Text(
                                    'COLOMBE dessine…',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : GestureDetector(
                            key: const ValueKey('image'),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => PhotoViewer(
                                  bytes: bytes,
                                  name: picture.name,
                                ),
                              ),
                            ),
                            child: Image.memory(
                              bytes,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              semanticLabel: picture.wish,
                            ),
                          ),
                  ),
                ),
              ),
            ),
            if (bytes != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Image créée par une IA · touche-la pour l’enregistrer · ${picture.left == 0 ? 'plus d’image aujourd’hui' : 'encore ${picture.left} aujourd’hui'}',
                  style: const TextStyle(fontSize: 12, color: Nuit.soft),
                ),
              ),
          ],
        ),
      );
    },
  );
}
