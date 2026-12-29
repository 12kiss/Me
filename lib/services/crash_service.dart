import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import '../ui.dart';

/// Quand l'application plante, l'équipe COLOMBE le sait, sans rien savoir de la
/// personne : la base retire les adresses, les numéros et les textes cités.
class CrashService {
  static const _box = 'crashes_waiting', _most = 5;
  static final Set<String> _seen = {};
  static bool _sending = false;

  /// Internet coupé, photo introuvable, code refusé : la vie normale, pas une panne.
  static final _usual = RegExp(
    r'SocketException|ClientException|TimeoutException|HandshakeException|HttpException|NetworkImage|AuthException|AuthRetryableFetch|AuthApiException|PostgrestException|StorageException|FunctionException|RealtimeSubscribe|Failed to fetch|Load failed|XMLHttpRequest|Connection (closed|reset|refused)|image resource|overflowed by',
  );

  static bool matters(String message) =>
      message.trim().isNotEmpty && !_usual.hasMatch(message);

  static void start() {
    if (kDebugMode) return;
    final before = FlutterError.onError;
    FlutterError.onError = (details) {
      before?.call(details);
      if (!details.silent) {
        unawaited(note(details.exceptionAsString(), details.stack));
      }
    };
    final platform = PlatformDispatcher.instance;
    final earlier = platform.onError;
    platform.onError = (error, stack) {
      unawaited(note('$error', stack));
      return earlier?.call(error, stack) ?? false;
    };
    ErrorWidget.builder = (_) => const BrokenPart();
  }

  /// Garde la panne sur l'appareil, puis l'envoie dès que possible.
  static Future<void> note(String message, StackTrace? stack) async {
    if (!matters(message) || _seen.length >= _most) return;
    final lines = '${stack ?? ''}'.split('\n').take(25).join('\n');
    if (!_seen.add('$message|${lines.split('\n').first}')) return;
    try {
      final info = await PackageInfo.fromPlatform();
      final prefs = await SharedPreferences.getInstance();
      final waiting = prefs.getStringList(_box) ?? const <String>[];
      if (waiting.length >= 10) return;
      await prefs.setStringList(_box, [
        ...waiting,
        jsonEncode({
          'p_message': message.length > 600
              ? message.substring(0, 600)
              : message,
          'p_stack': lines.length > 4000 ? lines.substring(0, 4000) : lines,
          'p_build': '${info.version}+${info.buildNumber}',
          'p_device': kIsWeb ? 'web' : defaultTargetPlatform.name,
        }),
      ]);
      await send();
    } catch (_) {
      // Une alerte ne doit jamais causer une deuxième panne.
    }
  }

  /// Envoie ce qui attend. Sans compte ouvert ou sans Internet, tout reste gardé.
  static Future<void> send({
    Future<void> Function(Map<String, dynamic> crash)? report,
  }) async {
    if (_sending) return;
    _sending = true;
    try {
      if (report == null && supabase.auth.currentUser == null) return;
      final prefs = await SharedPreferences.getInstance();
      while (true) {
        final waiting = prefs.getStringList(_box) ?? const <String>[];
        if (waiting.isEmpty) return;
        final crash = Map<String, dynamic>.from(
          jsonDecode(waiting.first) as Map,
        );
        report == null
            ? await supabase.rpc('colombe_report_crash', params: crash)
            : await report(crash);
        final left = prefs.getStringList(_box) ?? const <String>[];
        await prefs.setStringList(_box, left.skip(1).toList());
      }
    } catch (_) {
      // Au prochain lancement.
    } finally {
      _sending = false;
    }
  }

  @visibleForTesting
  static void forget() => _seen.clear();
}

/// À la place d'un morceau d'écran cassé.
class BrokenPart extends StatelessWidget {
  const BrokenPart({super.key});

  @override
  Widget build(BuildContext context) => const Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          'Cette partie ne s’affiche pas. L’équipe COLOMBE sera prévenue.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF8FA6C4), fontSize: 14),
        ),
      ),
    ),
  );
}
