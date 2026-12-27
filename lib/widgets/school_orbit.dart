import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/language_service.dart';
import 'nuit.dart';

/// Les quatre niveaux d'une école, avec leur icône et leur couleur.
const schoolLevelLooks = <(String, String, IconData, Color)>[
  ('nursery', 'Maternelle', Icons.toys_rounded, Nuit.rose),
  ('primary', 'Primaire', Icons.auto_stories_rounded, Nuit.vert),
  ('secondary', 'Secondaire', Icons.science_rounded, Nuit.bleu),
  ('university', 'Université', Icons.account_balance_rounded, Nuit.violet),
];

/// Grande carte vivante : les niveaux tournent autour de l'école.
class SchoolOrbit extends StatefulWidget {
  const SchoolOrbit({
    super.key,
    required this.title,
    required this.subtitle,
    this.onTap,
  });
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  State<SchoolOrbit> createState() => _SchoolOrbitState();
}

class _SchoolOrbitState extends State<SchoolOrbit>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 26),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _clock.stop() : _clock.repeat();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: const Color(0x665CE1F2)),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF143A66), Color(0xFF2B1B6B), Color(0xFF5B1A5E)],
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x557C3AED),
          blurRadius: 34,
          offset: Offset(0, 14),
        ),
      ],
    ),
    clipBehavior: Clip.antiAlias,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          child: Column(
            children: [
              ExcludeSemantics(
                child: RepaintBoundary(
                  child: SizedBox(
                    height: 196,
                    width: 320,
                    child: AnimatedBuilder(
                      animation: _clock,
                      builder: (context, _) => _scene(_clock.value),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                translate(context, widget.title),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                translate(context, widget.subtitle),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFD5DDFF)),
              ),
              if (widget.onTap != null) ...[
                const SizedBox(height: 16),
                IgnorePointer(
                  child: EnvolButton(
                    label: 'Trouver mon école',
                    onPressed: () {},
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget _scene(double t) {
    const width = 320.0, height = 196.0;
    final turn = t * 2 * math.pi;
    final icons = [
      for (final (i, level) in schoolLevelLooks.indexed)
        () {
          final angle = turn + i * math.pi / 2;
          return (level, math.cos(angle), math.sin(angle));
        }(),
    ]..sort((a, b) => a.$3.compareTo(b.$3));
    Widget planet((String, String, IconData, Color) level, double x, double y) {
      final near = (y + 1) / 2;
      final size = 38 + near * 16;
      return Positioned(
        left: width / 2 + x * 122 - size / 2,
        top: height / 2 + y * 50 - size / 2,
        child: Opacity(
          opacity: .55 + near * .45,
          child: GlowIcon(level.$3, color: level.$4, size: size),
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fill(child: CustomPaint(painter: _OrbitLines(turn))),
        for (final (level, x, y) in icons)
          if (y < 0) planet(level, x, y),
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Nuit.aqua, Color(0xFF8B8CFF), Color(0xFFF472B6)],
              ),
              boxShadow: [BoxShadow(color: Color(0x995CE1F2), blurRadius: 36)],
            ),
            child: const Icon(
              Icons.school_rounded,
              size: 48,
              color: Colors.white,
            ),
          ),
        ),
        for (final (level, x, y) in icons)
          if (y >= 0) planet(level, x, y),
      ],
    );
  }
}

class _OrbitLines extends CustomPainter {
  const _OrbitLines(this.turn);
  final double turn;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (final (i, grow) in const [0.0, 13.0, 26.0].indexed) {
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: 244 + grow * 2,
          height: 100 + grow * 2,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Nuit.aqua.withValues(alpha: .38 - i * .13),
      );
    }
    for (var i = 0; i < 9; i++) {
      final angle = -turn * 1.6 + i * .7;
      canvas.drawCircle(
        center + Offset(math.cos(angle) * 135, math.sin(angle) * 63),
        1.4 + (i % 3) * .6,
        Paint()..color = Colors.white.withValues(alpha: .5),
      );
    }
  }

  @override
  bool shouldRepaint(_OrbitLines old) => old.turn != turn;
}

/// Petites étiquettes des niveaux qu'une école propose.
class LevelChips extends StatelessWidget {
  const LevelChips(this.levels, {super.key});
  final List<Object?> levels;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final (id, name, icon, color) in schoolLevelLooks)
        if (levels.contains(id))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .28),
              border: Border.all(color: color),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: Colors.white),
                const SizedBox(width: 5),
                Text(
                  translate(context, name),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
    ],
  );
}
