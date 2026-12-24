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
    fontFamily: 'PlusJakartaSans',
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: const Color(0x26FFFFFF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: const Icon(Icons.arrow_back_rounded, size: 21),
      ),
    ),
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
        fontFamily: 'Sora',
        fontSize: 22,
        fontWeight: FontWeight.w800,
        letterSpacing: -.4,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: const Color(0x1FFFFFFF),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: Color(0x26FFFFFF)),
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
      fillColor: const Color(0x1FFFFFFF),
      hintStyle: const TextStyle(color: Nuit.soft),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: Color(0x26FFFFFF)),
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
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        shape: round(26),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: const Color(0x14FFFFFF),
        minimumSize: const Size(64, 46),
        side: const BorderSide(color: Color(0x4DFFFFFF)),
        shape: round(26),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: const Color(0x1FFFFFFF),
      selectedColor: Nuit.aqua,
      showCheckmark: false,
      labelStyle: const TextStyle(color: Colors.white),
      side: const BorderSide(color: Color(0x33FFFFFF)),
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
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xFF1C2358),
      surfaceTintColor: Colors.transparent,
      shape: round(18),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xFF26307A),
      contentTextStyle: const TextStyle(color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: round(16),
    ),
  );
}();
