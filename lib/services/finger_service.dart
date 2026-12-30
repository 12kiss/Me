import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ouvrir le verrou avec l'empreinte ou le visage du téléphone. COLOMBE ne
/// reçoit jamais l'empreinte : Android répond seulement oui ou non.
abstract final class FingerService {
  static const _channel = MethodChannel('colombe/appareil');
  static String _key(String user) => 'colombe_finger_$user';

  /// Android 11 et plus, avec une empreinte déjà enregistrée dans le téléphone.
  static Future<bool> available() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('finger') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> ask(String title, String cancel) async {
    try {
      return await _channel.invokeMethod<bool>('open', {
            'title': title,
            'cancel': cancel,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> enabled(String user) async =>
      (await SharedPreferences.getInstance()).getBool(_key(user)) ?? false;

  static Future<void> set(String user, bool on) async {
    final prefs = await SharedPreferences.getInstance();
    on ? await prefs.setBool(_key(user), true) : await prefs.remove(_key(user));
  }
}
