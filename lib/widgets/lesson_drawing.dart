import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../services/lesson.dart';
import 'nuit.dart';

/// Le dessin d'un écran de leçon. Il s'anime une fois, en apparaissant.
class LessonDrawing extends StatelessWidget {
  const LessonDrawing(this.screen, {super.key});
  final LessonScreen screen;

  @override
  Widget build(BuildContext context) {
    final items = screen.items.take(8).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 1100),
      builder: (context, t, _) => switch (screen.kind) {
        'cycle' || 'schema' when items.length > 2 => _round(items, t),
        'barres' => _bars(items, t),
        'comparaison' => _cards(items, t),
        'formule' => _formula(items, t),
        _ => _steps(items, t, dates: screen.kind == 'frise'),
      },
    );
  }

  /// Chaque élément arrive un peu après le précédent.
  static double _late(double t, int i, int count) =>
      Curves.easeOutCubic.transform(((t * (count + 2) - i) / 3).clamp(0, 1));

  Widget _enter(double t, Widget child) => Opacity(
    opacity: t,
    child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
  );

  Widget _words(LessonItem item) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        item.label,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
      if (item.detail.isNotEmpty)
        Text(
          item.detail,
          style: const TextStyle(fontSize: 14, height: 1.35, color: Nuit.soft),
        ),
    ],
  );

  Widget _steps(
    List<LessonItem> items,
    double t, {
    required bool dates,
  }) => Column(
    children: [
      for (final (i, item) in items.indexed)
        _enter(
          _late(t, i, items.length),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    Container(
                      width: dates ? 18 : 36,
                      height: dates ? 18 : 36,
                      margin: EdgeInsets.symmetric(horizontal: dates ? 9 : 0),
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: Nuit.bulle,
                      ),
                      child: dates
                          ? null
                          : Text(
                              '${i + 1}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                    if (i + 1 < items.length)
                      Expanded(
                        child: Container(
                          width: 2,
                          color: Nuit.aqua.withValues(alpha: .4),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: dates ? 0 : 6, bottom: 18),
                    child: _words(item),
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _bars(List<LessonItem> items, double t) {
    final top = items.fold<double>(0, (m, item) => max(m, item.value.abs()));
    return Column(
      children: [
        for (final (i, item) in items.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.label,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        item.detail,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: Nuit.aqua,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  height: 16,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: Nuit.raised,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: FractionallySizedBox(
                    widthFactor: top == 0
                        ? 0
                        : (item.value.abs() / top * _late(t, i, items.length))
                              .clamp(0.0, 1.0),
                    child: Container(
                      height: 16,
                      decoration: BoxDecoration(
                        gradient: Nuit.anneau,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _cards(List<LessonItem> items, double t) => LayoutBuilder(
    builder: (context, box) => Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final (i, item) in items.indexed)
          SizedBox(
            width: (box.maxWidth - 10) / 2,
            child: _enter(
              _late(t, i, items.length),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: Color.alphaBlend(
                    Nuit.at(i).withValues(alpha: .16),
                    Nuit.card,
                  ),
                  border: Border.all(color: Nuit.at(i).withValues(alpha: .5)),
                ),
                child: _words(item),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _formula(List<LessonItem> items, double t) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _enter(
        _late(t, 0, items.length),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 26),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: Nuit.bulle,
          ),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  items.first.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (items.first.detail.isNotEmpty)
                Text(
                  items.first.detail,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      for (final (i, item) in items.skip(1).indexed)
        _enter(
          _late(t, i + 1, items.length),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 5,
                  height: 36,
                  margin: const EdgeInsets.only(right: 12, top: 2),
                  decoration: BoxDecoration(
                    color: Nuit.at(i),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Expanded(child: _words(item)),
              ],
            ),
          ),
        ),
    ],
  );

  /// Un cercle : les étapes d'un cycle, ou les parties autour d'une idée.
  Widget _round(List<LessonItem> items, double t) {
    final cycle = screen.kind == 'cycle';
    final around = cycle ? items : items.skip(1).toList();
    return Column(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final side = min(box.maxWidth, 360.0);
            const node = 88.0;
            final radius = (side - node) / 2;
            Offset place(int i) {
              final angle = -pi / 2 + i * 2 * pi / around.length;
              return Offset(
                side / 2 + cos(angle) * radius,
                side / 2 + sin(angle) * radius,
              );
            }

            Widget bubble(String text, Offset at, double size, Color color) =>
                Positioned(
                  left: at.dx - size / 2,
                  top: at.dy - size / 2,
                  child: Container(
                    width: size,
                    height: size,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color.alphaBlend(
                        color.withValues(alpha: .3),
                        Nuit.panel,
                      ),
                      border: Border.all(color: color, width: 2),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 82),
                        child: Text(
                          text,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                );

            return SizedBox.square(
              dimension: side,
              child: CustomPaint(
                painter: _RoundPainter(
                  points: [for (var i = 0; i < around.length; i++) place(i)],
                  t: t,
                  cycle: cycle,
                  color: Nuit.aqua.withValues(alpha: .7),
                ),
                child: Stack(
                  children: [
                    if (!cycle)
                      bubble(
                        items.first.label,
                        Offset(side / 2, side / 2),
                        104,
                        Nuit.aqua,
                      ),
                    for (final (i, item) in around.indexed)
                      bubble(
                        item.label,
                        place(i),
                        node * (.5 + .5 * _late(t, i, around.length)),
                        Nuit.at(i),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        for (final (i, item) in items.indexed)
          if (item.detail.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 11,
                    height: 11,
                    margin: const EdgeInsets.only(top: 5, right: 11),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cycle
                          ? Nuit.at(i)
                          : i == 0
                          ? Nuit.aqua
                          : Nuit.at(i - 1),
                    ),
                  ),
                  Expanded(child: _words(item)),
                ],
              ),
            ),
      ],
    );
  }
}

class _RoundPainter extends CustomPainter {
  const _RoundPainter({
    required this.points,
    required this.t,
    required this.cycle,
    required this.color,
  });
  final List<Offset> points;
  final double t;
  final bool cycle;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    if (!cycle) {
      for (final point in points) {
        canvas.drawLine(center, Offset.lerp(center, point, t)!, line);
      }
      return;
    }
    final radius = (points.first - center).distance;
    final step = 2 * pi / points.length;
    // La flèche s'arrête juste avant la bulle suivante.
    final gap = 48 / radius;
    for (var i = 0; i < points.length; i++) {
      final start = -pi / 2 + i * step + gap;
      final sweep = (step - gap * 2) * t;
      if (sweep <= 0) continue;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        false,
        line,
      );
      final end = start + sweep;
      final tip = center + Offset(cos(end), sin(end)) * radius;
      for (final turn in [2.55, -2.55]) {
        final way = end + pi / 2 + turn;
        canvas.drawLine(tip, tip + Offset(cos(way), sin(way)) * 9, line);
      }
    }
  }

  @override
  bool shouldRepaint(_RoundPainter old) => old.t != t || old.color != color;
}
