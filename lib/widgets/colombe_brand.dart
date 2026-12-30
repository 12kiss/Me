import '../ui.dart';

import 'nuit.dart';

/// La colombe de COLOMBE, nette à toutes les tailles.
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

/// La même colombe, dans un dessin animé.
void paintDove(
  Canvas canvas,
  Size size,
  Color color, {
  double flap = 0,
  bool asleep = false,
  Color branch = _olive,
}) => _DovePainter(
  color,
  flap: flap,
  asleep: asleep,
  branch: branch,
).paint(canvas, size);

const _olive = Color(0xFF8FE8AE);

/// La colombe de l'icône : deux ailes, une queue en plumes, un rameau au bec.
class _DovePainter extends CustomPainter {
  const _DovePainter(
    this.color, {
    this.flap = 0,
    this.asleep = false,
    this.branch = _olive,
  });
  final Color color, branch;

  /// -1 à 1 : les ailes montent et descendent. Endormie, elle ferme l'œil.
  final double flap;
  final bool asleep;

  static final _wing = _path(
    'M612 520 C616 420 560 300 452 216 C390 168 318 138 236 128 C242 172 258 208 284 238 C262 236 240 232 220 224 C232 268 258 304 296 330 C276 332 258 330 240 326 C262 372 302 404 350 420 C336 426 322 428 308 428 C350 486 430 530 520 540 C556 544 590 538 612 520 Z',
  );
  static final _farWing = _path(
    'M624 380 C668 290 676 190 650 84 C610 108 576 140 552 176 C552 152 548 130 540 108 C508 148 488 196 482 262 C520 300 580 350 624 380 Z',
  );
  static final _body = _path(
    'M806 404 C790 382 772 370 754 364 C740 318 698 294 654 304 C602 316 578 362 564 410 C546 470 500 520 430 552 C352 588 262 604 172 596 C200 622 230 635 262 641 C234 660 206 670 174 674 C214 697 254 700 294 693 C276 713 258 727 236 740 C302 751 358 732 400 701 C472 717 562 707 634 653 C714 593 754 512 758 432 C778 428 794 418 806 404 Z',
  );
  static final _stem = _path('M796 408 C836 420 868 450 884 494');
  static const _leaves = [
    (826.0, 419.0, -42.0, 74.0, 26.0),
    (842.0, 430.0, 104.0, 70.0, 25.0),
    (866.0, 458.0, -16.0, 74.0, 26.0),
    (882.0, 488.0, 74.0, 76.0, 27.0),
  ];

  /// Lit un tracé fait de points de départ et de courbes.
  static Path _path(String text) {
    final path = Path();
    final words = text.split(' ');
    double number(int i) => double.parse(words[i].replaceAll('C', ''));
    path.moveTo(double.parse(words[0].substring(1)), number(1));
    for (var i = 2; i + 5 < words.length; i += 6) {
      path.cubicTo(
        number(i),
        number(i + 1),
        number(i + 2),
        number(i + 3),
        number(i + 4),
        number(i + 5),
      );
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    // Le dessin va de 172 à 958 en largeur et de 84 à 750 en hauteur.
    final scale = size.shortestSide / 800;
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-565, -418);
    final fill = Paint()..color = color;
    // Le vide entre les plumes laisse voir ce qui est derrière.
    final cut = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeWidth = 32
      ..strokeJoin = StrokeJoin.round;
    final hole = Paint()..blendMode = BlendMode.clear;
    canvas.saveLayer(const Rect.fromLTRB(150, 60, 980, 780), Paint());
    void turned(double angle, VoidCallback draw) {
      canvas
        ..save()
        ..translate(604, 500)
        ..rotate(angle)
        ..translate(-604, -500);
      draw();
      canvas.restore();
    }

    turned(flap * -.2, () => canvas.drawPath(_farWing, fill));
    for (final part in [_body, _wing]) {
      turned(part == _wing ? flap * .3 : 0, () {
        canvas.drawPath(part, cut);
        canvas.drawPath(part, hole);
        canvas.drawPath(part, fill);
      });
    }
    if (asleep) {
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(708, 364), radius: 20),
        .3,
        2.5,
        false,
        Paint()
          ..blendMode = BlendMode.clear
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 11,
      );
    } else {
      canvas.drawCircle(const Offset(708, 372), 16, hole);
    }
    canvas.restore();
    final olive = Paint()..color = branch;
    canvas.drawPath(
      _stem,
      Paint()
        ..color = olive.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round,
    );
    for (final (x, y, angle, length, width) in _leaves) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle * 3.14159 / 180);
      canvas.drawPath(
        Path()
          ..cubicTo(length / 4, -width, length * .75, -width, length, 0)
          ..cubicTo(length * .75, width, length / 4, width, 0, 0),
        olive,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DovePainter old) =>
      old.color != color || old.flap != flap || old.asleep != asleep;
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
          color: Nuit.fort,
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
  Widget build(BuildContext context) => NuitBackground(child: child);
}
