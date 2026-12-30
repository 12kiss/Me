import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Le chemin du son : les enceintes du téléphone, ou l'oreille.
abstract final class SoundRoute {
  static const _channel = MethodChannel('colombe/appareil');
  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Enceintes ou oreille. Un casque branché garde toujours le son.
  /// Avec [lift], un volume trop bas remonte le temps de la conversation.
  static Future<void> speaker(bool on, {bool lift = false}) async {
    if (!_android) return;
    if (!on) await free();
    try {
      await Helper.setSpeakerphoneOn(on);
    } catch (_) {
      // Le téléphone garde son choix.
    }
    if (on) await loud(lift: lift);
  }

  /// Demande les enceintes, puis vérifie que le téléphone a obéi.
  static Future<bool> loud({bool lift = false}) async {
    if (!_android) return false;
    for (var turn = 0; turn < 3; turn++) {
      if (turn > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      try {
        if (await _channel.invokeMethod<bool>('loud', {'lift': lift}) == true) {
          return true;
        }
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  /// La conversation est finie : le téléphone reprend ses réglages.
  static Future<void> free() async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('quiet');
    } catch (_) {
      // Rien à rendre.
    }
  }

  /// Chrome sur Android choisit la sortie du son avec le micro. Rend le micro
  /// des enceintes, ou null s'il n'y a rien à changer ou si un casque est là.
  static String? loudMicrophone(Iterable<({String id, String label})> all) {
    String? found;
    for (final (:id, :label) in all) {
      final name = label.toLowerCase();
      if (name.contains('speakerphone')) {
        found = id;
      } else if (!name.contains('earpiece') &&
          (name.contains('headset') ||
              name.contains('bluetooth') ||
              name.contains('usb'))) {
        return null;
      }
    }
    return found;
  }

  /// Dans le navigateur d'un téléphone Android : le même micro, avec les enceintes.
  static Future<MediaStream> browser(
    MediaStream micro,
    Map<String, dynamic> audio,
  ) async {
    if (!kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return micro;
    }
    try {
      final id = loudMicrophone([
        for (final d in await navigator.mediaDevices.enumerateDevices())
          if (d.kind == 'audioinput') (id: d.deviceId, label: d.label),
      ]);
      if (id == null || id.isEmpty) return micro;
      final better = await navigator.mediaDevices.getUserMedia({
        'audio': {
          ...audio,
          'deviceId': {'exact': id},
        },
        'video': false,
      });
      for (final track in micro.getTracks()) {
        await track.stop();
      }
      return better;
    } catch (_) {
      return micro;
    }
  }
}
