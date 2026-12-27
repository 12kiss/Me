import 'dart:async';
import 'dart:typed_data';

import '../ui.dart';

import 'package:record/record.dart';

import '../services/device_files.dart';
import '../services/media_service.dart';
import '../services/voice_player.dart';
import '../utils/ui_helpers.dart';
import 'nuit.dart';

const _autoLoadBytes = 700 * 1024;

String sizeLabel(num bytes) => bytes < 1048576
    ? '${(bytes / 1024).ceil()} Ko'
    : '${(bytes / 1048576).toStringAsFixed(1).replaceAll('.', ',')} Mo';

/// La photo d'un message. Les grandes photos attendent un toucher, pour économiser la connexion.
class PhotoContent extends StatefulWidget {
  const PhotoContent({
    super.key,
    required this.message,
    this.preview,
    this.load = MediaService.load,
    this.isLocal = MediaService.isLocal,
  });
  final Map<String, dynamic> message;
  final Uint8List? preview;
  final Future<Uint8List> Function(Map<String, dynamic>) load;
  final Future<bool> Function(Map<String, dynamic>) isLocal;

  @override
  State<PhotoContent> createState() => _PhotoContentState();
}

class _PhotoContentState extends State<PhotoContent> {
  Uint8List? _bytes;
  bool _loading = false;
  String? _problem;

  Map<String, dynamic> get _media =>
      MediaService.of(widget.message) ?? const {};

  @override
  void initState() {
    super.initState();
    _bytes = widget.preview;
    if (_bytes == null) unawaited(_start());
  }

  Future<void> _start() async {
    final size = _media['size'] as num? ?? 0;
    if (size <= _autoLoadBytes || await widget.isLocal(widget.message)) {
      await _load();
    }
  }

  Future<void> _load() async {
    if (!mounted || _loading) return;
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      final bytes = await widget.load(widget.message);
      if (mounted) setState(() => _bytes = bytes);
    } on MediaGone {
      if (mounted) {
        setState(
          () => _problem = 'Cette photo est restée dans un autre appareil.',
        );
      }
    } catch (_) {
      if (mounted) setState(() => _problem = 'Toucher pour réessayer');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = (_media['width'] as num? ?? 4).toDouble();
    final height = (_media['height'] as num? ?? 3).toDouble();
    final bytes = _bytes;
    return Semantics(
      label: tr('Photo'),
      image: true,
      button: true,
      child: GestureDetector(
        onTap: bytes == null
            ? _load
            : () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PhotoViewer(
                    bytes: bytes,
                    name: DeviceFiles.mediaName(
                      widget.message['id'].toString(),
                      MediaService.extensionOf(_media),
                    ),
                  ),
                ),
              ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300, maxHeight: 340),
            child: AspectRatio(
              aspectRatio: (width / height).clamp(.55, 2.2),
              child: bytes != null
                  ? Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      cacheWidth: 900,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) =>
                          const Center(child: Icon(Icons.broken_image)),
                    )
                  : ColoredBox(
                      color: Colors.black26,
                      child: Center(
                        child: _loading
                            ? const CircularProgressIndicator()
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.download_rounded,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(height: 6),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    child: Text(
                                      _problem ??
                                          sizeLabel(
                                            _media['size'] as num? ?? 0,
                                          ),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class PhotoViewer extends StatelessWidget {
  const PhotoViewer({
    super.key,
    required this.bytes,
    this.name = 'COLOMBE Photo.jpg',
  });
  final String name;
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: const Text('Photo'),
      actions: [
        IconButton(
          tooltip: tr('Enregistrer dans mon appareil'),
          icon: const Icon(Icons.download_rounded),
          onPressed: () async {
            String? place;
            try {
              place = await DeviceFiles.save(name, bytes);
            } catch (_) {
              place = null;
            }
            if (context.mounted) {
              showMsg(
                context,
                place == null
                    ? 'Enregistrement impossible. Autorise l’accès aux fichiers.'
                    : 'Enregistré dans ton appareil : $place.',
                isError: place == null,
              );
            }
          },
        ),
      ],
    ),
    body: InteractiveViewer(
      maxScale: 5,
      child: SizedBox.expand(child: Image.memory(bytes, fit: BoxFit.contain)),
    ),
  );
}

/// Aperçu avant l'envoi, avec une légende. Renvoie la légende, ou null si annulé.
class PhotoPreviewPage extends StatefulWidget {
  const PhotoPreviewPage({super.key, required this.bytes});
  final Uint8List bytes;

  @override
  State<PhotoPreviewPage> createState() => _PhotoPreviewPageState();
}

class _PhotoPreviewPageState extends State<PhotoPreviewPage> {
  final _caption = TextEditingController();

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Envoyer cette photo ?')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Image.memory(
                widget.bytes,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Center(child: Text('Photo illisible.')),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _caption,
                    maxLength: 1000,
                    minLines: 1,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: tr('Ajouter une légende'),
                      counterText: tr(''),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                IconButton.filled(
                  tooltip: tr('Envoyer la photo'),
                  onPressed: () => Navigator.pop(context, _caption.text.trim()),
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class VoiceContent extends StatefulWidget {
  const VoiceContent({
    super.key,
    required this.message,
    required this.mine,
    this.prefetch = MediaService.load,
  });
  final Map<String, dynamic> message;
  final bool mine;
  final Future<Uint8List> Function(Map<String, dynamic>)? prefetch;

  @override
  State<VoiceContent> createState() => _VoiceContentState();
}

class _VoiceContentState extends State<VoiceContent> {
  final _player = VoicePlayer.instance;

  Map<String, dynamic> get _media =>
      MediaService.of(widget.message) ?? const {};
  bool get _pending => widget.message['delivery_state'] == 'pending';
  Duration get _total =>
      Duration(milliseconds: (_media['duration_ms'] as num? ?? 0).toInt());

  @override
  void initState() {
    super.initState();
    final small = (_media['size'] as num? ?? 0) <= _autoLoadBytes;
    if (!_pending && small && widget.prefetch != null) {
      unawaited(
        widget.prefetch!(widget.message).then((_) {}, onError: (Object _) {}),
      );
    }
  }

  Future<void> _toggle() async {
    try {
      await _player.toggle(widget.message);
    } on MediaGone {
      if (mounted) {
        showMsg(
          context,
          'Ce vocal est resté dans un autre appareil.',
          isError: true,
        );
      }
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Lecture impossible pour le moment.', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = widget.mine ? Colors.white : Nuit.fort;
    final bars = [
      for (final value in _media['wave'] as List? ?? const [])
        (value as num).toDouble(),
    ];
    return ListenableBuilder(
      listenable: _player,
      builder: (context, _) {
        final active = _player.messageId == widget.message['id'];
        final position = active ? _player.position : Duration.zero;
        final progress = _total.inMilliseconds == 0
            ? 0.0
            : (position.inMilliseconds / _total.inMilliseconds).clamp(0.0, 1.0);
        return SizedBox(
          width: 260,
          child: Row(
            children: [
              IconButton(
                tooltip: tr(active && _player.playing ? 'Pause' : 'Écouter'),
                onPressed: _pending || (active && _player.loading)
                    ? null
                    : _toggle,
                icon: active && _player.loading
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        active && _player.playing
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_fill_rounded,
                        size: 38,
                        color: ink,
                      ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: active
                        ? (tap) => _player.seek(
                            _total * (tap.localPosition.dx / box.maxWidth),
                          )
                        : null,
                    child: SizedBox(
                      height: 40,
                      child: CustomPaint(
                        painter: _WavePainter(
                          bars.isEmpty ? List.filled(32, 20) : bars,
                          progress,
                          ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (active && _player.playing)
                TextButton(
                  onPressed: _player.nextSpeed,
                  style: TextButton.styleFrom(
                    foregroundColor: ink,
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.zero,
                  ),
                  child: Text(
                    '×${_player.speed == 1.5 ? '1,5' : _player.speed.round()}',
                  ),
                )
              else
                SizedBox(
                  width: 44,
                  child: Text(
                    clockLabel(
                      active && position > Duration.zero ? position : _total,
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ink, fontSize: 13),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.bars, this.progress, this.color);
  final List<double> bars;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / bars.length;
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (step * .55).clamp(1.5, 4);
    for (var i = 0; i < bars.length; i++) {
      final half = (size.height * .46 * bars[i] / 100).clamp(1.5, size.height);
      final x = step * (i + .5);
      paint.color = color.withValues(
        alpha: (i + .5) / bars.length <= progress ? 1 : .42,
      );
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.progress != progress || old.color != color || old.bars != bars;
}

/// Remplace la zone d'écriture pendant l'enregistrement.
class VoiceRecorderBar extends StatefulWidget {
  const VoiceRecorderBar({
    super.key,
    required this.path,
    required this.onDone,
    required this.onCancel,
  });

  /// Emplacement temporaire du fichier (vide dans un navigateur).
  final Future<String> Function(String extension) path;
  final ValueChanged<OutgoingMedia> onDone;
  final ValueChanged<String?> onCancel;

  @override
  State<VoiceRecorderBar> createState() => _VoiceRecorderBarState();
}

class _VoiceRecorderBarState extends State<VoiceRecorderBar> {
  final _recorder = AudioRecorder();
  final _watch = Stopwatch();
  final List<double> _levels = [];
  StreamSubscription<Amplitude>? _amplitude;
  Timer? _tick;
  bool _started = false;
  bool _finishing = false;
  String _contentType = 'audio/mp4';

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await VoicePlayer.instance.stop();
      if (!await _recorder.hasPermission()) {
        if (mounted) {
          widget.onCancel(
            'Autorisez le micro dans les réglages du téléphone pour enregistrer un vocal.',
          );
        }
        return;
      }
      final aac = await _recorder.isEncoderSupported(AudioEncoder.aacLc);
      if (!aac) _contentType = 'audio/webm';
      final path = await widget.path(aac ? 'm4a' : 'webm');
      if (!mounted) return;
      await _recorder.start(
        RecordConfig(
          encoder: aac ? AudioEncoder.aacLc : AudioEncoder.opus,
          bitRate: 32000,
          sampleRate: 44100,
          numChannels: 1,
          noiseSuppress: true,
        ),
        path: path,
      );
      if (!mounted) return;
      _watch.start();
      _amplitude = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 120))
          .listen((value) => _levels.add(value.current));
      _tick = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (_watch.elapsed >= maxVoiceDuration) unawaited(_finish());
        if (mounted) setState(() {});
      });
      setState(() => _started = true);
    } catch (_) {
      if (mounted) {
        widget.onCancel('Le micro n’est pas disponible sur cet appareil.');
      }
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_amplitude?.cancel());
    unawaited(_close());
    super.dispose();
  }

  Future<void> _close() async {
    try {
      if (!_finishing) await _recorder.cancel();
      await _recorder.dispose();
    } catch (_) {
      // L'enregistreur est déjà fermé.
    }
  }

  Future<void> _finish() async {
    if (_finishing || !_started) return;
    if (_watch.elapsed < const Duration(seconds: 1)) {
      widget.onCancel('Vocal trop court.');
      return;
    }
    setState(() => _finishing = true);
    _watch.stop();
    _tick?.cancel();
    try {
      final path = await _recorder.stop();
      if (path == null) throw StateError('Aucun son enregistré.');
      final bytes = await readRecording(path);
      if (!mounted) return;
      widget.onDone(
        OutgoingMedia(
          kind: 'voice',
          bytes: bytes,
          contentType: _contentType,
          durationMs: _watch.elapsedMilliseconds,
          wave: waveFrom(_levels),
        ),
      );
    } catch (_) {
      if (mounted) widget.onCancel('Enregistrement impossible. Réessayez.');
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Annuler le vocal'),
            onPressed: _finishing ? null : () => widget.onCancel(null),
            icon: const Icon(Icons.delete_outline_rounded, color: Nuit.fort),
          ),
          const Icon(Icons.fiber_manual_record, color: Color(0xFFFF6B6B)),
          const SizedBox(width: 8),
          Text(
            clockLabel(_watch.elapsed),
            style: const TextStyle(color: Nuit.fort, fontSize: 17),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 40,
              child: _levels.isEmpty
                  ? null
                  : CustomPaint(
                      painter: _WavePainter(
                        [
                          for (final bar in waveFrom(
                            _levels.length > 40
                                ? _levels.sublist(_levels.length - 40)
                                : _levels,
                            bars: 40,
                          ))
                            bar.toDouble(),
                        ],
                        1,
                        Nuit.aqua,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          CircleAvatar(
            radius: 23,
            backgroundColor: const Color(0xFF0FA3B8),
            child: IconButton(
              tooltip: tr('Envoyer le vocal'),
              onPressed: _started && !_finishing ? _finish : null,
              icon: const Icon(Icons.send, color: Colors.white, size: 20),
            ),
          ),
        ],
      ),
    ),
  );
}
