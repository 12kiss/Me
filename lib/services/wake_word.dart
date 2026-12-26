import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Vrai si la phrase appelle COLOMBE, et ne fait pas qu'en parler.
bool callsColombe(String heard) {
  final words = heard
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-zà-ÿ]+'), ' ')
      .trim()
      .split(' ');
  final at = words.indexWhere(
    (w) => const {'colombe', 'colombes', 'colomb', 'kolombe'}.contains(w),
  );
  if (at < 0) return false;
  if (at == 0) return words.length <= 6;
  return const {
    'hé',
    'eh',
    'hey',
    'ok',
    'okay',
    'dis',
    'allô',
    'allo',
    'bonjour',
    'bonsoir',
    'salut',
    'coucou',
    'viens',
    'reviens',
    'mbote',
    'jambo',
  }.contains(words[at - 1]);
}

/// Écoute le nom « Colombe » avec la reconnaissance vocale de l'appareil.
/// Éteint par défaut, et actif seulement quand la page de l'assistant est ouverte.
class WakeWord {
  WakeWord({required this.onCall, required this.canListen});
  final VoidCallback onCall;

  /// Faux quand la page est cachée ou que le micro sert à autre chose.
  final bool Function() canListen;

  static const _key = 'colombe_appel_vocal';
  static bool get possible =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> wanted() async =>
      possible &&
      ((await SharedPreferences.getInstance()).getBool(_key) ?? false);
  static Future<void> remember(bool on) async =>
      (await SharedPreferences.getInstance()).setBool(_key, on);

  /// Au bout de ce temps, l'écoute s'arrête d'elle-même.
  static const _limit = Duration(minutes: 3);

  final listening = ValueNotifier(false);
  final _speech = SpeechToText();
  Timer? _loop;
  DateTime _until = DateTime(0);
  bool _busy = false;
  int _refused = 0;

  /// Rend faux si l'appareil ou la personne refuse.
  Future<bool> start() async {
    if (!possible) return false;
    try {
      if (!await _speech.initialize(
        onError: (error) {
          if (error.errorMsg.contains('permission') ||
              error.errorMsg.contains('not-allowed')) {
            _refused = 9;
          }
        },
      )) {
        return false;
      }
    } catch (_) {
      return false;
    }
    _refused = 0;
    _until = DateTime.now().add(_limit);
    listening.value = true;
    _loop?.cancel();
    _loop = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) => unawaited(_keep()),
    );
    await _keep();
    return true;
  }

  Future<void> _keep() async {
    if (_busy || !listening.value) return;
    _busy = true;
    try {
      if (_refused > 4 || DateTime.now().isAfter(_until)) {
        await stop();
      } else if (!canListen()) {
        if (_speech.isListening) await _speech.cancel();
      } else if (!_speech.isListening) {
        await _speech.listen(
          onResult: (result) {
            if (listening.value && callsColombe(result.recognizedWords)) {
              unawaited(_called());
            }
          },
          listenOptions: SpeechListenOptions(
            localeId: kIsWeb ? 'fr-FR' : 'fr_FR',
            listenFor: const Duration(seconds: 50),
            pauseFor: const Duration(seconds: 50),
          ),
        );
      }
    } catch (_) {
      _refused++;
    } finally {
      _busy = false;
    }
  }

  Future<void> _called() async {
    if (!listening.value) return;
    await stop();
    onCall();
  }

  Future<void> stop() async {
    _loop?.cancel();
    _loop = null;
    listening.value = false;
    try {
      await _speech.cancel();
    } catch (_) {
      // Déjà arrêté.
    }
  }

  void dispose() {
    unawaited(stop());
  }
}
