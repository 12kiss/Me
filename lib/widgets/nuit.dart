import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';


/// Couleurs de la simulation COLOMBE.
abstract final class Nuit {
  static const ink = Color(0xFF080B22);
  static const panel = Color(0xFF141A44);
  static const text = Color(0xFFF2F5FF);
  static const soft = Color(0xFFB7C2EA);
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
  static const carte = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7C3AED), Color(0xFFC0267E), Color(0xFFD9513C)],
  );
}

/// Fond bleu nuit avec aurores, vagues et étoiles.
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

    glow(.95, 0, 1.1, const Color(0x777C3AED));
    glow(0, .6, 1, const Color(0x660891B2));
    glow(.85, 1, .9, const Color(0x55DB2777));

    void wave(double top, double swing, Color color) {
      final path = Path()
        ..moveTo(0, size.height * top)
        ..cubicTo(
          size.width * .3,
          size.height * (top - swing),
          size.width * .55,
          size.height * (top + swing),
          size.width,
          size.height * (top - swing * .4),
        )
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    wave(.3, .07, const Color(0x261D4ED8));
    wave(.62, .08, const Color(0x33A21CAF));
    wave(.84, .05, const Color(0x330E7490));

    final thread = Paint()
      ..color = const Color(0x2E8EE9F7)
      ..strokeWidth = 1;
    final knot = Paint()..color = const Color(0x808EE9F7);
    for (final figure in const [
      [Offset(.74, .03), Offset(.86, .1), Offset(.97, .07), Offset(.9, .19)],
      [Offset(.03, .2), Offset(.14, .16), Offset(.1, .29)],
      [Offset(.62, .55), Offset(.78, .5), Offset(.93, .58), Offset(.8, .67)],
      [Offset(.06, .72), Offset(.2, .66), Offset(.3, .77)],
    ]) {
      final points = [
        for (final point in figure)
          Offset(point.dx * size.width, point.dy * size.height),
      ];
      for (var i = 0; i < points.length; i++) {
        if (i > 0) canvas.drawLine(points[i - 1], points[i], thread);
        canvas.drawCircle(points[i], 1.8, knot);
      }
    }

    final random = math.Random(7);
    final star = Paint();
    for (var i = 0; i < 46; i++) {
      star.color = Colors.white.withValues(
        alpha: .18 + random.nextDouble() * .5,
      );
      canvas.drawCircle(
        Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
        ),
        .5 + random.nextDouble() * 1.1,
        star,
      );
    }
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

/// Carte de verre teintée, avec le trait lumineux à gauche.
class GlowCard extends StatelessWidget {
  const GlowCard({
    super.key,
    required this.child,
    this.color = Nuit.cyan,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.edge = true,
    this.radius = 22,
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
    final shape = BorderRadius.circular(radius);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: shape,
        color: color.withValues(alpha: .9),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 16,
            offset: Offset(0, 7),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(edge ? 4 : 1, 1, 1, 1),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 1),
        child: Material(
          color: Nuit.ink,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  color.withValues(alpha: selected ? .75 : .42),
                  color.withValues(alpha: selected ? .5 : .12),
                ],
              ),
            ),
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Icône carrée arrondie et brillante.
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
      borderRadius: BorderRadius.circular(size * .36),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(color, Colors.white, .3)!,
          color,
          Color.lerp(color, Colors.black, .22)!,
        ],
        stops: const [0, .5, 1],
      ),
      border: Border.all(color: Color.lerp(color, Colors.white, .45)!),
      boxShadow: [
        BoxShadow(
          color: color.withValues(alpha: .45),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Icon(icon, color: Colors.white, size: size * .52),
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
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: subtitle == null ? null : Text(subtitle!),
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
            title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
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

/// Titre en dégradé blanc, bleu et violet.
class GlowTitle extends StatelessWidget {
  const GlowTitle(this.text, {super.key, this.size = 24});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => ShaderMask(
    shaderCallback: (bounds) => const LinearGradient(
      colors: [Colors.white, Color(0xFF8EE9F7), Color(0xFFC4B5FD)],
    ).createShader(bounds),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: Colors.white,
        fontFamily: 'Sora',
        fontSize: size,
        fontWeight: FontWeight.w800,
        letterSpacing: -.4,
      ),
    ),
  );
}

/// La colombe de la simulation, avec son rameau.
class Dove extends StatelessWidget {
  const Dove({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Text(
      '🕊️',
      textScaler: TextScaler.noScaling,
      style: TextStyle(fontSize: size, height: 1.1, color: Colors.white),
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
          child: Dove(size: size * .52),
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
      gradient: Nuit.envol,
      borderRadius: BorderRadius.circular(30),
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
        foregroundColor: Nuit.ink,
        shadowColor: Colors.transparent,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      ),
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: Nuit.ink,
              ),
            )
          : Text(
              label,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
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
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: busy ? null : onPressed,
    style: IconButton.styleFrom(
      backgroundColor: color,
      disabledBackgroundColor: color.withValues(alpha: .5),
      foregroundColor: Colors.white,
      disabledForegroundColor: Colors.white70,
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

typedef NuitDestination = ({IconData icon, Color color, String label});

/// Barre du téléphone : deux espaces, la colombe, deux espaces.
class NuitDock extends StatelessWidget {
  const NuitDock({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.onDove,
  });
  final List<NuitDestination> items;
  final int selected;
  final ValueChanged<int> onSelected;
  final VoidCallback onDove;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xF0262B55),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i == items.length ~/ 2)
              Expanded(
                child: Align(
                  heightFactor: 1,
                  child: Tooltip(
                    message: 'COLOMBE IA',
                    child: InkResponse(
                      onTap: onDove,
                      radius: 34,
                      child: Container(
                        width: 54,
                        height: 54,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Nuit.aqua,
                              Color(0xFF8B8CFF),
                              Color(0xFFF472B6),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(color: Color(0x885CE1F2), blurRadius: 16),
                          ],
                        ),
                        child: const Dove(size: 28),
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: _DockItem(
                item: items[i],
                selected: selected == i,
                onTap: () => onSelected(i),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.item,
    required this.selected,
    required this.onTap,
  });
  final NuitDestination item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: selected ? const Color(0x24FFFFFF) : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlowIcon(item.icon, color: item.color, size: 34),
            const SizedBox(height: 4),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: Colors.white,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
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
      margin: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xD90B0F2C),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0x26FFFFFF)),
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
                gradient: LinearGradient(
                  colors: [Nuit.aqua, Color(0xFFA78BFA)],
                ),
              ),
              child: const Dove(size: 28),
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
