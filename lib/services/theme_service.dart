import 'package:material_ui/material_ui.dart';

import '../widgets/nuit.dart';

/// Un seul style : celui de la simulation COLOMBE.
final ThemeData colombeTheme = () {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Nuit.violet,
        brightness: Brightness.dark,
      ).copyWith(
        primary: Nuit.aqua,
        onPrimary: Nuit.ink,
        secondary: const Color(0xFFA78BFA),
        onSecondary: Nuit.ink,
        surface: Nuit.panel,
        onSurface: Nuit.text,
        onSurfaceVariant: Nuit.soft,
        outlineVariant: const Color(0x33FFFFFF),
        error: const Color(0xFFFF8A93),
      );
  RoundedRectangleBorder round(double radius) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Figtree',
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Nuit.panel,
    dividerColor: const Color(0x26FFFFFF),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const NuitTransitions(),
      },
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: Colors.white,
        fontFamily: 'Figtree',
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -.4,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: const Color(0xFF141B2B),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Nuit.line),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: Nuit.aqua,
      textColor: Nuit.text,
    ),
    expansionTileTheme: ExpansionTileThemeData(
      backgroundColor: const Color(0x14FFFFFF),
      collapsedBackgroundColor: const Color(0x14FFFFFF),
      iconColor: Nuit.aqua,
      textColor: Nuit.text,
      shape: round(20),
      collapsedShape: round(20),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Nuit.raised,
      hintStyle: const TextStyle(color: Nuit.soft),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: Nuit.aqua, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Nuit.aqua,
        foregroundColor: Nuit.ink,
        minimumSize: const Size(64, 46),
        textStyle: const TextStyle(
          fontFamily: 'Figtree',
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
        shape: round(26),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: Nuit.raised,
        minimumSize: const Size(64, 46),
        side: const BorderSide(color: Color(0x1FFFFFFF)),
        textStyle: const TextStyle(
          fontFamily: 'Figtree',
          fontWeight: FontWeight.w600,
          fontSize: 15,
        ),
        shape: round(26),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Nuit.raised,
      selectedColor: Nuit.text,
      showCheckmark: false,
      labelStyle: TextStyle(
        fontFamily: 'Figtree',
        fontWeight: FontWeight.w600,
        color: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? Nuit.ink : Colors.white,
        ),
      ),
      side: const BorderSide(color: Colors.transparent),
      shape: round(20),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Nuit.panel,
      surfaceTintColor: Colors.transparent,
      shape: round(28),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Nuit.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Nuit.raised,
      surfaceTintColor: Colors.transparent,
      shape: round(18),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xFF27314B),
      contentTextStyle: const TextStyle(
        fontFamily: 'Figtree',
        fontSize: 15,
        color: Colors.white,
      ),
      actionTextColor: Nuit.aqua,
      behavior: SnackBarBehavior.floating,
      shape: round(16),
    ),
  );
}();
