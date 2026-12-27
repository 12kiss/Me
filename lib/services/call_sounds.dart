import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Les sons d'un appel : on cherche le téléphone, il sonne, on m'appelle, fini.
enum CallSound { recherche, sonne, entrant, fin }

/// Un seul son d'appel à la fois. Un son qui manque ne bloque jamais l'appel.
abstract final class CallSounds {
  static AudioPlayer? _player;
  static CallSound? _now;
  static int _turn = 0;

  /// Le son en cours, pour les essais.
  @visibleForTesting
  static CallSound? get playing => _now;

  static AudioContext _context(CallSound sound, bool speaker) => AudioContext(
    android: sound == CallSound.entrant
        ? const AudioContextAndroid(
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.notificationRingtone,
            audioFocus: AndroidAudioFocus.gainTransient,
          )
        // Le même chemin que la voix : l'oreille, ou le haut-parleur.
        : AudioContextAndroid(
            isSpeakerphoneOn: speaker,
            audioMode: AndroidAudioMode.inCommunication,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.voiceCommunicationSignalling,
            audioFocus: AndroidAudioFocus.none,
          ),
  );

  static Future<void> play(CallSound sound, {bool speaker = false}) async {
    if (_now == sound) return;
    _now = sound;
    final turn = ++_turn;
    try {
      final old = _player;
      final player = _player = AudioPlayer();
      if (old != null) unawaited(_drop(old));
      await player.setAudioContext(_context(sound, speaker));
      await player.setReleaseMode(
        sound == CallSound.fin ? ReleaseMode.stop : ReleaseMode.loop,
      );
      if (turn != _turn) return;
      await player.play(AssetSource('sons/${sound.name}.mp3'));
      if (turn != _turn) await _drop(player);
    } catch (_) {
      // Pas de haut-parleur, ou navigateur muet : l'écran dit déjà tout.
    }
  }

  /// Le même son, mais à l'oreille ou sur le haut-parleur.
  static Future<void> speaker(bool on) async {
    final sound = _now;
    if (sound == null || sound == CallSound.fin) return;
    _now = null;
    await play(sound, speaker: on);
  }

  static Future<void> stop() async {
    _now = null;
    _turn++;
    final player = _player;
    _player = null;
    if (player != null) await _drop(player);
  }

  static Future<void> _drop(AudioPlayer player) async {
    try {
      await player.stop();
      await player.dispose();
    } catch (_) {
      // Déjà arrêté.
    }
  }
}
