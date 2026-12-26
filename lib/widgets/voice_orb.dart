import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'colombe_brand.dart';
import 'nuit.dart';

enum VoiceMood { connecting, listening, thinking, speaking, paused }

/// La colombe vivante : des anneaux tournent, une eau lumineuse ondule avec la voix.
class VoiceOrb extends StatefulWidget {
  const VoiceOrb({
    super.key,
    required this.mood,
    required this.level,
    this.size = 280,
  });
  final VoiceMood mood;

  /// Volume du son en ce moment, de 0 à 1.
  final ValueNotifier<double> level;
  final double size;

  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

class _VoiceOrbState extends State<VoiceOrb>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 60),
  );
  double _smooth = 0;
  double _phase = 0;
  double _before = 0;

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

  /// Avance le mouvement sans à-coup, même quand l'état change.
  void _advance() {
    final now = _clock.value * 60;
    final step = ((now - _before) % 60).clamp(0.0, .1);
    _before = now;
    final speed = switch (widget.mood) {
      VoiceMood.thinking => 2.6,
      VoiceMood.speaking => 1.5,
      VoiceMood.connecting => 1.8,
      VoiceMood.listening => .8,
      VoiceMood.paused => .15,
    };
    _phase += step * speed;
    final target = switch (widget.mood) {
      VoiceMood.paused => 0.0,
      VoiceMood.thinking ||
      VoiceMood.connecting => .22 + .12 * math.sin(now * 4),
      _ => widget.level.value.clamp(0.0, 1.0),
    };
    _smooth += (target - _smooth) * (1 - math.exp(-step * 11));
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, _) {
          _advance();
          final tilt = math.sin(_phase * 1.1) * .1;
          return CustomPaint(
            painter: _OrbPainter(_phase, _smooth, widget.mood),
            child: Center(
              child: Transform.translate(
                offset: Offset(0, math.sin(_phase * 1.7) * 5),
                child: Transform.rotate(
                  angle: tilt,
                  child: Transform.scale(
                    scale: 1 + _smooth * .16,
                    child: ColombeDove(size: widget.size * .3),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _OrbPainter extends CustomPainter {
  const _OrbPainter(this.phase, this.level, this.mood);
  final double phase;
  final double level;
  final VoiceMood mood;

  static const _colors = [Nuit.aqua, Color(0xFFA78BFA), Color(0xFFF472B6)];

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final base = size.width * .27;
    final quiet = mood == VoiceMood.paused ? .35 : 1.0;

    // Halo qui respire avec la voix.
    canvas.drawCircle(
      center,
      base * (1.65 + level * .35),
      Paint()
        ..shader = RadialGradient(
          colors: [
            Nuit.aqua.withValues(alpha: (.3 + level * .3) * quiet),
            const Color(0xFF8B5CF6).withValues(alpha: .16 * quiet),
            Colors.transparent,
          ],
          stops: const [.3, .65, 1],
        ).createShader(Rect.fromCircle(center: center, radius: base * 2)),
    );

    // Trois nappes d'eau qui ondulent autour du noyau.
    for (var layer = 0; layer < 3; layer++) {
      final path = Path();
      final swing = 3 + level * 21 - layer * 1.2;
      for (var i = 0; i <= 72; i++) {
        final angle = i / 72 * 2 * math.pi;
        final radius =
            base * (1.1 + layer * .085) +
            swing *
                (math.sin(angle * 3 + phase * (1.6 + layer * .5) + layer * 2) *
                        .6 +
                    math.sin(angle * 5 - phase * (1.2 + layer * .3)) * .4);
        final point =
            center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
        i == 0
            ? path.moveTo(point.dx, point.dy)
            : path.lineTo(point.dx, point.dy);
      }
      path.close();
      canvas
        ..drawPath(
          path,
          Paint()..color = _colors[layer].withValues(alpha: .13 * quiet),
        )
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = _colors[layer].withValues(alpha: .75 * quiet),
        );
    }

    // Le noyau.
    canvas.drawCircle(
      center,
      base,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(math.cos(phase) * .3, math.sin(phase) * .3 - .2),
          colors: const [
            Color(0xFF6A6DF5),
            Color(0xFF2B2F8F),
            Color(0xFF131844),
          ],
          stops: const [0, .6, 1],
        ).createShader(Rect.fromCircle(center: center, radius: base)),
    );

    // Anneaux en orbite, avec une perle de lumière.
    for (var ring = 0; ring < 3; ring++) {
      final radius = base * (1.45 + ring * .16);
      final turn = phase * (ring.isEven ? .9 : -.65) + ring * 2.1;
      final color = _colors[ring];
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        turn,
        2.1 - ring * .35,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.4
          ..color = color.withValues(alpha: .85 * quiet),
      );
      final bead =
          center + Offset(math.cos(turn) * radius, math.sin(turn) * radius);
      canvas
        ..drawCircle(
          bead,
          8,
          Paint()..color = color.withValues(alpha: .25 * quiet),
        )
        ..drawCircle(
          bead,
          3.4,
          Paint()..color = Colors.white.withValues(alpha: quiet),
        );
    }
  }

  @override
  bool shouldRepaint(_OrbPainter old) =>
      old.phase != phase || old.level != level || old.mood != mood;
}
