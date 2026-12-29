import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../config/supabase_config.dart';
import 'media_service.dart';

/// Un seul vocal à la fois dans toute l'application.
class VoicePlayer extends ChangeNotifier {
  VoicePlayer._();
  static final instance = VoicePlayer._();

  AudioPlayer? _player;
  final List<StreamSubscription<void>> _subscriptions = [];
  String? messageId;
  bool playing = false;
  bool loading = false;
  Duration position = Duration.zero;
  double speed = 1;

  AudioPlayer _ready() {
    if (_player case final player?) return player;
    final player = _player = AudioPlayer();
    _subscriptions.addAll([
      player.onPositionChanged.listen((value) {
        position = value;
        notifyListeners();
      }),
      player.onPlayerComplete.listen((_) {
        playing = false;
        position = Duration.zero;
        notifyListeners();
      }),
    ]);
    return player;
  }

  Future<void> toggle(Map<String, dynamic> message) async {
    final id = message['id'].toString();
    final player = _ready();
    if (messageId == id && playing) {
      await player.pause();
      playing = false;
      notifyListeners();
      return;
    }
    if (messageId == id && position > Duration.zero) {
      await player.resume();
      playing = true;
      notifyListeners();
      return;
    }
    await stop();
    messageId = id;
    loading = true;
    notifyListeners();
    try {
      final source = await _source(message);
      if (messageId != id) return;
      await player.play(source);
      if (messageId != id) return;
      await player.setPlaybackRate(speed);
      playing = true;
    } catch (_) {
      if (messageId == id) messageId = null;
      rethrow;
    } finally {
      if (messageId == id || messageId == null) loading = false;
      notifyListeners();
    }
  }

  Future<Source> _source(Map<String, dynamic> message) async {
    final media = MediaService.of(message)!;
    await MediaService.load(message);
    final file = await MediaStore.file(
      message['id'].toString(),
      MediaService.extensionOf(media),
    );
    if (file != null) return DeviceFileSource(file.path);
    return UrlSource(
      await supabase.storage
          .from('${media['bucket'] ?? 'colombe-files'}')
          .createSignedUrl(media['path'].toString(), 600),
    );
  }

  Future<void> seek(Duration value) async {
    position = value;
    notifyListeners();
    await _player?.seek(value);
  }

  Future<void> nextSpeed() async {
    speed = switch (speed) {
      1 => 1.5,
      1.5 => 2,
      _ => 1,
    };
    notifyListeners();
    if (playing) await _player?.setPlaybackRate(speed);
  }

  Future<void> stop() async {
    messageId = null;
    playing = false;
    loading = false;
    position = Duration.zero;
    notifyListeners();
    await _player?.stop();
  }
}
