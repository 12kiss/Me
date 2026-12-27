import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// L'état du réseau pendant un appel.
enum CallNet {
  good('Bon réseau'),
  fair('Réseau moyen'),
  bad('Réseau faible');

  const CallNet(this.label);
  final String label;

  /// [lost] : part des paquets perdus. [trip] : aller-retour en secondes.
  static CallNet of({required double lost, required double trip}) =>
      lost > .08 || trip > .7
      ? bad
      : lost > .03 || trip > .35
      ? fair
      : good;
}

/// Lit les chiffres de l'appel : ce que l'autre reçoit de nous, et l'aller-retour.
Future<CallNet?> measureCall(RTCPeerConnection peer) async {
  double? lost, trip;
  for (final report in await peer.getStats()) {
    double? read(String key) {
      final value = report.values[key];
      return value is num ? value.toDouble() : double.tryParse('$value');
    }

    if (report.type == 'remote-inbound-rtp') {
      final share = read('fractionLost');
      if (share != null && share > (lost ?? -1)) lost = share;
      trip ??= read('roundTripTime');
    } else if (report.type == 'candidate-pair' &&
        '${report.values['state']}' == 'succeeded') {
      final time = read('currentRoundTripTime');
      if (time != null && time > (trip ?? 0)) trip = time;
    }
  }
  return lost == null && trip == null
      ? null
      : CallNet.of(lost: lost ?? 0, trip: trip ?? 0);
}

/// Une image plus légère pour les petits réseaux et les petits forfaits.
Future<void> limitVideo(RTCRtpSender? sender, {required bool light}) async {
  if (sender == null) return;
  try {
    final settings = sender.parameters;
    final encodings = settings.encodings;
    if (encodings == null || encodings.isEmpty) return;
    for (final encoding in encodings) {
      encoding
        ..maxBitrate = light ? 200000 : 1200000
        ..maxFramerate = light ? 15 : 30
        ..scaleResolutionDownBy = light ? 2.5 : 1;
    }
    await sender.setParameters(settings);
  } catch (_) {
    // Un vieil appareil garde son réglage.
  }
}

/// L'écran reste allumé pendant un appel, et la vidéo continue dans une petite
/// fenêtre quand on sort de COLOMBE (Android 8 et plus).
class CallWindow {
  static const _channel = MethodChannel('colombe/appel');

  static Future<void> set({required bool awake, required bool video}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('set', {
        'awake': awake,
        'video': video,
      });
    } catch (_) {
      // L'appel marche aussi sans.
    }
  }
}
