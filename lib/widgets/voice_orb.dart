import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';

import '../ui.dart';

import 'colombe_brand.dart';
import 'nuit.dart';

enum VoiceMood { connecting, listening, thinking, speaking, paused }

/// La colombe vivante : elle respire, bat des ailes, et l'eau de lumière qui
/// l'entoure suit la voix. Elle aspire les sons quand elle écoute, tourbillonne
/// quand elle réfléchit, et envoie des vagues quand elle parle.
class VoiceOrb extends StatefulWidget {
  const VoiceOrb({super.key, required this.mood, this.level, this.size = 280});
  final VoiceMood mood;

  /// Volume du son en ce moment, de 0 à 1.
  final ValueNotifier<double>? level;
  final double size;

  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

class _VoiceOrbState extends State<VoiceOrb>
    with SingleTickerProviderStateMixin {
  final _life = OrbLife();
  late final Ticker _ticker = createTicker(_tick);
  Duration _before = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _life.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final step = (now - _before).inMicroseconds / 1e6;
    _before = now;
    _life.advance(step, widget.mood, widget.level?.value ?? 0);
  }

  Offset _from(Offset place) {
    final half = widget.size / 2;
    final far = (place - Offset(half, half)) / half;
    return far.distance > 1 ? far / far.distance : far;
  }

  @override
  Widget build(BuildContext context) {
    // Économie de batterie ou « moins d'animations » : elle reste vivante,
    // mais lente et sans éclats.
    _life.calm = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: Listener(
        onPointerDown: (e) => _life.touch(_from(e.localPosition), true),
        onPointerMove: (e) => _life.touch(_from(e.localPosition), false),
        onPointerHover: (e) => _life.touch(_from(e.localPosition), false),
        onPointerUp: (_) => _life.release(),
        onPointerCancel: (_) => _life.release(),
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _OrbPainter(_life, NuitTheme.now.light),
        ),
      ),
    );
  }
}

/// Le mouvement, séparé du dessin. Tout glisse d'un état à l'autre : rien ne saute.
class OrbLife extends ChangeNotifier {
  OrbLife() {
    final chance = math.Random(7);
    for (var i = 0; i < 72; i++) {
      final high = 1 - 2 * (i + .5) / 72;
      dust.add((
        turn: i * 2.399963,
        high: high,
        far: .82 + chance.nextDouble() * .5,
        size: .7 + chance.nextDouble() * 1.5,
        beat: chance.nextDouble() * 6.28,
        color: i % 3,
      ));
    }
  }

  static const bandCount = 20;
  bool calm = false;

  /// Le temps du mouvement : il va plus vite quand la colombe réfléchit.
  double time = 0, clock = 0;

  /// La voix lissée, et sa moyenne récente pour reconnaître un éclat.
  double voice = 0, _usual = 0;

  /// 1 : les vagues sortent. -1 : elles entrent.
  double flow = 0;
  double whirl = 0, glow = .6, awake = 0, spin = 0, flap = 0, _wing = 0;
  Offset gaze = Offset.zero, _wanted = Offset.zero;
  final bands = List<double>.filled(bandCount, 0);
  final dust =
      <
        ({
          double turn,
          double high,
          double far,
          double size,
          double beat,
          int color,
        })
      >[];
  final waves = <({double age, bool out, double force})>[];
  double _since = 0;

  /// Un bruit doux et sans fin : jamais deux fois le même dessin.
  static double drift(double angle, double t) =>
      (math.sin(angle * 2 + t * .9) +
          .6 * math.sin(angle * 3 - t * 1.31 + 1.7) +
          .38 * math.sin(angle * 5 + t * 1.87 + .6)) /
      1.98;

  void touch(Offset place, bool hit) {
    _wanted = place;
    if (hit && !calm) _wave(true, .8);
  }

  void release() => _wanted = Offset.zero;

  void _wave(bool out, double force) {
    if (waves.length < 6) waves.add((age: 0, out: out, force: force));
  }

  void advance(double seconds, VoiceMood mood, double level) {
    // Après une pause de l'écran, on reprend sans bond.
    final step = seconds.clamp(0.0, .05);
    if (step == 0) return;
    double near(double from, double to, double speed) =>
        from + (to - from) * (1 - math.exp(-step * speed));
    clock += step;
    final speaking = mood == VoiceMood.speaking,
        listening = mood == VoiceMood.listening,
        busy = mood == VoiceMood.thinking || mood == VoiceMood.connecting,
        asleep = mood == VoiceMood.paused;

    // La voix arrive par petits paquets : le rythme des syllabes comble les trous.
    final syllables =
        .72 +
        .28 *
            math.sin(clock * 11.3 + math.sin(clock * 3.1) * 1.6) *
            math.sin(clock * 5.2 + .8);
    final heard = switch (mood) {
      VoiceMood.paused => 0.0,
      VoiceMood.thinking => .24 + .1 * math.sin(clock * 3.4),
      VoiceMood.connecting => .2 + .14 * math.sin(clock * 4.4),
      VoiceMood.speaking => math.max(level.clamp(0.0, 1.0), .22) * syllables,
      VoiceMood.listening => math.max(
        level.clamp(0.0, 1.0),
        .07 + .05 * math.sin(clock * 1.5),
      ),
    };
    voice = near(voice, heard, heard > voice ? 20 : 6.5);
    _usual = near(_usual, voice, 1.6);

    final slow = calm ? .4 : 1.0;
    time +=
        step *
        slow *
        (asleep
            ? .22
            : busy
            ? 2.1
            : .85 + voice * 1.7);
    flow = near(
      flow,
      speaking
          ? 1
          : listening
          ? -1
          : 0,
      3,
    );
    whirl = near(whirl, busy ? 1 : 0, 2.4);
    awake = near(awake, asleep ? 0 : 1, 3);
    glow = near(glow, asleep ? .3 : .72 + voice * .5, 5);
    spin += step * slow * (.18 + whirl * 1.9 + voice * .5) * (asleep ? .3 : 1);
    gaze = Offset(near(gaze.dx, _wanted.dx, 6), near(gaze.dy, _wanted.dy, 6));

    // Les ailes battent plus fort avec la voix, et se posent quand elle dort.
    _wing += step * slow * (1.6 + voice * 9 + whirl * 4);
    flap = math.sin(_wing) * (.12 + voice * .95 + whirl * .25) * awake;

    for (var i = 0; i < bandCount; i++) {
      final own =
          .5 +
          .5 *
              math.sin(clock * (4.1 + i % 5 * 1.3) + i * 2.4) *
              math.sin(clock * 2.3 + i * 1.1);
      final aim = voice * (.25 + .9 * own);
      bands[i] = near(bands[i], aim, aim > bands[i] ? 22 : 7);
    }

    // Un éclat de voix lance une vague ; elle sort ou elle entre.
    _since += step;
    final burst = voice > _usual * 1.22 + .05 && _since > .24;
    if (!calm && (speaking || listening) && burst) {
      _since = 0;
      _wave(speaking, .35 + voice * .65);
    }
    for (var i = waves.length - 1; i >= 0; i--) {
      final wave = waves[i], age = wave.age + step / 1.25;
      if (age >= 1) {
        waves.removeAt(i);
      } else {
        waves[i] = (age: age, out: wave.out, force: wave.force);
      }
    }
    notifyListeners();
  }

  /// La force de la voix dans une direction, sans angle vif entre deux bandes.
  double band(double angle) {
    final place = angle / (2 * math.pi) * bandCount, i = place.floor();
    final part = place - i, soft = part * part * (3 - 2 * part);
    final a = bands[i % bandCount], b = bands[(i + 1) % bandCount];
    return a + (b - a) * soft;
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter(this.life, this.light) : super(repaint: life);
  final OrbLife life;
  final bool light;

  static const _night = [
    Color(0xFF5CE1F2),
    Color(0xFFA78BFA),
    Color(0xFFF472B6),
  ];
  static const _day = [Color(0xFF0E9FBF), Color(0xFF6D4AF0), Color(0xFFDB2F86)];

  /// Une ligne fermée, ronde partout.
  static Path _smooth(List<Offset> points) {
    Offset half(int i) =>
        (points[i % points.length] + points[(i + 1) % points.length]) / 2;
    final path = Path()..moveTo(half(0).dx, half(0).dy);
    for (var i = 1; i <= points.length; i++) {
      final knee = points[i % points.length], end = half(i);
      path.quadraticBezierTo(knee.dx, knee.dy, end.dx, end.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final colors = light ? _day : _night,
        blend = light ? BlendMode.srcOver : BlendMode.plus,
        wide = size.shortestSide,
        base = wide * .255 * (1 + life.voice * .05),
        breath = math.sin(life.time * 1.2) * .012,
        center = size.center(Offset.zero) + life.gaze * wide * .018,
        t = life.time,
        voice = life.voice,
        glow = life.glow;
    Color tint(int i, double strength) =>
        colors[i % 3].withValues(alpha: strength.clamp(0.0, 1.0));

    // La lueur qui respire.
    final far = wide * .5;
    canvas.drawCircle(
      center,
      far,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          far,
          [
            tint(0, .34 * glow),
            tint(1, .17 * glow),
            tint(2, .05 * glow),
            tint(2, 0),
          ],
          const [.3, .56, .78, 1],
        ),
    );

    // Les vagues : elles sortent quand elle parle, elles entrent quand elle écoute.
    for (final wave in life.waves) {
      final way = wave.out ? wave.age : 1 - wave.age,
          ease = 1 - math.pow(1 - way, 2).toDouble(),
          fade = math.sin(math.pi * math.pow(wave.age, .6)) * wave.force;
      canvas.drawCircle(
        center,
        base * 1.1 + (far * .98 - base * 1.1) * ease,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 + 3.2 * (1 - way) * wave.force
          ..blendMode = blend
          ..color = tint(wave.out ? 0 : 1, .55 * fade),
      );
    }

    _dust(canvas, center, base, wide, blend, tint, front: false);

    // Quatre nappes d'eau de lumière.
    const count = 64;
    for (var layer = 3; layer >= 0; layer--) {
      final points = <Offset>[
        for (var i = 0; i < count; i++)
          () {
            final angle = i / count * 2 * math.pi,
                turned = angle + life.spin * (layer.isEven ? .5 : -.35),
                ripple =
                    math.sin(angle * (6 + layer) - t * 5 * life.flow + layer) *
                    voice *
                    .035,
                swell =
                    OrbLife.drift(turned, t + layer * 2.7) *
                    (.032 + voice * .085 + life.whirl * .03),
                push =
                    life.band((turned + layer * .9) % (2 * math.pi)) *
                    (.3 - layer * .035);
            final radius =
                base *
                (1.09 + layer * .075 + breath + (swell + ripple) * 1.9 + push);
            return center +
                Offset(math.cos(angle) * radius, math.sin(angle) * radius);
          }(),
      ];
      final path = _smooth(points);
      canvas
        ..drawPath(
          path,
          Paint()
            ..blendMode = blend
            ..shader = ui.Gradient.radial(
              center,
              base * 1.65,
              [tint(layer, 0), tint(layer, (light ? .2 : .26) * glow)],
              const [.52, 1],
            ),
        )
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (layer == 0 ? 2.4 : 1.3) * wide / 280
            ..blendMode = blend
            ..shader = ui.Gradient.sweep(
              center,
              [
                tint(layer, .95 * glow),
                tint(layer + 1, .3 * glow),
                tint(layer + 2, .8 * glow),
                tint(layer, .95 * glow),
              ],
              const [0, .36, .7, 1],
              TileMode.clamp,
              0,
              2 * math.pi,
              Matrix4.translationValues(center.dx, center.dy, 0)
                  .multiplied(Matrix4.rotationZ(t * .55 + layer * 1.6))
                  .multiplied(
                    Matrix4.translationValues(-center.dx, -center.dy, 0),
                  )
                  .storage,
            ),
        );
    }

    _core(canvas, center, base * (1 + breath), t, voice, tint);
    _rings(canvas, center, base, blend, tint);
    _dust(canvas, center, base, wide, blend, tint, front: true);

    // La colombe : elle flotte, regarde le doigt et bat des ailes.
    final dove = wide * .31 * (1 + voice * .13);
    canvas
      ..save()
      ..translate(
        center.dx + life.gaze.dx * wide * .03,
        center.dy +
            life.gaze.dy * wide * .03 +
            math.sin(t * 1.35) * wide * .012 * life.awake,
      )
      ..rotate(math.sin(t * .8) * .06 * life.awake + life.gaze.dx * .1)
      ..translate(-dove / 2, -dove / 2);
    // Une ombre douce : la colombe reste nette, même dans la lumière.
    final heart = Offset(dove / 2, dove / 2);
    canvas.drawCircle(
      heart,
      dove * .78,
      Paint()
        ..shader = ui.Gradient.radial(
          heart,
          dove * .78,
          const [Color(0x8C0B1040), Color(0x660B1040), Color(0x000B1040)],
          const [0, .55, 1],
        ),
    );
    paintDove(
      canvas,
      Size.square(dove),
      Colors.white.withValues(alpha: .7 + .3 * life.awake),
      flap: life.flap.clamp(-1.0, 1.0),
      asleep: life.awake < .4,
    );
    canvas.restore();
  }

  /// Une bille de verre où des lumières liquides se mélangent.
  void _core(
    Canvas canvas,
    Offset center,
    double base,
    double t,
    double voice,
    Color Function(int, double) tint,
  ) {
    final round = Rect.fromCircle(center: center, radius: base);
    canvas
      ..save()
      ..clipPath(Path()..addOval(round))
      ..drawRect(
        round,
        Paint()
          ..shader = ui.Gradient.radial(
            center + Offset(-base * .2, -base * .3),
            base * 1.5,
            const [Color(0xFF4A50D8), Color(0xFF232A86), Color(0xFF0D1138)],
            const [0, .5, 1],
          ),
      );
    for (var i = 0; i < 3; i++) {
      final place =
          center +
          Offset(
            math.sin(t * (.7 + i * .23) + i * 2.1) * base * .52,
            math.cos(t * (.55 + i * .31) + i * 1.3) * base * .52,
          );
      final wide = base * (.76 + .16 * math.sin(t + i * 2) + voice * .12);
      canvas.drawCircle(
        place,
        wide,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(place, wide, [
            _night[i].withValues(
              alpha: math.min(.34, (.3 + voice * .12) * life.glow),
            ),
            _night[i].withValues(alpha: 0),
          ]),
      );
    }
    canvas.drawRect(
      round,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          base,
          const [Color(0x00000000), Color(0x00000000), Color(0x66060A2A)],
          const [0, .66, 1],
        ),
    );
    final shine = center + Offset(-base * .34, -base * .5) + life.gaze * 6;
    canvas
      ..drawCircle(
        shine,
        base * .5,
        Paint()
          ..shader = ui.Gradient.radial(shine, base * .5, const [
            Color(0x33FFFFFF),
            Color(0x00FFFFFF),
          ]),
      )
      ..restore()
      ..drawCircle(
        center,
        base,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = Colors.white.withValues(alpha: .26 * life.glow),
      );
  }

  /// Deux orbites penchées, chacune avec sa perle et sa traîne.
  void _rings(
    Canvas canvas,
    Offset center,
    double base,
    BlendMode blend,
    Color Function(int, double) tint,
  ) {
    for (var ring = 0; ring < 2; ring++) {
      final lean = (ring == 0 ? .5 : -.62) + math.sin(life.time * .3) * .16,
          flat = .38 + .1 * math.sin(life.time * .41 + ring * 2),
          wide = base * (1.62 + ring * .13 + life.voice * .12),
          head = life.spin * (ring == 0 ? 1.7 : -1.35) + ring * 2.4,
          way = ring == 0 ? -1 : 1;
      Offset at(double angle) {
        final x = math.cos(angle) * wide, y = math.sin(angle) * wide * flat;
        return center +
            Offset(
              x * math.cos(lean) - y * math.sin(lean),
              x * math.sin(lean) + y * math.cos(lean),
            );
      }

      const parts = 26;
      for (var i = 0; i < parts; i++) {
        final fade = 1 - i / parts;
        canvas.drawLine(
          at(head + way * i * .085),
          at(head + way * (i + 1) * .085),
          Paint()
            ..strokeWidth = .6 + 2.2 * fade
            ..blendMode = blend
            ..color = tint(ring * 2, .75 * fade * fade * life.glow),
        );
      }
      final bead = at(head);
      canvas
        ..drawCircle(
          bead,
          9,
          Paint()
            ..shader = ui.Gradient.radial(bead, 9, [
              tint(ring * 2, .7 * life.glow),
              tint(ring * 2, 0),
            ]),
        )
        ..drawCircle(
          bead,
          2.6,
          Paint()
            ..color = (light ? tint(ring * 2, 1) : Colors.white).withValues(
              alpha: life.glow.clamp(0.0, 1.0),
            ),
        );
    }
  }

  /// Une poussière d'étoiles sur une sphère : une moitié passe derrière.
  void _dust(
    Canvas canvas,
    Offset center,
    double base,
    double wide,
    BlendMode blend,
    Color Function(int, double) tint, {
    required bool front,
  }) {
    final paint = Paint()..blendMode = blend;
    for (final grain in life.dust) {
      final flat = math.sqrt(1 - grain.high * grain.high),
          angle = grain.turn + life.spin * (.7 + grain.far * .5),
          deep = math.sin(angle) * flat;
      if (deep >= 0 != front) continue;
      final pulse = math.sin(life.time * 1.4 + grain.beat);
      final away =
          base *
          (1.42 +
              (grain.far - 1) * .62 +
              pulse * .05 +
              life.voice * (.3 + .14 * life.flow) * grain.far -
              life.whirl * .1);
      final place =
          center +
          Offset(
            math.cos(angle) * flat * away,
            (grain.high * .92 + deep * .24) * away,
          );
      paint.color = tint(
        grain.color,
        (.3 + .5 * (deep + 1) / 2 + pulse * .15) * life.glow,
      );
      canvas.drawCircle(
        place,
        grain.size * (.65 + .5 * (deep + 1) / 2) * wide / 280,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_OrbPainter old) => old.life != life || old.light != light;
}
