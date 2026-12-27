import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/nuit.dart';

/// Le style de l'application, avec les couleurs du thème choisi.
ThemeData colombeTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Nuit.violet,
        brightness: NuitTheme.now.light ? Brightness.light : Brightness.dark,
      ).copyWith(
        primary: Nuit.aqua,
        onPrimary: Nuit.ink,
        secondary: Nuit.tint(const Color(0xFFA78BFA), 0),
        onSecondary: Nuit.ink,
        surface: Nuit.panel,
        onSurface: Nuit.text,
        onSurfaceVariant: Nuit.soft,
        outlineVariant: Nuit.trait,
        error: Nuit.alerte,
      );
  RoundedRectangleBorder round(double radius) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Figtree',
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Nuit.panel,
    dividerColor: Nuit.trait,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const NuitTransitions(),
      },
    ),
    appBarTheme: AppBarTheme(
      systemOverlayStyle: NuitTheme.now.light
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Nuit.fort,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: const TextStyle(
        color: Nuit.fort,
        fontFamily: 'Figtree',
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -.4,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Nuit.card,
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
      backgroundColor: Nuit.line,
      collapsedBackgroundColor: Nuit.line,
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
        foregroundColor: Nuit.fort,
        backgroundColor: Nuit.raised,
        minimumSize: const Size(64, 46),
        side: const BorderSide(color: Nuit.trait),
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
              states.contains(WidgetState.selected) ? Nuit.ink : Nuit.fort,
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
      backgroundColor: Nuit.raised,
      contentTextStyle: const TextStyle(
        fontFamily: 'Figtree',
        fontSize: 15,
        color: Nuit.fort,
      ),
      actionTextColor: Nuit.aqua,
      behavior: SnackBarBehavior.floating,
      shape: round(16),
    ),
  );
}
