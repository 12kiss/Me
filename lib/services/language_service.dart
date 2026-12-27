import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'translations.dart';

class LanguageService {
  static final code = ValueNotifier('fr');

  static const languages = {
    'fr': '🇫🇷 Français',
    'en': '🇬🇧 English',
    'sw': '🇹🇿 Kiswahili',
    'ln': '🇨🇩 Lingála',
    'es': '🇪🇸 Español',
    'pt': '🇵🇹 Português',
    'ar': '🇸🇦 العربية',
    'de': '🇩🇪 Deutsch',
    'it': '🇮🇹 Italiano',
    'nl': '🇳🇱 Nederlands',
    'tr': '🇹🇷 Türkçe',
    'ru': '🇷🇺 Русский',
    'zh': '🇨🇳 中文',
    'ja': '🇯🇵 日本語',
    'ko': '🇰🇷 한국어',
    'hi': '🇮🇳 हिन्दी',
    'bn': '🇧🇩 বাংলা',
    'id': '🇮🇩 Indonesia',
    'am': '🇪🇹 አማርኛ',
    'ha': '🇳🇬 Hausa',
  };

  /// Flutter n'a pas ses propres textes (dates, boutons du système) dans ces langues.
  static const _withoutSystemTexts = {'ln', 'ha'};

  static List<Locale> get supportedLocales => [
    for (final code in languages.keys)
      if (!_withoutSystemTexts.contains(code)) Locale(code),
  ];

  static Locale systemLocale(String code) =>
      Locale(_withoutSystemTexts.contains(code) ? 'fr' : code);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('colombe_language');
    if (!languages.containsKey(saved)) return;
    await Words.load(saved!);
    code.value = saved;
  }

  static Future<void> setLanguage(String value) async {
    if (!languages.containsKey(value)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('colombe_language', value);
    await Words.load(value);
    code.value = value;
    // Un texte d'aide ou une bulle ne dépend pas de la langue : on redessine
    // tout, sans perdre la page ouverte ni ce qui est en train de s'écrire.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      void redraw(Element element) {
        element.markNeedsBuild();
        element.visitChildren(redraw);
      }

      WidgetsBinding.instance.rootElement?.visitChildren(redraw);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Les langues où toute l'application est traduite, pas seulement les menus.
  static const complete = {'fr', 'en', 'sw', 'ln'};
}

/// Donne la langue à toute l'application et redessine les textes quand elle change.
class LanguageScope extends InheritedWidget {
  const LanguageScope({super.key, required this.code, required super.child});
  final String code;

  @override
  bool updateShouldNotify(LanguageScope old) => old.code != code;
}

/// Tous les textes d'une langue : phrases exactes, et phrases à trous
/// (« Dans {0} ») pour ce qui contient un nom, une heure ou un nombre.
class Words {
  Words._(this._exact) {
    for (final entry in _exact.entries) {
      if (entry.key.contains('{0}')) _holes.add(_Hole(entry.key, entry.value));
    }
    _holes.sort((a, b) => b.weight.compareTo(a.weight));
  }
  static final _all = <String, Words>{};
  final Map<String, String> _exact;
  final _holes = <_Hole>[];
  final _known = <String, String>{};

  static Future<void> load(String code) async {
    if (!LanguageService.complete.contains(code) || code == 'fr') return;
    if (_all[code]?._exact case final words? when words.length > 1000) return;
    try {
      final found = jsonDecode(
        await rootBundle.loadString('assets/langues/$code.json'),
      );
      _all[code] = Words._({
        ...?translations[code],
        ...Map<String, String>.from(found as Map),
      });
    } catch (_) {
      // Les menus restent traduits par la petite liste.
    }
  }

  static Words of(String code) =>
      _all[code] ??= Words._(translations[code] ?? const {});

  String say(String french) {
    if (french.length > 1200) return french;
    if (_known[french] case final known?) return known;
    if (_known.length > 5000) _known.clear();
    return _known[french] = _exact[french] ?? _search(french) ?? french;
  }

  String? _search(String french) {
    if (!french.contains(_letters)) return null;
    final bare = french.trim();
    if (bare != french) {
      final found = _exact[bare] ?? _search(bare);
      return found == null ? null : french.replaceFirst(bare, found);
    }
    for (final hole in _holes) {
      final found = hole.fill(french, say, _exact.containsKey);
      if (found != null) return found;
    }
    // « Ma classe (3) ».
    if (_count.firstMatch(french) case final match?) {
      return '${say(match[1]!)} ${match[2]}';
    }
    // « Classe · 6e A · avant le 12/01 » : morceau par morceau.
    for (final cut in const [' · ', '\n']) {
      if (french.contains(cut)) {
        final said = french.split(cut).map(say).join(cut);
        return said == french ? null : said;
      }
    }
    return null;
  }

  static final _count = RegExp(r'^(.+) (\(\d+\))$');
  static final _letters = RegExp('[A-Za-zÀ-ÿ]{2}');
}

class _Hole {
  _Hole(String french, this.said)
    : weight = french.replaceAll(RegExp(r'\{\d\}|[^A-Za-zÀ-ÿ]'), '').length {
    final parts = french.split(_hole);
    start = parts.first;
    final pattern = StringBuffer('^');
    for (final (i, part) in parts.indexed) {
      if (i > 0) pattern.write('(.*?)');
      pattern.write(RegExp.escape(part));
    }
    _shape = RegExp('$pattern\$', dotAll: true);
  }
  static final _hole = RegExp(r'\{\d\}');
  final String said;
  final int weight;
  late final String start;
  late final RegExp _shape;

  static final _sure = RegExp(r'^(\d.*|s|)$', dotAll: true);

  String? fill(
    String french,
    String Function(String) say,
    bool Function(String) known,
  ) {
    if (!french.startsWith(start)) return null;
    final match = _shape.firstMatch(french);
    if (match == null) return null;
    // Un petit mot seul (« sur », « de ») ne compte qu'entre des nombres ou
    // des mots connus : « Leçon sur les plantes » reste tel quel.
    if (weight < 5) {
      for (var i = 1; i <= match.groupCount; i++) {
        final part = match[i]!;
        if (!_sure.hasMatch(part) && !known(part)) return null;
      }
    }
    return said.replaceAllMapped(_hole, (hole) {
      final at = int.parse(hole[0]![1]) + 1;
      return at > match.groupCount ? '' : say(match[at]!);
    });
  }
}

/// Le texte dans la langue choisie. Le français est la langue d'origine.
T tr<T extends String?>(T french) {
  final code = LanguageService.code.value;
  return french == null || code == 'fr'
      ? french
      : Words.of(code).say(french) as T;
}

/// La même chose, pour un widget qui doit se redessiner avec la langue.
String translate(BuildContext context, String french) {
  final code =
      context.dependOnInheritedWidgetOfExactType<LanguageScope>()?.code ?? 'fr';
  return code == 'fr' ? french : Words.of(code).say(french);
}
