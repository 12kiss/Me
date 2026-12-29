import '../services/media_service.dart';
import '../ui.dart';
import 'media_content.dart';
import 'nuit.dart';

/// Le son d'une leçon, dans la forme que le lecteur de vocaux connaît. Une
/// nouvelle version porte un autre nom : l'ancienne n'est jamais rejouée.
Map<String, dynamic>? lessonSound(Map<String, dynamic> row, String key) {
  final path = row[key]?.toString();
  if (path == null || path.isEmpty) return null;
  final stamp = path.split('/').last.split('_').first;
  return {
    'id': 'lecon_${row['id']}_$stamp',
    'media': {
      'kind': 'voice',
      'bucket': 'school-files',
      'path': path,
      'size': row['audio_size'] ?? 0,
      'duration_ms': row['audio_ms'] ?? 0,
      'wave': const <int>[],
    },
  };
}

/// Écouter, et garder dans l'appareil pour plus tard.
class LessonAudio extends StatefulWidget {
  const LessonAudio(
    this.sound, {
    super.key,
    this.title = 'Écouter la leçon',
    this.isLocal = MediaService.isLocal,
    this.load = MediaService.load,
  });
  final Map<String, dynamic> sound;
  final String title;
  final Future<bool> Function(Map<String, dynamic>) isLocal;
  final Future<Object?> Function(Map<String, dynamic>) load;

  @override
  State<LessonAudio> createState() => _LessonAudioState();
}

class _LessonAudioState extends State<LessonAudio> {
  bool _kept = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void didUpdateWidget(LessonAudio old) {
    super.didUpdateWidget(old);
    if (old.sound['id'] != widget.sound['id']) _look();
  }

  Future<void> _look() async {
    try {
      final kept = await widget.isLocal(widget.sound);
      if (mounted) setState(() => _kept = kept);
    } catch (_) {
      // L'écoute en ligne marche quand même.
    }
  }

  Future<void> _keep() async {
    setState(() => _busy = true);
    try {
      await widget.load(widget.sound);
      if (mounted) setState(() => _kept = true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Téléchargement impossible pour le moment.'),
          ),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => GlowCard(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        VoiceContent(
          key: ValueKey(widget.sound['id']),
          message: widget.sound,
          mine: false,
          prefetch: null,
        ),
        if (_kept)
          const Row(
            children: [
              Icon(Icons.offline_pin_rounded, size: 18, color: Nuit.bon),
              SizedBox(width: 6),
              Flexible(child: Text('Dans cet appareil : marche sans Internet')),
            ],
          )
        else
          TextButton.icon(
            onPressed: _busy ? null : _keep,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_rounded),
            label: const Text('Garder pour écouter sans Internet'),
          ),
      ],
    ),
  );
}
