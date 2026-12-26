import 'package:material_ui/material_ui.dart';

import 'nuit.dart';

/// Une ondulation d'eau lumineuse part de chaque toucher, dans toute l'application.
/// Elle ne gêne jamais les boutons et ne coûte rien quand personne ne touche.
class WaterRipple extends StatefulWidget {
  const WaterRipple({super.key, required this.child});
  final Widget child;

  @override
  State<WaterRipple> createState() => _WaterRippleState();
}

class _WaterRippleState extends State<WaterRipple>
    with TickerProviderStateMixin {
  final _drops = <({Offset at, AnimationController clock})>[];

  void _drop(PointerDownEvent event) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    // Des touchers très rapides gardent seulement les dernières ondes.
    if (_drops.length >= 4) {
      final old = _drops.removeAt(0).clock..stop();
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    final drop = (
      at: event.localPosition,
      clock: AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 850),
      ),
    );
    drop.clock.addStatusListener((status) {
      if (status != AnimationStatus.completed || !mounted) return;
      if (_drops.remove(drop)) {
        setState(() {});
        // Le dessin doit d'abord lâcher l'horloge.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => drop.clock.dispose(),
        );
      }
    });
    setState(() => _drops.add(drop));
    drop.clock.forward();
  }

  @override
  void dispose() {
    for (final drop in _drops) {
      drop.clock.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _drop,
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        for (final drop in _drops)
          Positioned.fill(
            key: ObjectKey(drop.clock),
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(painter: _WaterPainter(drop.at, drop.clock)),
              ),
            ),
          ),
      ],
    ),
  );
}

class _WaterPainter extends CustomPainter {
  _WaterPainter(this.at, this.clock) : super(repaint: clock);
  final Offset at;
  final Animation<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    // Trois anneaux, l'un après l'autre, comme une goutte dans l'eau.
    for (var ring = 0; ring < 3; ring++) {
      final t = ((clock.value - ring * .16) / (1 - ring * .16)).clamp(0.0, 1.0);
      if (t <= 0 || t >= 1) continue;
      final radius = 8 + (78 - ring * 14) * Curves.easeOutCubic.transform(t);
      final color = Color.lerp(Nuit.aqua, const Color(0xFFC084FC), t)!;
      final fade = 1 - t;
      canvas
        ..drawCircle(
          at,
          radius,
          Paint()..color = color.withValues(alpha: .07 * fade),
        )
        ..drawCircle(
          at,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 9 * fade + 1
            ..color = color.withValues(alpha: .16 * fade),
        )
        ..drawCircle(
          at,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4 * fade + .4
            ..color = color.withValues(alpha: .85 * fade),
        );
    }
  }

  @override
  bool shouldRepaint(_WaterPainter old) => old.at != at || old.clock != clock;
}
