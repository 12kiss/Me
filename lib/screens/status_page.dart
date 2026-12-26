import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/media_service.dart';
import '../services/status_service.dart';
import '../services/voice_player.dart';
import '../widgets/status_video.dart';
import '../utils/ui_helpers.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/media_content.dart';
import '../widgets/nuit.dart';

const _maxBytes = 10 * 1024 * 1024;

class StatusPage extends StatefulWidget {
  const StatusPage({super.key});

  @override
  State<StatusPage> createState() => _StatusPageState();
}

class _StatusPageState extends State<StatusPage> {
  final _text = TextEditingController();
  List<StatusThread> _threads = const [];
  bool _loading = true;
  bool _sending = false;
  bool _recording = false;
  String? _error;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    unawaited(StatusService.clean());
    unawaited(_load());
    _refresh = Timer.periodic(const Duration(seconds: 60), (_) => _load());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final threads = await StatusService.load();
      if (!mounted) return;
      setState(() {
        _threads = threads;
        _error = null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Impossible de charger les statuts. Vérifiez la connexion.';
      });
    }
  }

  Future<bool> _publish(Future<void> Function() action) async {
    if (_sending) return false;
    setState(() => _sending = true);
    try {
      await action();
      if (mounted) showMsg(context, 'Statut publié pour 24 heures.');
      await _load();
      return true;
    } catch (error) {
      if (mounted) {
        showMsg(context, StatusService.friendlyError(error), isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _publishText() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    final done = await _publish(
      () => StatusService.publish(kind: 'text', body: text),
    );
    if (done && mounted) _text.clear();
  }

  Future<void> _publishPhoto() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      final caption = await Navigator.push<String>(
        context,
        MaterialPageRoute(builder: (_) => PhotoPreviewPage(bytes: bytes)),
      );
      if (caption == null || !mounted) return;
      await _publish(() async {
        final photo = await preparePhoto(bytes);
        await StatusService.publish(
          kind: 'photo',
          body: caption.length > 300 ? caption.substring(0, 300) : caption,
          bytes: photo.bytes,
          contentType: photo.contentType,
        );
      });
    } catch (_) {
      if (mounted) showMsg(context, 'Photo illisible.', isError: true);
    }
  }

  Future<void> _publishVideo() async {
    try {
      final picked = await ImagePicker().pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(minutes: 1),
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      final type = videoType(bytes);
      if (type == null) {
        showMsg(context, 'Choisis une vidéo MP4, MOV ou WebM.', isError: true);
        return;
      }
      if (bytes.lengthInBytes > 20 * 1024 * 1024) {
        showMsg(context, 'La vidéo doit faire 20 Mo maximum.', isError: true);
        return;
      }
      await _publish(
        () => StatusService.publish(
          kind: 'video',
          bytes: bytes,
          contentType: type,
        ),
      );
    } catch (_) {
      if (mounted) showMsg(context, 'Vidéo illisible.', isError: true);
    }
  }

  Future<void> _publishMusic() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['mp3', 'm4a', 'aac', 'wav'],
      );
      if (files.isEmpty) return;
      final file = files.single;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.lengthInBytes > _maxBytes) {
        showMsg(context, 'La musique doit faire 10 Mo maximum.', isError: true);
        return;
      }
      final title = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
      await _publish(
        () => StatusService.publish(
          kind: 'music',
          body: title.length > 80 ? title.substring(0, 80) : title,
          bytes: bytes,
          contentType: switch ((file.extension ?? '').toLowerCase()) {
            'mp3' => 'audio/mpeg',
            'wav' => 'audio/wav',
            'aac' => 'audio/aac',
            _ => 'audio/mp4',
          },
        ),
      );
    } catch (_) {
      if (mounted) showMsg(context, 'Musique illisible.', isError: true);
    }
  }

  Future<String> _voicePath(String extension) async {
    if (kIsWeb) return '';
    final file = await MediaStore.file('statut_vocal', extension);
    await file!.parent.create(recursive: true);
    return file.path;
  }

  void _voiceDone(OutgoingMedia media) {
    setState(() => _recording = false);
    unawaited(
      _publish(
        () => StatusService.publish(
          kind: 'voice',
          bytes: media.bytes,
          contentType: media.contentType,
          durationMs: media.durationMs,
        ),
      ),
    );
  }

  Future<void> _open(StatusThread thread) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => StatusViewerPage(thread: thread)),
    );
    if (mounted) await _load();
  }

  Widget _add(IconData icon, Color color, String label, VoidCallback onTap) =>
      Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _sending ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                GlowIcon(icon, color: color),
                const SizedBox(height: 6),
                Text(label, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const GlowTitle('Statuts'),
      actions: [
        IconButton(
          tooltip: 'Actualiser',
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Row(
                children: [
                  _add(
                    Icons.photo_camera_rounded,
                    Nuit.rose,
                    'Photo',
                    _publishPhoto,
                  ),
                  _add(
                    Icons.movie_rounded,
                    Nuit.violet,
                    'Vidéo',
                    _publishVideo,
                  ),
                  _add(
                    Icons.music_note_rounded,
                    Nuit.orange,
                    'Musique',
                    _publishMusic,
                  ),
                  _add(
                    Icons.mic_rounded,
                    Nuit.vert,
                    'Voix',
                    () => setState(() => _recording = true),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_recording)
                VoiceRecorderBar(
                  path: _voicePath,
                  onDone: _voiceDone,
                  onCancel: (problem) {
                    setState(() => _recording = false);
                    if (problem != null) {
                      showMsg(context, problem, isError: true);
                    }
                  },
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _text,
                        maxLength: 300,
                        minLines: 1,
                        maxLines: 3,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          hintText: 'Écris ton statut…',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    RoundAction(
                      icon: Icons.send_rounded,
                      color: Nuit.cyan,
                      tooltip: 'Publier',
                      busy: _sending,
                      size: 48,
                      onPressed: _publishText,
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              const Text(
                'Visible 24 heures, seulement par les personnes avec qui tu discutes en privé.',
                style: TextStyle(fontSize: 13, color: Nuit.soft),
              ),
              const SizedBox(height: 10),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                GlowRow(
                  icon: Icons.cloud_off_rounded,
                  color: Nuit.rouge,
                  title: _error!,
                  subtitle: 'Toucher pour réessayer',
                  onTap: _load,
                )
              else if (_threads.isEmpty)
                const GlowRow(
                  icon: Icons.auto_awesome_rounded,
                  color: Nuit.violet,
                  title: 'Aucun statut pour le moment',
                  subtitle: 'Publie le premier.',
                ),
              for (var i = 0; i < _threads.length; i++)
                StatusRow(
                  thread: _threads[i],
                  color: Nuit.at(i),
                  onTap: () => _open(_threads[i]),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class StatusRow extends StatelessWidget {
  const StatusRow({
    super.key,
    required this.thread,
    required this.color,
    required this.onTap,
  });
  final StatusThread thread;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final last = thread.last;
    return Opacity(
      opacity: thread.allSeen && !thread.mine ? .65 : 1,
      child: GlowCard(
        color: color,
        onTap: onTap,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 5,
          ),
          leading: ColombeAvatar(
            name: last.name,
            photoUrl: last.avatarUrl,
            design: last.avatarDesign,
            radius: 28,
            story: !thread.allSeen || thread.mine,
          ),
          title: Text(
            thread.mine ? 'Mon statut' : last.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            last.summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text(
            thread.mine
                ? '${last.views} vue${last.views > 1 ? 's' : ''}'
                : statusAge(last.createdAt, DateTime.now()),
            style: const TextStyle(fontSize: 12, color: Nuit.soft),
          ),
        ),
      ),
    );
  }
}

/// Un statut en plein écran. Toucher à droite avance, à gauche revient.
class StatusViewerPage extends StatefulWidget {
  const StatusViewerPage({super.key, required this.thread});
  final StatusThread thread;

  @override
  State<StatusViewerPage> createState() => _StatusViewerPageState();
}

class _StatusViewerPageState extends State<StatusViewerPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  AudioPlayer? _player;
  final List<StreamSubscription<void>> _subscriptions = [];
  late int _index = widget.thread.firstUnseen;
  final Map<String, String> _reactions = {};
  String? _url;
  bool _failed = false;

  StatusItem get _item => widget.thread.items[_index];
  bool get _sound => _item.kind == 'voice' || _item.kind == 'music';

  @override
  void initState() {
    super.initState();
    _progress =
        AnimationController(vsync: this, duration: const Duration(seconds: 7))
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) _move(1);
          });
    for (final item in widget.thread.items) {
      if (item.reaction != null) _reactions[item.id] = item.reaction!;
    }
    unawaited(_start());
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_player?.dispose());
    _progress.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final item = _item;
    _progress
      ..stop()
      ..value = 0;
    setState(() {
      _url = null;
      _failed = false;
    });
    if (!item.mine) {
      unawaited(
        StatusService.see(item.id).then((_) {}, onError: (Object _) {}),
      );
    }
    try {
      await _player?.stop();
      if (item.path != null) {
        final url = await StatusService.url(item.path!);
        if (!mounted || _item.id != item.id) return;
        setState(() => _url = url);
        if (_sound) return await _play(url);
        if (item.kind == 'video') return;
      }
      if (mounted && _item.id == item.id) _progress.forward();
    } catch (_) {
      if (mounted && _item.id == item.id) setState(() => _failed = true);
    }
  }

  Future<void> _play(String url) async {
    await VoicePlayer.instance.stop();
    var player = _player;
    if (player == null) {
      player = _player = AudioPlayer();
      Duration? total;
      _subscriptions.addAll([
        player.onDurationChanged.listen((value) => total = value),
        player.onPositionChanged.listen((value) {
          final length = total?.inMilliseconds ?? _item.durationMs ?? 0;
          if (mounted && _sound && length > 0) {
            // La fin est donnée par le lecteur, pas par la barre.
            _progress.value = (value.inMilliseconds / length).clamp(0, .99);
          }
        }),
        player.onPlayerComplete.listen((_) {
          if (mounted && _sound) _move(1);
        }),
      ]);
    }
    await player.play(UrlSource(url));
  }

  void _move(int step) {
    if (!mounted) return;
    final next = _index + step;
    if (next < 0) {
      unawaited(_start());
    } else if (next >= widget.thread.items.length) {
      Navigator.maybePop(context);
    } else {
      setState(() => _index = next);
      unawaited(_start());
    }
  }

  Future<void> _react(String emoji) async {
    final id = _item.id;
    final value = _reactions[id] == emoji ? '' : emoji;
    setState(() => _reactions[id] = value);
    try {
      await StatusService.see(id, value);
    } catch (error) {
      if (!mounted) return;
      setState(() => _reactions.remove(id));
      showMsg(context, StatusService.friendlyError(error), isError: true);
    }
  }

  Future<void> _viewers() async {
    _progress.stop();
    try {
      final people = await StatusService.viewers(_item.id);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              if (people.isEmpty)
                const ListTile(title: Text('Personne ne l’a encore vu.')),
              for (final person in people)
                ListTile(
                  leading: ColombeAvatar(name: '${person['name']}', radius: 20),
                  title: Text('${person['name']}'),
                  trailing: Text(
                    '${person['reaction'] ?? ''}',
                    style: const TextStyle(fontSize: 22),
                  ),
                ),
            ],
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        showMsg(context, StatusService.friendlyError(error), isError: true);
      }
    }
    if (mounted && !_sound) _progress.forward();
  }

  Future<void> _delete() async {
    _progress.stop();
    try {
      await StatusService.delete(_item.id);
      if (!mounted) return;
      showMsg(context, 'Statut supprimé.');
      Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        showMsg(context, StatusService.friendlyError(error), isError: true);
      }
    }
  }

  Future<void> _report() async {
    try {
      await StatusService.report(_item.id);
      if (mounted) showMsg(context, 'Statut signalé à la direction.');
    } catch (error) {
      if (mounted) {
        showMsg(context, StatusService.friendlyError(error), isError: true);
      }
    }
  }

  Widget _content() {
    final item = _item;
    if (_failed) {
      return Center(
        child: OutlinedButton.icon(
          onPressed: _start,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Réessayer'),
        ),
      );
    }
    final caption = Text(
      item.body,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: item.kind == 'text' ? 28 : 18,
        height: 1.35,
        fontWeight: FontWeight.w700,
      ),
    );
    if (item.kind == 'video') {
      return _url == null
          ? const Center(child: CircularProgressIndicator())
          : StatusVideo(
              key: ValueKey(item.id),
              url: _url!,
              onProgress: (value) {
                if (mounted && _item.id == item.id) {
                  _progress.value = value.clamp(0, .99);
                }
              },
              onDone: () {
                if (mounted && _item.id == item.id) _move(1);
              },
            );
    }
    if (item.kind == 'photo') {
      return Column(
        children: [
          Expanded(
            child: _url == null
                ? const Center(child: CircularProgressIndicator())
                : ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.network(
                      _url!,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          const Center(child: Text('Photo illisible.')),
                    ),
                  ),
          ),
          if (item.body.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 14), child: caption),
        ],
      );
    }
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_sound) ...[
              GlowIcon(
                item.kind == 'music'
                    ? Icons.music_note_rounded
                    : Icons.mic_rounded,
                color: item.kind == 'music' ? Nuit.orange : Nuit.vert,
                size: 108,
              ),
              const SizedBox(height: 24),
            ],
            caption,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final color = Nuit.of(item.name);
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: .55),
              color.withValues(alpha: .08),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    AnimatedBuilder(
                      animation: _progress,
                      builder: (context, _) => Row(
                        children: [
                          for (var i = 0; i < widget.thread.items.length; i++)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: LinearProgressIndicator(
                                  minHeight: 4,
                                  borderRadius: BorderRadius.circular(4),
                                  backgroundColor: const Color(0x40FFFFFF),
                                  color: Colors.white,
                                  value: i < _index
                                      ? 1
                                      : i == _index
                                      ? _progress.value
                                      : 0,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        ColombeAvatar(
                          name: item.name,
                          photoUrl: item.avatarUrl,
                          design: item.avatarDesign,
                          radius: 23,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.mine ? 'Mon statut' : item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                statusAge(item.createdAt, DateTime.now()),
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                        if (item.mine)
                          IconButton(
                            tooltip: 'Supprimer ce statut',
                            onPressed: _delete,
                            icon: const Icon(Icons.delete_outline_rounded),
                          )
                        else
                          IconButton(
                            tooltip: 'Signaler ce statut',
                            onPressed: _report,
                            icon: const Icon(Icons.flag_outlined),
                          ),
                        IconButton(
                          tooltip: 'Fermer',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) =>
                            _move(details.localPosition.dx < 140 ? -1 : 1),
                        child: SizedBox(
                          width: double.infinity,
                          child: _content(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (item.mine)
                      OutlinedButton.icon(
                        onPressed: _viewers,
                        icon: const Icon(Icons.visibility_outlined),
                        label: Text(
                          '${item.views} vue${item.views > 1 ? 's' : ''}',
                        ),
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final emoji in statusReactions)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                              ),
                              child: IconButton(
                                tooltip: 'Réagir $emoji',
                                style: IconButton.styleFrom(
                                  fixedSize: const Size.square(50),
                                  backgroundColor: _reactions[item.id] == emoji
                                      ? Nuit.violet
                                      : const Color(0x26FFFFFF),
                                ),
                                onPressed: () => _react(emoji),
                                icon: Text(
                                  emoji,
                                  style: const TextStyle(fontSize: 22),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
