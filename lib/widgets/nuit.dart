import 'package:flutter/foundation.dart';

import '../services/language_service.dart';

import 'package:material_ui/material_ui.dart';

import 'colombe_brand.dart';

/// Couleurs de la simulation COLOMBE.
abstract final class Nuit {
  static const ink = Color(0xFF090D18);
  static const panel = Color(0xFF121827);

  /// Une surface posée sur le fond : champ, bulle reçue, carte.
  static const raised = Color(0xFF1B2336);
  static const line = Color(0x14FFFFFF);
  static const text = Color(0xFFF3F6FC);
  static const soft = Color(0xFF9AA6C0);
  static const aqua = Color(0xFF5CE1F2);
  static const cyan = Color(0xFF0FA3B8);
  static const rose = Color(0xFFE0528C);
  static const vert = Color(0xFF1FAE72);
  static const orange = Color(0xFFF08A24);
  static const violet = Color(0xFF8B5CF6);
  static const bleu = Color(0xFF3478F6);
  static const rouge = Color(0xFFE5484D);

  static const cycle = [cyan, rose, vert, orange, violet, bleu];
  static Color at(int index) => cycle[index % cycle.length];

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
    colors: [Color(0xFF2B6BE6), Color(0xFF6C4DE6)],
  );
  static const anneau = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [aqua, Color(0xFF5B8CFF), Color(0xFFA06BFF)],
  );
  static const carte = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2257D0), Color(0xFF5A41D6), Color(0xFF8A3DC0)],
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
      const RepaintBoundary(child: CustomPaint(painter: _SkyPainter())),
      child,
    ],
  );
}

class _SkyPainter extends CustomPainter {
  const _SkyPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRect(area, Paint()..color = Nuit.ink);
    void glow(double x, double y, double radius, Color color) {
      canvas.drawRect(
        area,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(x * 2 - 1, y * 2 - 1),
            radius: radius,
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(area),
      );
    }

    glow(.9, -.05, .8, const Color(0x1F5B4BE0));
    glow(.05, -.05, .7, const Color(0x140E8FB0));
  }

  @override
  bool shouldRepaint(_SkyPainter oldDelegate) => false;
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
            : const Color(0xFF141B2B),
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

/// Icône colorée sur un fond doux de la même couleur.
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
      borderRadius: BorderRadius.circular(size * .32),
      color: color.withValues(alpha: .18),
    ),
    child: Icon(
      icon,
      color: Color.lerp(color, Colors.white, .32),
      size: size * .52,
    ),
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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GridView.count(
      crossAxisCount: constraints.maxWidth >= 900
          ? 4
          : constraints.maxWidth >= 620
          ? 3
          : 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio:
          (constraints.maxWidth /
              (constraints.maxWidth >= 900
                  ? 4
                  : constraints.maxWidth >= 620
                  ? 3
                  : 2)) /
          height,
      children: children,
    ),
  );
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
    final ink = solid ? Colors.white : Color.lerp(color, Colors.white, .4)!;
    return IconButton(
      tooltip: tooltip,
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
      tooltip: tooltip,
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
    this.dot,
  });

  /// Un point sur la deuxième place : il y a de nouveaux statuts.
  final ValueListenable<bool>? dot;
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
                  dot: i == 1 ? dot : null,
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

final _noDot = ValueNotifier(false);

class _DockItem extends StatelessWidget {
  const _DockItem({
    this.dot,
    required this.item,
    required this.selected,
    required this.onTap,
  });
  final NuitDestination item;
  final ValueListenable<bool>? dot;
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
                    ? const Color(0x335C8DFF)
                    : const Color(0x005C8DFF),
              ),
              child: ValueListenableBuilder<bool>(
                valueListenable: dot ?? _noDot,
                builder: (_, fresh, icon) => Stack(
                  alignment: Alignment.center,
                  children: [
                    icon!,
                    if (fresh)
                      const Positioned(
                        top: 2,
                        right: 13,
                        child: CircleAvatar(
                          radius: 5,
                          backgroundColor: Nuit.aqua,
                        ),
                      ),
                  ],
                ),
                child: Icon(
                  item.icon,
                  size: 24,
                  color: selected ? Colors.white : Nuit.soft,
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
                color: selected ? Colors.white : Nuit.soft,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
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
  });
  final List<NuitDestination> items;
  final int selected;
  final ValueChanged<int> onSelected;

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

/// Fond d'une conversation : de petits dessins très légers.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const RepaintBoundary(
        child: ClipRect(child: CustomPaint(painter: _WallpaperPainter())),
      ),
      child,
    ],
  );
}

class _WallpaperPainter extends CustomPainter {
  const _WallpaperPainter();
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
    canvas.drawRect(Offset.zero & size, Paint()..color = Nuit.ink);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0x2E4F46E5), Color(0x000B1020), Color(0x1F0E8FB0)],
        ).createShader(Offset.zero & size),
    );
    final drawings = [
      for (final icon in _icons)
        TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              fontSize: 23,
              color: const Color(0x12C9D6FF),
            ),
          ),
        )..layout(),
    ];
    const step = 62.0;
    for (var row = 0; row * step < size.height; row++) {
      for (var column = 0; column * step < size.width + step; column++) {
        final drawing = drawings[(row * 3 + column * 7) % drawings.length];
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
    for (final drawing in drawings) {
      drawing.dispose();
    }
  }

  @override
  bool shouldRepaint(_WallpaperPainter oldDelegate) => false;
}
