import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'language_service.dart';

enum ColombeTheme { midnight, academy, community }

class ColombePalette extends ThemeExtension<ColombePalette> {
  const ColombePalette(this.header, this.accent);

  final List<Color> header;
  final Color accent;

  @override
  ColombePalette copyWith({List<Color>? header, Color? accent}) =>
      ColombePalette(header ?? this.header, accent ?? this.accent);

  @override
  ColombePalette lerp(covariant ColombePalette? other, double t) {
    if (other == null) return this;
    return ColombePalette([
      for (var i = 0; i < header.length; i++)
        Color.lerp(header[i], other.header[i], t)!,
    ], Color.lerp(accent, other.accent, t)!);
  }
}

extension ColombeThemeStyle on ColombeTheme {
  String get label => switch (this) {
    ColombeTheme.midnight => 'Bleu nuit premium',
    ColombeTheme.academy => 'Académie moderne',
    ColombeTheme.community => 'Communauté africaine',
  };

  ThemeData get theme {
    final (primary, surface, bar, palette) = switch (this) {
      ColombeTheme.midnight => (
        const Color(0xFF48DAE0),
        const Color(0xFF0B1522),
        const Color(0xFF14243A),
        const ColombePalette([
          Color(0xFF10233D),
          Color(0xFF15566A),
        ], Color(0xFF48DAE0)),
      ),
      ColombeTheme.academy => (
        const Color(0xFF1755A6),
        const Color(0xFFF7FAFF),
        const Color(0xFF174681),
        const ColombePalette([
          Color(0xFF174681),
          Color(0xFF2877C8),
        ], Color(0xFFB8D8FF)),
      ),
      ColombeTheme.community => (
        const Color(0xFF00796F),
        const Color(0xFFF1F9F6),
        const Color(0xFF103C46),
        const ColombePalette([
          Color(0xFF103C46),
          Color(0xFF00796F),
        ], Color(0xFFF3B65A)),
      ),
    };
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        brightness: this == ColombeTheme.midnight ? Brightness.dark : Brightness.light,
      ).copyWith(
        secondary: palette.accent,
        onSecondary: const Color(0xFF17264B),
        surface: this == ColombeTheme.midnight
            ? const Color(0xFF14243A)
            : null,
      ),
      scaffoldBackgroundColor: surface,
      cardColor: this == ColombeTheme.midnight ? const Color(0xFF14243A) : null,
      inputDecorationTheme: this == ColombeTheme.midnight
          ? InputDecorationTheme(
              filled: true,
              fillColor: const Color(0xFF1B2D42),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
            )
          : null,
      appBarTheme: AppBarTheme(
        backgroundColor: bar,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      extensions: [palette],
    );
  }
}

class ThemeService {
  static const _key = 'colombe_theme';
  static final selected = ValueNotifier(ColombeTheme.midnight);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_key);
    for (final theme in ColombeTheme.values) {
      if (theme.name == name) selected.value = theme;
    }
  }

  static Future<void> setTheme(ColombeTheme theme) async {
    selected.value = theme;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, theme.name);
  }
}

class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ColombeTheme>(
    valueListenable: ThemeService.selected,
    builder: (context, selected, _) => ListTile(
      leading: const Icon(Icons.palette_outlined),
      title: Text(translate(context, 'Thème')),
      trailing: DropdownButton<ColombeTheme>(
        value: selected,
        items: [
          for (final theme in ColombeTheme.values)
            DropdownMenuItem(value: theme, child: Text(translate(context, theme.label))),
        ],
        onChanged: (theme) {
          if (theme != null) ThemeService.setTheme(theme);
        },
      ),
    ),
  );
}
