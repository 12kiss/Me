import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'campus.dart';

/// Les langues où un cours peut se lire.
const captionLangs = {
  'fr': 'Français',
  'en': 'English',
  'sw': 'Kiswahili',
  'ln': 'Lingála',
};

/// Les sous-titres d'un cours : on lit la phrase du professeur, et sa
/// traduction quand elle arrive.
class LiveCaptions extends ChangeNotifier {
  LiveCaptions(this.campus, this.session, {this.live = true});
  final Campus campus;
  final String session;

  /// Un cours fini ne change plus : on s'arrête quand tout est lu.
  final bool live;

  String? lang;
  List<Line> lines = const [];

  /// La traduction s'arrête quand la limite du jour est atteinte.
  bool limited = false;
  Timer? _timer;
  bool _busy = false, _gone = false;

  /// Null : éteint.
  void choose(String? value) {
    lang = value;
    lines = const [];
    limited = false;
    _timer?.cancel();
    notifyListeners();
    if (value == null) return;
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => look());
    unawaited(look());
  }

  Future<void> look() async {
    final wanted = lang;
    if (_busy || wanted == null) return;
    _busy = true;
    try {
      // Les deux dernières phrases peuvent encore attendre leur traduction.
      var found = await campus.captions(session, wanted, _from);
      if (!limited &&
          found.any((l) => l['same'] != true && l['words'] == null)) {
        limited = !await campus.translateCaptions(session, wanted);
        found = await campus.captions(session, wanted, _from);
      }
      if (_gone || lang != wanted) return;
      final fresh = {for (final l in found) l['id']};
      lines = [
        for (final l in lines)
          if (!fresh.contains(l['id'])) l,
        ...found,
      ];
      if (!live &&
          (limited ||
              lines.every((l) => l['same'] == true || l['words'] != null))) {
        _timer?.cancel();
      }
      notifyListeners();
    } catch (_) {
      // Le réseau revient : on relira dans quatre secondes.
    } finally {
      _busy = false;
    }
  }

  int get _from =>
      !live || lines.length < 8 ? 0 : lines[lines.length - 8]['id'] as int;

  static String words(Line line) =>
      '${line['same'] == true ? line['body'] : line['words'] ?? line['body']}';

  @override
  void dispose() {
    _gone = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// La voix du professeur devient du texte, avec la reconnaissance du
/// navigateur. Sur un téléphone, le direct garde le micro pour lui seul.
class TeacherSpeech {
  TeacherSpeech(this.say);
  final Future<void> Function(String words) say;
  static bool get possible => kIsWeb;

  /// Le navigateur ne reconnaît pas encore le lingala.
  static const locales = {'fr': 'fr-FR', 'en': 'en-US', 'sw': 'sw-KE'};

  final live = ValueNotifier(false);
  final _speech = SpeechToText();
  Timer? _loop;
  String _locale = 'fr-FR';
  bool _busy = false;

  Future<bool> start(String lang) async {
    if (!possible) return false;
    _locale = locales[lang] ?? 'fr-FR';
    try {
      if (!await _speech.initialize()) return false;
    } catch (_) {
      return false;
    }
    live.value = true;
    _loop = Timer.periodic(
      const Duration(milliseconds: 600),
      (_) => unawaited(_keep()),
    );
    return true;
  }

  Future<void> _keep() async {
    if (_busy || !live.value || _speech.isListening) return;
    _busy = true;
    try {
      await _speech.listen(
        onResult: (result) {
          final words = result.recognizedWords.trim();
          if (live.value && result.finalResult && words.isNotEmpty) {
            unawaited(say(words).then((_) {}, onError: (Object _) {}));
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: _locale,
          listenFor: const Duration(seconds: 50),
          pauseFor: const Duration(seconds: 3),
        ),
      );
    } catch (_) {
      // On réessaie au prochain tour.
    } finally {
      _busy = false;
    }
  }

  Future<void> stop() async {
    _loop?.cancel();
    live.value = false;
    try {
      await _speech.cancel();
    } catch (_) {
      // Déjà arrêté.
    }
  }
}
