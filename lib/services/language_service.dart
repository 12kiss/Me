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
    if (languages.containsKey(saved)) code.value = saved!;
  }

  static Future<void> setLanguage(String value) async {
    if (!languages.containsKey(value)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('colombe_language', value);
    code.value = value;
  }
}

/// Donne la langue à toute l'application et redessine les textes quand elle change.
class LanguageScope extends InheritedWidget {
  const LanguageScope({super.key, required this.code, required super.child});
  final String code;

  @override
  bool updateShouldNotify(LanguageScope old) => old.code != code;
}

String translate(BuildContext context, String french) {
  final code =
      context.dependOnInheritedWidgetOfExactType<LanguageScope>()?.code ?? 'fr';
  return translations[code]?[french] ?? french;
}
