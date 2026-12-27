import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'colombe_brand.dart';
import 'nuit.dart';

/// Les cinq raccourcis autour de la colombe.
enum ConstellationStar { help, assistant, code, report, homework }

const _stars = [
  (ConstellationStar.help, 'Aide', Icons.help_outline_rounded, Nuit.bleu),
  (
    ConstellationStar.assistant,
    'Assistant',
    Icons.smart_toy_outlined,
    Nuit.violet,
  ),
  (ConstellationStar.code, 'Mon code', Icons.key_rounded, Nuit.orange),
  (ConstellationStar.report, 'Bulletin', Icons.bar_chart_rounded, Nuit.cyan),
  (
    ConstellationStar.homework,
    'Devoirs',
    Icons.assignment_outlined,
    Nuit.rouge,
  ),
];

/// Ouvre la constellation et rend le raccourci choisi (rien avec la flèche retour).
Future<ConstellationStar?> showConstellation(BuildContext context) =>
    Navigator.of(context).push<ConstellationStar>(
      PageRouteBuilder(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (_, animation, _) => _Constellation(animation: animation),
      ),
    );

class _Constellation extends StatelessWidget {
  const _Constellation({required this.animation});
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final grow = CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
    return FadeTransition(
      opacity: animation,
      child: Material(
        color: const Color(0xF5070920),
        child: OnColor(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Retour',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                        ),
                      ),
                      const Expanded(
                        child: Text(
                          'Ta constellation',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final radius = math
                          .max(
                            90.0,
                            math.min(box.maxWidth, box.maxHeight) / 2 - 62,
                          )
                          .clamp(90.0, 190.0);
                      final center = Offset(
                        box.maxWidth / 2,
                        box.maxHeight / 2,
                      );
                      return AnimatedBuilder(
                        animation: grow,
                        builder: (context, _) => Stack(
                          children: [
                            Positioned(
                              left: center.dx - 46,
                              top: center.dy - 46,
                              child: const _Core(),
                            ),
                            for (var i = 0; i < _stars.length; i++)
                              _place(context, i, center, radius * grow.value),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _place(BuildContext context, int i, Offset center, double radius) {
    final (star, label, icon, color) = _stars[i];
    final angle = -math.pi / 2 + i * 2 * math.pi / _stars.length;
    return Positioned(
      left: center.dx + radius * math.cos(angle) - 48,
      top: center.dy + radius * math.sin(angle) - 36,
      width: 96,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkResponse(
            radius: 42,
            onTap: () => Navigator.pop(context, star),
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                boxShadow: [
                  BoxShadow(color: color.withValues(alpha: .6), blurRadius: 24),
                ],
              ),
              child: Icon(icon, size: 30, color: Colors.white),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _Core extends StatelessWidget {
  const _Core();

  @override
  Widget build(BuildContext context) => Container(
    width: 92,
    height: 92,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [Colors.white, Nuit.aqua, Color(0xFF8B8CFF)],
      ),
      boxShadow: [BoxShadow(color: Color(0x995CE1F2), blurRadius: 45)],
    ),
    child: const ColombeDove(size: 54),
  );
}
