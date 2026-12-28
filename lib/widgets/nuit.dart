import 'package:flutter/foundation.dart';

import '../services/language_service.dart';
import '../services/wallpaper.dart';

import '../ui.dart';

import 'colombe_brand.dart';
import 'nuit_themes.dart';

export 'nuit_themes.dart';

/// Couleurs de la simulation COLOMBE.
abstract final class Nuit {
  static const ink = NuitTone(_ink, 0xFF090D18);
  static const panel = NuitTone(_panel, 0xFF121827);
  static const card = NuitTone(_card, 0xFF141B2B);

  /// Une surface posée sur le fond : champ, bulle reçue, carte.
  static const raised = NuitTone(_raised, 0xFF1B2336);
  static const line = NuitTone(_line, 0x14FFFFFF);
  static const trait = NuitTone(_trait, 0x2EFFFFFF);
  static const text = NuitTone(_text, 0xFFF3F6FC);

  /// Le plus fort contraste sur le fond : blanc la nuit, presque noir le jour.
  static const fort = NuitTone(_fort, 0xFFFFFFFF);
  static const fort70 = NuitTone(_fort70, 0xB3FFFFFF);

  /// La colombe posée sur le fond.
  static const marque = NuitTone(_marque, 0xFFFFFFFF);
  static const alerte = NuitTone(_alerte, 0xFFFF8A93);
  static const attention = NuitTone(_attention, 0xFFFFD48A);
  static const bon = NuitTone(_bon, 0xFF34E58A);
  static const info = NuitTone(_info, 0xFF60A5FA);
  static const soft = NuitTone(_soft, 0xFF9AA6C0);
  static const aqua = NuitTone(_accent, 0xFF5CE1F2);
  static const cyan = Color(0xFF0894B3);
  static const rose = Color(0xFFE5407F);
  static const vert = Color(0xFF119E68);
  static const orange = Color(0xFFEB6E12);
  static const violet = Color(0xFF7C4FF0);
  static const bleu = Color(0xFF2F6FF0);
  static const rouge = Color(0xFFE23B49);

  // Ces couleurs suivent le thème choisi (voir nuit_themes.dart).
  static Color _day(NuitPalette p, int day, int night) =>
      Color(p.light ? day : night);
  static Color _line(NuitPalette p) => _day(p, 0x1F0C1236, 0x14FFFFFF);
  static Color _trait(NuitPalette p) => _day(p, 0x3D0C1236, 0x2EFFFFFF);
  static Color _text(NuitPalette p) => _day(p, 0xFF0C1236, 0xFFF3F6FC);
  static Color _fort(NuitPalette p) => _day(p, 0xFF0C1236, 0xFFFFFFFF);
  static Color _fort70(NuitPalette p) => _day(p, 0xFF4A5478, 0xB3FFFFFF);
  static Color _marque(NuitPalette p) => p.light ? p.main : Colors.white;
  static Color _alerte(NuitPalette p) => _day(p, 0xFFB4233A, 0xFFFF8A93);
  static Color _attention(NuitPalette p) => _day(p, 0xFF875000, 0xFFFFD48A);
  static Color _bon(NuitPalette p) => _day(p, 0xFF0B7044, 0xFF34E58A);
  static Color _info(NuitPalette p) => _day(p, 0xFF1D56C8, 0xFF60A5FA);

  /// Une couleur vive rendue lisible sur le fond : éclaircie la nuit, foncée le jour.
  static Color tint(Color color, double much) => NuitTheme.now.light
      ? Color.lerp(color, const Color(0xFF0C1236), .3 + much * .35)!
      : Color.lerp(color, Colors.white, much)!;

  static Color _ink(NuitPalette p) => p.ink;
  static Color _panel(NuitPalette p) => p.panel;
  static Color _card(NuitPalette p) => p.card;
  static Color _raised(NuitPalette p) => p.raised;
  static Color _soft(NuitPalette p) => p.soft;
  static Color _accent(NuitPalette p) => p.accent;
  static Color _main(NuitPalette p) => p.main;
  static Color _main2(NuitPalette p) => p.main2;
  static Color _ring(NuitPalette p) => p.ring;
  static Color _ring2(NuitPalette p) => p.ring2;

  static const main = NuitTone(_main, 0xFF2B6BE6);
  static const main2 = NuitTone(_main2, 0xFF6C4DE6);

  static const cycle = [cyan, rose, vert, orange, violet, bleu];
  static Color at(int index) => cycle[index % cycle.length];

  /// Une couleur franche pour une icône ou un portrait : claire en haut, pleine
  /// en bas, sans gris. Le dessin posé dessus est toujours blanc.
  static LinearGradient plein(Color color) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color.lerp(color, Colors.white, .1)!,
      Color.lerp(color, const Color(0xFF10104A), .14)!,
    ],
  );

  /// La même personne garde toujours la même couleur.
  static Color of(String name) =>
      at(name.runes.fold<int>(7, (sum, rune) => (sum * 31 + rune) % 9973) ~/ 3);

  static const envol = LinearGradient(
    colors: [aqua, Color(0xFFA78BFA), Color(0xFFF9A8D4)],
  );
  static const mine = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [aqua, Color(0xFF8F9BFF)],
  );

  /// Mes messages et l'action principale.
  static const bulle = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [main, main2],
  );
  static const anneau = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [aqua, NuitTone(_ring, 0xFF5B8CFF), NuitTone(_ring2, 0xFFA06BFF)],
  );
  static const carte = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [main, main2, NuitTone(_ring2, 0xFFA06BFF)],
  );
}

/// Fond bleu nuit très calme, avec une lueur en haut.
class NuitBackground extends StatelessWidget {
  const NuitBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const RepaintBoundary(child: CustomPaint(painter: NuitSky())),
      child,
    ],
  );
}

/// Chaque page glisse doucement avec son propre ciel.
class NuitTransitions extends PageTransitionsBuilder {
  const NuitTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
    child: NuitBackground(
      child: SlideTransition(
        position: Tween(
          begin: const Offset(.04, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
        child: child,
      ),
    ),
  );
}

/// Carte sobre posée sur le fond. La couleur ne sert qu'à la sélection.
class GlowCard extends StatelessWidget {
  const GlowCard({
    super.key,
    required this.child,
    this.color = Nuit.cyan,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.edge = true,
    this.radius = 28,
    this.margin = const EdgeInsets.symmetric(vertical: 5),
    this.padding = EdgeInsets.zero,
  });
  final Widget child;
  final Color color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool edge;
  final double radius;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final corner = radius > 22 ? 20.0 : radius;
    return Padding(
      padding: margin,
      child: Material(
        color: selected
            ? Color.alphaBlend(color.withValues(alpha: .28), Nuit.raised)
            : Nuit.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(corner),
          side: BorderSide(
            color: selected ? color.withValues(alpha: .7) : Nuit.line,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Icône blanche sur une couleur franche.
class GlowIcon extends StatelessWidget {
  const GlowIcon(this.icon, {super.key, required this.color, this.size = 46});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * .3),
      gradient: Nuit.plein(color),
    ),
    child: Icon(icon, color: Colors.white, size: size * .54),
  );
}

/// Ligne de menu : icône, titre, explication.
class GlowRow extends StatelessWidget {
  const GlowRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => GlowCard(
    color: color,
    onTap: onTap,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      leading: GlowIcon(icon, color: color, size: 42),
      title: Text(
        translate(context, title),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: subtitle == null ? null : Text(translate(context, subtitle!)),
      trailing:
          trailing ??
          (onTap == null ? null : const Icon(Icons.chevron_right_rounded)),
    ),
  );
}

/// Grande tuile d'un espace : icône lumineuse et titre.
class GlowTile extends StatelessWidget {
  const GlowTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.onTap,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GlowCard(
    color: color,
    edge: false,
    margin: EdgeInsets.zero,
    onTap: onTap,
    padding: const EdgeInsets.all(14),
    child: SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GlowIcon(icon, color: color, size: 42),
          const SizedBox(height: 10),
          Text(
            translate(context, title),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (subtitle != null)
            Text(
              translate(context, subtitle!),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Nuit.soft),
            ),
        ],
      ),
    ),
  );
}

/// Grille de tuiles : 2 colonnes sur téléphone, davantage sur ordinateur.
class GlowGrid extends StatelessWidget {
  const GlowGrid({super.key, required this.children, this.height = 128});
  final List<Widget> children;
  final double height;

  /// Quatre tuiles tiennent sur une ligne dès qu'il y a la place : aucune ne
  /// reste seule en dessous.
  static int columnsFor(double width, int count) {
    final most = width >= 1300
        ? 6
        : width >= 900
        ? (count == 6 ? 6 : 4)
        : width >= 620
        ? (count == 4 ? 4 : 3)
        : 2;
    return most > count && count > 1 ? count : most;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GridView.count(
      crossAxisCount: columnsFor(constraints.maxWidth, children.length),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio:
          constraints.maxWidth /
          columnsFor(constraints.maxWidth, children.length) /
          // Sur un petit écran, le titre et l'explication prennent deux lignes.
          (constraints.maxWidth < 350 && height < 160 ? 160 : height),
      children: children,
    ),
  );
}

/// Le contenu d'une carte de couleur vive : toujours écrit en blanc.
class OnColor extends StatelessWidget {
  const OnColor({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => IconTheme.merge(
    data: const IconThemeData(color: Colors.white),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: Colors.white),
      child: child,
    ),
  );
}

/// La marge des côtés : le contenu reste lisible sur un écran large.
double sideRoom(BuildContext context, {double most = 940, double least = 16}) {
  final width = MediaQuery.sizeOf(context).width;
  // La colonne d'icônes prend sa part.
  final free = width >= 720 ? width - 92 : width;
  return free > most + least * 2 ? (free - most) / 2 : least;
}

/// Grand titre d'une page.
class GlowTitle extends StatelessWidget {
  const GlowTitle(this.text, {super.key, this.size = 28});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    translate(context, text),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: Nuit.text,
      fontSize: size,
      fontWeight: FontWeight.w800,
      letterSpacing: -.8,
    ),
  );
}

/// La colombe dans son halo.
class DoveOrb extends StatelessWidget {
  const DoveOrb({super.key, this.size = 124});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size * 1.24,
    child: CustomPaint(
      painter: const _OrbitPainter(),
      child: Center(
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [Color(0xFF4B4FD8), Color(0xFF1C2560)],
            ),
            boxShadow: [BoxShadow(color: Color(0x885CE1F2), blurRadius: 40)],
          ),
          child: ColombeDove(size: size * .6),
        ),
      ),
    ),
  );
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    void arc(double radius, double start, double sweep, Color color) =>
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          start,
          sweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2
            ..color = color,
        );
    arc(size.width * .455, 2.2, 3.4, Nuit.aqua);
    arc(size.width * .495, 3.6, 3, const Color(0xFFF9A8D4));
  }

  @override
  bool shouldRepaint(_OrbitPainter oldDelegate) => false;
}

/// Bouton principal en dégradé.
class EnvolButton extends StatelessWidget {
  const EnvolButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: Nuit.bulle,
      borderRadius: BorderRadius.circular(26),
      boxShadow: const [
        BoxShadow(
          color: Color(0x558B5CF6),
          blurRadius: 18,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: Colors.transparent,
        disabledBackgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        shadowColor: Colors.transparent,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      ),
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: Colors.white,
              ),
            )
          : Text(
              translate(context, label),
              style: const TextStyle(
                fontFamily: 'Figtree',
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
    ),
  );
}

/// Bouton rond de couleur, comme dans la barre d'écriture.
class RoundAction extends StatelessWidget {
  const RoundAction({
    super.key,
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onPressed,
    this.busy = false,
    this.size = 44,
  });
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool busy;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Le rouge reste plein : raccrocher ou arrêter doit se voir tout de suite.
    final solid = color == Nuit.rouge || color == Nuit.raised;
    final ink = color == Nuit.rouge
        ? Colors.white
        : solid
        ? Nuit.fort
        : Nuit.tint(color, .4);
    return IconButton(
      tooltip: tr(tooltip),
      onPressed: busy ? null : onPressed,
      style: IconButton.styleFrom(
        backgroundColor: solid
            ? color
            : Color.alphaBlend(color.withValues(alpha: .22), Nuit.raised),
        disabledBackgroundColor: Nuit.raised,
        foregroundColor: ink,
        disabledForegroundColor: ink.withValues(alpha: .5),
        fixedSize: Size.square(size),
        minimumSize: Size.square(size),
        padding: EdgeInsets.zero,
      ),
      icon: busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Icon(icon, size: 21),
    );
  }
}

/// Bouton principal en dégradé, rond ou légèrement carré.
class GradientAction extends StatelessWidget {
  const GradientAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 48,
    this.radius,
    this.busy = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double? radius;
  final bool busy;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: Nuit.bulle,
      borderRadius: BorderRadius.circular(radius ?? size / 2),
      boxShadow: const [
        BoxShadow(
          color: Color(0x59402FB8),
          blurRadius: 18,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: IconButton(
      tooltip: tr(tooltip),
      onPressed: busy ? null : onPressed,
      style: IconButton.styleFrom(
        foregroundColor: Colors.white,
        disabledForegroundColor: Colors.white70,
        fixedSize: Size.square(size),
        minimumSize: Size.square(size),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius ?? size / 2),
        ),
      ),
      icon: busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Icon(icon, size: size * .47),
    ),
  );
}

typedef NuitDestination = ({IconData icon, Color color, String label});

/// Barre du téléphone : deux espaces, la colombe, deux espaces.
class NuitDock extends StatelessWidget {
  const NuitDock({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.onDove,
    this.counts = const {},
  });

  /// Les nombres sur les icônes : messages non lus, appels manqués.
  final Map<int, ValueListenable<int>> counts;
  final List<NuitDestination> items;
  final int selected;
  final ValueChanged<int> onSelected;
  final VoidCallback onDove;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Nuit.panel,
      border: Border(top: BorderSide(color: Nuit.line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 9, 8, 9),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i == items.length ~/ 2)
                Expanded(
                  child: Align(
                    heightFactor: 1,
                    child: Tooltip(
                      message: 'Ta constellation',
                      child: InkResponse(
                        onTap: onDove,
                        radius: 34,
                        child: Container(
                          width: 54,
                          height: 54,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: Nuit.bulle,
                          ),
                          child: const ColombeDove(size: 33),
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: _DockItem(
                  count: counts[i],
                  item: items[i],
                  selected: selected == i,
                  onTap: () => onSelected(i),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

final _none = ValueNotifier(0);

class _DockItem extends StatelessWidget {
  const _DockItem({
    this.count,
    required this.item,
    required this.selected,
    required this.onTap,
  });
  final NuitDestination item;
  final ValueListenable<int>? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              width: 58,
              height: 32,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: selected
                    ? Nuit.aqua.withValues(alpha: .2)
                    : Nuit.aqua.withValues(alpha: 0),
              ),
              child: ValueListenableBuilder<int>(
                valueListenable: count ?? _none,
                builder: (_, number, icon) => Stack(
                  alignment: Alignment.center,
                  children: [
                    icon!,
                    if (number > 0)
                      Positioned(top: 0, left: 30, child: CountBadge(number)),
                  ],
                ),
                child: Icon(
                  item.icon,
                  size: 24,
                  color: selected ? Nuit.fort : Nuit.soft,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              translate(context, item.label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: selected ? Nuit.fort : Nuit.soft,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Un nombre dans une pastille : messages non lus, appels manqués.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key, this.color = Nuit.rouge});
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    height: 18,
    constraints: const BoxConstraints(minWidth: 18),
    padding: const EdgeInsets.symmetric(horizontal: 5),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(9),
    ),
    child: Text(
      count > 99 ? '99+' : '$count',
      style: const TextStyle(
        color: Colors.white,
        fontSize: 11,
        height: 1.1,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

/// Colonne d'icônes de l'ordinateur.
class NuitRail extends StatelessWidget {
  const NuitRail({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.counts = const {},
  });
  final List<NuitDestination> items;
  final int selected;
  final ValueChanged<int> onSelected;
  final Map<int, ValueListenable<int>> counts;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Container(
      width: 92,
      decoration: const BoxDecoration(
        color: Nuit.panel,
        border: Border(right: BorderSide(color: Nuit.line)),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        children: [
          Center(
            child: Container(
              width: 54,
              height: 54,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: Nuit.bulle,
              ),
              child: const ColombeDove(size: 33),
            ),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _DockItem(
                count: counts[i],
                item: items[i],
                selected: selected == i,
                onTap: () => onSelected(i),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Le fond choisi pour une discussion.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper({super.key, required this.child, this.chat});
  final Widget child;
  final String? chat;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ListenableBuilder(
        listenable: Listenable.merge([
          WallpaperService.choices,
          WallpaperService.photo,
        ]),
        builder: (_, _) => WallpaperView(WallpaperService.of(chat)),
      ),
      child,
    ],
  );
}

class WallpaperView extends StatelessWidget {
  const WallpaperView(this.choice, {super.key});
  final WallpaperChoice choice;

  @override
  Widget build(BuildContext context) {
    final photo = choice.look == ChatBackground.photo
        ? WallpaperService.photo.value
        : null;
    return RepaintBoundary(
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (photo != null) ...[
              Image.memory(photo, fit: BoxFit.cover, gaplessPlayback: true),
              // Un voile léger : les heures et les dates restent lisibles.
              ColoredBox(color: Nuit.ink.withValues(alpha: .38)),
            ],
            CustomPaint(
              painter: _WallpaperPainter(
                photo != null
                    ? null
                    : choice.look.colors(light: NuitTheme.now.light),
                drawings: choice.drawings,
                palette: NuitTheme.now.id,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WallpaperPainter extends CustomPainter {
  const _WallpaperPainter(
    this.colors, {
    required this.drawings,
    required this.palette,
  });

  /// Null : une photo est déjà dessous. Vide : les couleurs du thème.
  final List<Color>? colors;
  final bool drawings;
  final String palette;
  static const _icons = [
    Icons.menu_book_outlined,
    Icons.chat_bubble_outline_rounded,
    Icons.school_outlined,
    Icons.favorite_border_rounded,
    Icons.edit_outlined,
    Icons.star_border_rounded,
    Icons.send_outlined,
    Icons.lightbulb_outline_rounded,
    Icons.music_note_outlined,
    Icons.public_outlined,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    if (colors case final own? when own.isNotEmpty) {
      canvas.drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: own,
          ).createShader(area),
      );
    } else if (colors != null) {
      canvas.drawRect(area, Paint()..color = Nuit.ink);
      canvas.drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              NuitTheme.now.glow.withValues(alpha: .18),
              NuitTheme.now.glow.withValues(alpha: 0),
              NuitTheme.now.glow2.withValues(alpha: .13),
            ],
          ).createShader(area),
      );
    }
    if (!drawings) return;
    final shapes = [
      for (final icon in _icons)
        TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              fontSize: 23,
              color: Nuit.tint(NuitTheme.now.accent, .6).withValues(alpha: .07),
            ),
          ),
        )..layout(),
    ];
    const step = 62.0;
    for (var row = 0; row * step < size.height; row++) {
      for (var column = 0; column * step < size.width + step; column++) {
        final drawing = shapes[(row * 3 + column * 7) % shapes.length];
        canvas
          ..save()
          ..translate(
            column * step + (row.isOdd ? 0 : step / 2),
            row * step + 20 + ((column * 5 + row) % 3) * 6,
          )
          ..rotate((((row * 5 + column * 3) % 7) - 3) * .12);
        drawing.paint(canvas, const Offset(-11, -11));
        canvas.restore();
      }
    }
    for (final drawing in shapes) {
      drawing.dispose();
    }
  }

  @override
  bool shouldRepaint(_WallpaperPainter old) =>
      !listEquals(old.colors, colors) ||
      old.drawings != drawings ||
      old.palette != palette;
}
