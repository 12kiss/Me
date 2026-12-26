import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

/// La vidéo d'un statut. Là où l'appareil ne sait pas la lire ici (Windows),
/// un bouton l'ouvre dans le navigateur.
class StatusVideo extends StatefulWidget {
  const StatusVideo({
    super.key,
    required this.url,
    required this.onProgress,
    required this.onDone,
  });
  final String url;
  final ValueChanged<double> onProgress;
  final VoidCallback onDone;

  @override
  State<StatusVideo> createState() => _StatusVideoState();
}

class _StatusVideoState extends State<StatusVideo> {
  late final _video = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  bool _failed = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      await _video.initialize().timeout(const Duration(seconds: 20));
      if (!mounted) return;
      _video.addListener(_follow);
      setState(() {});
      await _video.play();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _follow() {
    final value = _video.value;
    if (!mounted || _done || !value.isInitialized) return;
    if (value.hasError) {
      setState(() => _failed = true);
      return;
    }
    final total = value.duration.inMilliseconds;
    if (total <= 0) return;
    widget.onProgress(value.position.inMilliseconds / total);
    if (value.isCompleted) {
      _done = true;
      widget.onDone();
    }
  }

  @override
  void dispose() {
    _video.removeListener(_follow);
    unawaited(_video.dispose().catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Center(
        child: FilledButton.icon(
          onPressed: () => launchUrl(
            Uri.parse(widget.url),
            mode: LaunchMode.externalApplication,
          ),
          icon: const Icon(Icons.play_circle_rounded),
          label: const Text('Ouvrir la vidéo'),
        ),
      );
    }
    if (!_video.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: AspectRatio(
          aspectRatio: _video.value.aspectRatio,
          child: VideoPlayer(_video),
        ),
      ),
    );
  }
}
