import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Le genre d'écran, reconnu à sa taille.
enum ScreenKind {
  phone('Téléphone'),
  tablet('Tablette'),
  computer('Ordinateur'),
  wall('Grand écran');

  const ScreenKind(this.label);
  final String label;

  static ScreenKind of(Size size) {
    // Une fenêtre large et basse est un ordinateur, pas un téléphone couché.
    if (size.shortestSide < 600 && size.width < 1000) return phone;
    if (size.width >= 1800 && size.height >= 950) return wall;
    if (size.width >= 1100 && size.width > size.height) return computer;
    return tablet;
  }
}

/// La taille choisie par la personne, en plus du réglage automatique.
enum ScreenSize {
  small('Petite', .88),
  normal('Juste', 1),
  large('Grande', 1.15),
  huge('Très grande', 1.32);

  const ScreenSize(this.label, this.factor);
  final String label;
  final double factor;
}

typedef ScreenChoice = ({ScreenSize size, bool still});

/// Le réglage de l'écran, gardé sur cet appareil seulement.
abstract final class ScreenService {
  static const _sizeKey = 'colombe_screen_size';
  static const _stillKey = 'colombe_screen_still';
  static final choice = ValueNotifier<ScreenChoice>((
    size: ScreenSize.normal,
    still: false,
  ));

  /// Une télé ou un très grand écran se regarde de loin : tout grandit. Un tout
  /// petit téléphone garde assez de place pour les boutons.
  static double automatic(Size size) {
    if (size.isEmpty) return 1;
    if (ScreenKind.of(size) == ScreenKind.wall) {
      return math
          .min(size.width / 1536, size.height / 864)
          .clamp(1.0, 2.8)
          .toDouble();
    }
    return (size.shortestSide / 340).clamp(.8, 1.0).toDouble();
  }

  /// L'échelle finale. Il reste toujours au moins 280 points de large.
  static double scale(Size size, ScreenSize wanted) => math.max(
    .7,
    math.min(
      automatic(size) * wanted.factor,
      math.max(automatic(size), size.shortestSide / 280),
    ),
  );

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_sizeKey);
      choice.value = (
        size: ScreenSize.values.firstWhere(
          (size) => size.name == name,
          orElse: () => ScreenSize.normal,
        ),
        still: prefs.getBool(_stillKey) ?? false,
      );
    } catch (_) {
      // Le réglage automatique convient toujours.
    }
  }

  static Future<void> choose({ScreenSize? size, bool? still}) async {
    final next = choice.value = (
      size: size ?? choice.value.size,
      still: still ?? choice.value.still,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sizeKey, next.size.name);
    await prefs.setBool(_stillKey, next.still);
  }
}

/// Donne à toute l'application la bonne échelle pour cet écran.
class ScreenFit extends StatelessWidget {
  const ScreenFit({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ScreenChoice>(
    valueListenable: ScreenService.choice,
    child: child,
    builder: (context, choice, child) {
      final media = MediaQuery.of(context);
      final scale = ScreenService.scale(media.size, choice.size);
      final size = media.size / scale;
      // Toujours les mêmes étages : changer de taille ne ferme aucune page.
      return FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(
          size: size.isEmpty ? const Size(1, 1) : size,
          child: MediaQuery(
            data: media.copyWith(
              size: size,
              padding: media.padding / scale,
              viewPadding: media.viewPadding / scale,
              viewInsets: media.viewInsets / scale,
              systemGestureInsets: media.systemGestureInsets / scale,
              devicePixelRatio: media.devicePixelRatio * scale,
              disableAnimations: media.disableAnimations || choice.still,
            ),
            child: child!,
          ),
        ),
      );
    },
  );
}
