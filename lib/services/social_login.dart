import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

/// Connexion par Google. Le bouton s'allume tout seul quand Supabase l'accepte.
abstract final class SocialLogin {
  /// Android revient dans l'application par cette adresse.
  static const androidReturn = 'com.colombe.colombe://connexion';

  static bool get possible =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  static bool readGoogle(String body) {
    try {
      final settings = jsonDecode(body);
      final external = settings is Map ? settings['external'] : null;
      return external is Map && external['google'] == true;
    } on FormatException {
      return false;
    }
  }

  static Future<bool> googleReady() async {
    if (!possible) return false;
    try {
      final response = await http
          .get(
            Uri.parse('$supabaseUrl/auth/v1/settings'),
            headers: const {'apikey': supabasePublishableKey},
          )
          .timeout(const Duration(seconds: 12));
      return response.statusCode == 200 && readGoogle(response.body);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> google() => supabase.auth.signInWithOAuth(
    OAuthProvider.google,
    // Sur le web : la même page, sans ce qui suit dans l'adresse.
    redirectTo: kIsWeb ? '${Uri.base.origin}${Uri.base.path}' : androidReturn,
    queryParams: const {'prompt': 'select_account'},
  );
}
