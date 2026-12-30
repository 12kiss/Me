import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'finger_service.dart';

/// Le verrou de l'application, propre à cet appareil et à ce compte.
abstract final class LockService {
  static const attempts = 5;
  static String _key(String user) => 'colombe_lock_$user';
  static String _missKey(String user) => 'colombe_lock_miss_$user';

  static String _hash(String salt, String code) {
    List<int> value = utf8.encode('$salt:$code');
    // Ralentit quelqu'un qui essaierait tous les codes.
    for (var i = 0; i < 20000; i++) {
      value = sha256.convert(value).bytes;
    }
    return base64.encode(value);
  }

  static Future<bool> enabled(String user) async =>
      (await SharedPreferences.getInstance()).containsKey(_key(user));

  static bool valid(String code) => RegExp(r'^\d{6}$').hasMatch(code);

  static Future<void> set(String user, String code) async {
    if (!valid(code)) throw ArgumentError('Code invalide.');
    final random = Random.secure();
    final salt = base64.encode([
      for (var i = 0; i < 16; i++) random.nextInt(256),
    ]);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(user), '$salt|${_hash(salt, code)}');
    await prefs.remove(_missKey(user));
  }

  static Future<bool> check(String user, String code) async {
    final prefs = await SharedPreferences.getInstance();
    final parts = (prefs.getString(_key(user)) ?? '').split('|');
    final good = parts.length == 2 && _hash(parts[0], code) == parts[1];
    if (good) {
      await prefs.remove(_missKey(user));
    } else {
      await prefs.setInt(
        _missKey(user),
        (prefs.getInt(_missKey(user)) ?? 0) + 1,
      );
    }
    return good;
  }

  /// Trop d'essais : il faut se reconnecter avec le mot de passe du compte.
  static Future<bool> blocked(String user) async =>
      ((await SharedPreferences.getInstance()).getInt(_missKey(user)) ?? 0) >=
      attempts;

  static Future<void> clear(String user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(user));
    await prefs.remove(_missKey(user));
    await FingerService.set(user, false);
  }
}
