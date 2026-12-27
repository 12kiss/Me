import 'dart:async';

import '../ui.dart';

import '../services/screen_service.dart';
import '../widgets/nuit.dart';
import 'themes_page.dart';
import 'wallpaper_page.dart';

/// Régler COLOMBE pour cet écran.
class DisplayPage extends StatelessWidget {
  const DisplayPage({super.key});

  static IconData iconOf(ScreenKind kind) => switch (kind) {
    ScreenKind.phone => Icons.smartphone_rounded,
    ScreenKind.tablet => Icons.tablet_mac_rounded,
    ScreenKind.computer => Icons.laptop_mac_rounded,
    ScreenKind.wall => Icons.tv_rounded,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Affichage', size: 24)),
    body: ValueListenableBuilder<ScreenChoice>(
      valueListenable: ScreenService.choice,
      builder: (context, choice, _) {
        // La vraie taille de l'écran, avant l'échelle de COLOMBE.
        final view = View.of(context);
        final real = view.physicalSize / view.devicePixelRatio;
        final kind = ScreenKind.of(real);
        final percent = (ScreenService.scale(real, choice.size) * 100).round();
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                GlowRow(
                  icon: iconOf(kind),
                  color: Nuit.cyan,
                  title: kind.label,
                  subtitle:
                      'Reconnu tout seul · ${real.width.round()} × ${real.height.round()}',
                  trailing: Text(
                    '$percent %',
                    style: const TextStyle(
                      color: Nuit.aqua,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const GlowTitle('Taille', size: 19),
                const SizedBox(height: 4),
                const Text(
                  '« Juste » suit ton écran. Change si tu veux voir plus grand ou plus de choses.',
                  style: TextStyle(color: Nuit.soft, height: 1.4),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final size in ScreenSize.values)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _SizeChoice(
                            size,
                            selected: choice.size == size,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 22),
                GlowCard(
                  child: SwitchListTile(
                    value: choice.still,
                    onChanged: (on) =>
                        unawaited(ScreenService.choose(still: on)),
                    title: const Text(
                      'Moins de mouvements',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Plus calme, et plus léger pour un ancien téléphone',
                    ),
                  ),
                ),
                GlowRow(
                  icon: Icons.palette_rounded,
                  color: Nuit.violet,
                  title: 'Thèmes',
                  subtitle: NuitTheme.now.name,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const ThemesPage()),
                  ),
                ),
                GlowRow(
                  icon: Icons.wallpaper_rounded,
                  color: Nuit.rose,
                  title: 'Fond des discussions',
                  subtitle: 'Couleurs, dessins ou ta photo',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const WallpaperPage(),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(6, 12, 6, 0),
                  child: Text(
                    'Ce réglage reste sur cet appareil. Ton téléphone et ton ordinateur gardent chacun le leur.',
                    style: TextStyle(color: Nuit.soft, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _SizeChoice extends StatelessWidget {
  const _SizeChoice(this.size, {required this.selected});
  final ScreenSize size;
  final bool selected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: tr('Taille ${size.label}'),
    excludeSemantics: true,
    child: GlowCard(
      selected: selected,
      color: Nuit.bleu,
      onTap: () => unawaited(ScreenService.choose(size: size)),
      child: SizedBox(
        height: 104,
        width: double.infinity,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: 46,
              child: Center(
                child: Text(
                  'Aa',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 24 * size.factor * size.factor,
                    fontWeight: FontWeight.w800,
                    color: selected ? Nuit.aqua : Nuit.fort,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  size.label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
