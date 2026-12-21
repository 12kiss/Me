import 'package:material_ui/material_ui.dart';

/// Scalable white dove used in the application interface.
class ColombeDove extends StatelessWidget {
  const ColombeDove({super.key, this.size = 36, this.color = Colors.white});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _DovePainter(color)),
  );
}

class _DovePainter extends CustomPainter {
  const _DovePainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final bird = Path()
      ..moveTo(7, 12)
      ..cubicTo(21, 28, 38, 35, 55, 40)
      ..cubicTo(51, 31, 50, 20, 52, 8)
      ..cubicTo(57, 22, 63, 31, 69, 36)
      ..cubicTo(76, 28, 85, 29, 90, 36)
      ..lineTo(98, 40)
      ..lineTo(89, 44)
      ..cubicTo(85, 58, 78, 68, 62, 74)
      ..cubicTo(48, 81, 30, 85, 14, 78)
      ..cubicTo(25, 77, 34, 72, 39, 68)
      ..cubicTo(24, 63, 15, 53, 10, 42)
      ..cubicTo(20, 49, 31, 54, 42, 55)
      ..cubicTo(25, 44, 12, 29, 7, 12)
      ..close();
    canvas.drawPath(bird, Paint()..color = color);
    canvas.drawCircle(
      const Offset(82, 36),
      1.8,
      Paint()..color = const Color(0xFF173752),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DovePainter oldDelegate) => oldDelegate.color != color;
}

class ColombeBrand extends StatelessWidget {
  const ColombeBrand({super.key, this.size = 32});
  final double size;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ColombeDove(size: size),
      SizedBox(width: size * .22),
      Text(
        'COLOMBE',
        style: TextStyle(
          color: Colors.white,
          fontSize: size * .57,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
        ),
      ),
    ],
  );
}

class ColombeWelcomeBackground extends StatelessWidget {
  const ColombeWelcomeBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF08142C), Color(0xFF09275C), Color(0xFF0753A1)],
      ),
    ),
    child: CustomPaint(painter: const _WavePainter(), child: child),
  );
}

class _WavePainter extends CustomPainter {
  const _WavePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final wave = Path()
      ..moveTo(0, size.height * .91)
      ..cubicTo(
        size.width * .45,
        size.height * .99,
        size.width * .78,
        size.height * .88,
        size.width,
        size.height * .79,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(wave, Paint()..color = const Color(0x552A84EF));
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) => false;
}
