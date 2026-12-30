import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../services/media_service.dart';
import '../ui.dart';
import 'colombe_brand.dart';
import 'nuit.dart';

enum _Move { fly, jump, shake, nod, sleep, spin, beat, dance, peek }

enum _Prop {
  none,
  sun,
  moon,
  hearts,
  confetti,
  balloons,
  stars,
  rain,
  notes,
  books,
  lines,
}

/// Un GIF de COLOMBE : dessiné par l'application, donc net, traduit et sans
/// données mobiles. Rien n'est copié d'ailleurs.
class ColombeGif {
  const ColombeGif._(
    this.id,
    this.label,
    this._move,
    this._prop,
    this._top,
    this._low,
  ) : _sign = null;

  /// Un sticker : la colombe seule, avec un objet, sans carte autour.
  const ColombeGif._sticker(
    this.id,
    this.label,
    this._move,
    this._top,
    String this._sign,
  ) : _prop = _Prop.none,
      _low = _top;
  final String? _sign;
  bool get sticker => _sign != null;
  final String id, label;
  final _Move _move;
  final _Prop _prop;
  final int _top, _low;

  String get code => 'colombe:$id';

  static const all = [
    ColombeGif._(
      'bonjour',
      'Bonjour !',
      _Move.fly,
      _Prop.sun,
      0xFF38A9F0,
      0xFF1C6FD8,
    ),
    ColombeGif._(
      'merci',
      'Merci !',
      _Move.nod,
      _Prop.hearts,
      0xFFEE5C9A,
      0xFFB62D7F,
    ),
    ColombeGif._(
      'bravo',
      'Bravo !',
      _Move.jump,
      _Prop.confetti,
      0xFF8B5CF6,
      0xFF5B34C9,
    ),
    ColombeGif._(
      'rire',
      'Trop drôle !',
      _Move.dance,
      _Prop.stars,
      0xFFF59E2E,
      0xFFD9621B,
    ),
    ColombeGif._(
      'jetaime',
      'Je t’aime',
      _Move.beat,
      _Prop.hearts,
      0xFFF0506E,
      0xFFB51F53,
    ),
    ColombeGif._(
      'daccord',
      'D’accord',
      _Move.nod,
      _Prop.none,
      0xFF19A974,
      0xFF0B7352,
    ),
    ColombeGif._(
      'oui',
      'Oui !',
      _Move.jump,
      _Prop.stars,
      0xFF17B3A6,
      0xFF0A6E8C,
    ),
    ColombeGif._(
      'non',
      'Non…',
      _Move.shake,
      _Prop.none,
      0xFF64748B,
      0xFF334155,
    ),
    ColombeGif._(
      'enroute',
      'J’arrive !',
      _Move.fly,
      _Prop.lines,
      0xFF2F80F5,
      0xFF3B3FCB,
    ),
    ColombeGif._(
      'attends',
      'Attends-moi',
      _Move.peek,
      _Prop.lines,
      0xFFEF8A2C,
      0xFFB9490F,
    ),
    ColombeGif._(
      'courage',
      'Courage !',
      _Move.beat,
      _Prop.sun,
      0xFFF2700F,
      0xFFC2340F,
    ),
    ColombeGif._(
      'desole',
      'Désolé',
      _Move.shake,
      _Prop.rain,
      0xFF5B7DB1,
      0xFF2F4A7A,
    ),
    ColombeGif._(
      'triste',
      'Je suis triste',
      _Move.sleep,
      _Prop.rain,
      0xFF4B6B9A,
      0xFF243A60,
    ),
    ColombeGif._(
      'etudie',
      'J’étudie',
      _Move.nod,
      _Prop.books,
      0xFF2E7DD7,
      0xFF1C4AA0,
    ),
    ColombeGif._(
      'devoir',
      'Devoir fini !',
      _Move.jump,
      _Prop.confetti,
      0xFF14A66C,
      0xFF0A6B5B,
    ),
    ColombeGif._(
      'reussi',
      'J’ai réussi !',
      _Move.spin,
      _Prop.stars,
      0xFFE3A008,
      0xFFB45309,
    ),
    ColombeGif._(
      'felicitations',
      'Félicitations !',
      _Move.spin,
      _Prop.confetti,
      0xFFD946A6,
      0xFF7E22CE,
    ),
    ColombeGif._(
      'anniversaire',
      'Joyeux anniversaire !',
      _Move.jump,
      _Prop.balloons,
      0xFF7C5CFC,
      0xFFDB2777,
    ),
    ColombeGif._(
      'musique',
      'On danse ?',
      _Move.dance,
      _Prop.notes,
      0xFF9333EA,
      0xFF4C1D95,
    ),
    ColombeGif._(
      'appelle',
      'Appelle-moi',
      _Move.shake,
      _Prop.notes,
      0xFF10A37F,
      0xFF0E6F8E,
    ),
    ColombeGif._(
      'bienvenue',
      'Bienvenue',
      _Move.peek,
      _Prop.confetti,
      0xFF0EA5C6,
      0xFF1D4ED8,
    ),
    ColombeGif._(
      'paix',
      'La paix',
      _Move.fly,
      _Prop.none,
      0xFF56B6F2,
      0xFF2A6FBF,
    ),
    ColombeGif._(
      'bonsoir',
      'Bonsoir',
      _Move.nod,
      _Prop.moon,
      0xFF3B3B98,
      0xFF1B1B52,
    ),
    ColombeGif._(
      'bonnenuit',
      'Bonne nuit',
      _Move.sleep,
      _Prop.moon,
      0xFF27306E,
      0xFF0F1338,
    ),
    ColombeGif._(
      'bonneannee',
      'Bonne année !',
      _Move.jump,
      _Prop.stars,
      0xFF312E81,
      0xFFBE185D,
    ),
    ColombeGif._(
      'aurevoir',
      'Au revoir',
      _Move.fly,
      _Prop.lines,
      0xFFEE7A5A,
      0xFFB03A68,
    ),
  ];

  /// Dessinés pour COLOMBE, pour la classe et pour la vie de tous les jours.
  static const stickers = [
    ColombeGif._sticker('sbravo', 'Bravo !', _Move.jump, 0xFF7C4DFF, '🥇'),
    ColombeGif._sticker(
      'scompris',
      'J’ai compris',
      _Move.nod,
      0xFF0E9F6E,
      '💡',
    ),
    ColombeGif._sticker(
      'squestion',
      'Une question',
      _Move.shake,
      0xFF2F6BFF,
      '✋',
    ),
    ColombeGif._sticker('sdevoir', 'Devoir fini', _Move.jump, 0xFF0891B2, '✅'),
    ColombeGif._sticker('sexamen', 'J’étudie', _Move.nod, 0xFF4F46E5, '📚'),
    ColombeGif._sticker(
      'sretard',
      'Je suis en retard',
      _Move.fly,
      0xFFE8590C,
      '⏰',
    ),
    ColombeGif._sticker('ssilence', 'Silence', _Move.shake, 0xFF475569, '🤫'),
    ColombeGif._sticker('smerci', 'Merci !', _Move.nod, 0xFFD6336C, '🙏'),
    ColombeGif._sticker('scoeur', 'Avec amour', _Move.beat, 0xFFE03157, '❤️'),
    ColombeGif._sticker('srire', 'Trop drôle', _Move.dance, 0xFFF08C00, '😂'),
    ColombeGif._sticker(
      'striste',
      'Je suis triste',
      _Move.sleep,
      0xFF3B6FB6,
      '😢',
    ),
    ColombeGif._sticker('scourage', 'Courage !', _Move.beat, 0xFFC2410C, '💪'),
    ColombeGif._sticker('smange', 'À table !', _Move.dance, 0xFF2B8A3E, '🍲'),
    ColombeGif._sticker('spluie', 'Il pleut', _Move.sleep, 0xFF1C7ED6, '☔'),
    ColombeGif._sticker(
      'sfete',
      'C’est la fête',
      _Move.dance,
      0xFFAE3EC9,
      '🎉',
    ),
    ColombeGif._sticker('snuit', 'Bonne nuit', _Move.sleep, 0xFF364FC7, '🌙'),
  ];

  static ColombeGif? find(String code) =>
      [...all, ...stickers].where((gif) => gif.code == code).firstOrNull;
}

class _Scene extends CustomPainter {
  const _Scene(this.gif, this.t);
  final ColombeGif gif;

  /// 0 à 1, puis on recommence.
  final double t;

  static double _wave(double t, [double times = 1]) =>
      math.sin(t * times * 2 * math.pi);

  /// Un hasard toujours pareil, de 0 à 1.
  static double _some(int i, int salt) {
    final x = math.sin(i * 12.9898 + salt * 78.233) * 43758.5453;
    return x - x.floorToDouble();
  }

  void _props(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final white = Paint()..color = Colors.white;
    switch (gif._prop) {
      case _Prop.none:
        break;
      case _Prop.sun:
        final center = Offset(w * .82, h * .2);
        final ray = Paint()
          ..color = const Color(0xFFFFE08A)
          ..strokeWidth = w * .018
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 8; i++) {
          final angle = (i / 8 + t / 8) * 2 * math.pi;
          final way = Offset(math.cos(angle), math.sin(angle));
          canvas.drawLine(
            center + way * w * .12,
            center + way * w * (.155 + .015 * _wave(t, 3)),
            ray,
          );
        }
        canvas.drawCircle(center, w * .085, Paint()..color = ray.color);
      case _Prop.moon:
        final moon = Path.combine(
          PathOperation.difference,
          Path()..addOval(
            Rect.fromCircle(center: Offset(w * .8, h * .2), radius: w * .1),
          ),
          Path()..addOval(
            Rect.fromCircle(center: Offset(w * .75, h * .17), radius: w * .09),
          ),
        );
        canvas.drawPath(moon, Paint()..color = const Color(0xFFFFE9A8));
        for (var i = 0; i < 9; i++) {
          canvas.drawCircle(
            Offset(w * _some(i, 1), h * .6 * _some(i, 2)),
            w * .009 * (1.2 + _wave(t + _some(i, 3), 2).abs()),
            white,
          );
        }
      case _Prop.hearts:
        for (var i = 0; i < 7; i++) {
          final at = (t + i / 7) % 1;
          final x = w * (.1 + .8 * _some(i, 4)) + _wave(at, 2) * w * .03;
          final s = w * (.05 + .035 * _some(i, 5));
          canvas
            ..save()
            ..translate(x, h * (.95 - at * .95))
            ..scale(s);
          canvas.drawPath(
            Path()
              ..moveTo(0, .35)
              ..cubicTo(-1.1, -.4, -.55, -1.05, 0, -.45)
              ..cubicTo(.55, -1.05, 1.1, -.4, 0, .35),
            Paint()
              ..color = Colors.white.withValues(
                alpha: math.sin(at * math.pi) * .85,
              ),
          );
          canvas.restore();
        }
      case _Prop.confetti:
        const colors = [
          Color(0xFFFFD84D),
          Color(0xFF7CF0C5),
          Color(0xFFFFFFFF),
          Color(0xFFFF9BC7),
          Color(0xFF8AD8FF),
        ];
        for (var i = 0; i < 26; i++) {
          final at = (t + _some(i, 6)) % 1;
          canvas
            ..save()
            ..translate(
              w * _some(i, 7) + _wave(at + _some(i, 8), 2) * w * .04,
              h * (at * 1.15 - .08),
            )
            ..rotate(at * 9 + i);
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset.zero,
              width: w * .034,
              height: w * .018,
            ),
            Paint()..color = colors[i % 5],
          );
          canvas.restore();
        }
      case _Prop.balloons:
        const colors = [
          Color(0xFFFFD84D),
          Color(0xFF7CF0C5),
          Color(0xFFFF9BC7),
        ];
        for (var i = 0; i < 6; i++) {
          final at = (t + i / 6) % 1;
          final center = Offset(
            w * (.08 + .84 * ((i * .37) % 1)) + _wave(at, 2) * w * .02,
            h * (1.1 - at * 1.3),
          );
          canvas
            ..drawLine(
              center,
              center + Offset(0, w * .2),
              Paint()
                ..color = const Color(0x88FFFFFF)
                ..strokeWidth = w * .006,
            )
            ..drawOval(
              Rect.fromCenter(center: center, width: w * .11, height: w * .135),
              Paint()..color = colors[i % 3],
            );
        }
      case _Prop.stars:
        for (var i = 0; i < 10; i++) {
          final glow = (_wave(t + _some(i, 9), 2) + 1) / 2;
          canvas
            ..save()
            ..translate(w * _some(i, 10), h * .8 * _some(i, 11))
            ..scale(w * (.018 + .03 * glow));
          canvas.drawPath(
            Path()
              ..moveTo(0, -1)
              ..quadraticBezierTo(.12, -.12, 1, 0)
              ..quadraticBezierTo(.12, .12, 0, 1)
              ..quadraticBezierTo(-.12, .12, -1, 0)
              ..quadraticBezierTo(-.12, -.12, 0, -1),
            Paint()..color = Color.fromRGBO(255, 240, 176, .35 + .65 * glow),
          );
          canvas.restore();
        }
      case _Prop.rain:
        final drop = Paint()
          ..color = const Color(0x99CFE4FF)
          ..strokeWidth = w * .009
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 18; i++) {
          final at = (t * 2 + _some(i, 12)) % 1;
          final start = Offset(w * _some(i, 13), h * (at * 1.1 - .05));
          canvas.drawLine(start, start + Offset(-w * .012, h * .06), drop);
        }
      case _Prop.notes:
        for (var i = 0; i < 6; i++) {
          final at = (t + i / 6) % 1;
          final center = Offset(
            w * (.12 + .76 * _some(i, 14)) + _wave(at, 2) * w * .04,
            h * (.85 - at * .8),
          );
          final ink = Paint()
            ..color = Colors.white.withValues(alpha: math.sin(at * math.pi))
            ..strokeWidth = w * .014;
          canvas
            ..drawOval(
              Rect.fromCenter(center: center, width: w * .055, height: w * .04),
              ink,
            )
            ..drawLine(
              center + Offset(w * .022, 0),
              center + Offset(w * .022, -w * .1),
              ink,
            )
            ..drawLine(
              center + Offset(w * .022, -w * .1),
              center + Offset(w * .055, -w * .075),
              ink,
            );
        }
      case _Prop.books:
        const colors = [
          Color(0xFFFFD84D),
          Color(0xFFFF8FA3),
          Color(0xFF7CF0C5),
        ];
        for (var i = 0; i < 3; i++) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(w * (.5 + .015 * i), h * (.77 - i * .055)),
                width: w * (.5 - i * .06),
                height: h * .05,
              ),
              Radius.circular(w * .012),
            ),
            Paint()..color = colors[i],
          );
        }
      case _Prop.lines:
        final wind = Paint()
          ..color = const Color(0x77FFFFFF)
          ..strokeWidth = w * .014
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 8; i++) {
          final at = (t * 2 + _some(i, 15)) % 1;
          final start = Offset(
            w * (1.1 - at * 1.4),
            h * (.12 + .68 * _some(i, 16)),
          );
          canvas.drawLine(start, start + Offset(w * .16, 0), wind);
        }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size, w = size.width;
    if (!gif.sticker) {
      canvas.drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(gif._top), Color(gif._low)],
          ).createShader(area),
      );
    }
    _props(canvas, size);
    var x = 0.0, y = 0.0, turn = 0.0, scale = 1.0, flap = 0.0;
    switch (gif._move) {
      case _Move.fly:
        (x, y, turn, flap) = (
          _wave(t) * .05,
          _wave(t, 2) * .035,
          _wave(t) * .06,
          _wave(t, 4),
        );
      case _Move.jump:
        final up = _wave(t, 1.5).abs();
        (y, flap, scale) = (-.12 * up + .03, up * 2 - 1, 1 + .05 * up);
      case _Move.shake:
        final now = t < .6 ? _wave(t, 5) * (1 - t / .6) : 0.0;
        (x, turn) = (now * .05, now * .14);
      case _Move.nod:
        (turn, y, flap) = (
          _wave(t, 2) * .09,
          _wave(t, 2).abs() * -.02,
          _wave(t, 2) * .35,
        );
      case _Move.sleep:
        (y, scale, turn) = (.03 + _wave(t) * .008, 1 + _wave(t) * .025, .1);
      case _Move.spin:
        final k = Curves.easeInOutCubic.transform((t * 1.6).clamp(0, 1));
        (turn, y, flap) = (
          k * 2 * math.pi,
          -.08 * math.sin(k * math.pi),
          _wave(t, 4),
        );
      case _Move.beat:
        final beat = math.pow(math.max(0, _wave(t, 2)), 3).toDouble();
        (scale, flap) = (1 + .13 * beat, beat);
      case _Move.dance:
        (x, turn, flap) = (
          _wave(t, 2) * .07,
          _wave(t, 2) * .22,
          _wave(t, 4) * .8,
        );
      case _Move.peek:
        final k = Curves.elasticOut.transform((t * 2.2).clamp(0, 1));
        (x, flap) = (-(1 - k) * .7, _wave(t, 3) * .5);
    }
    final dove = w * .56;
    canvas
      ..save()
      ..translate(w * (.5 + x), size.height * (.43 + y))
      ..rotate(turn)
      ..scale(scale)
      ..translate(-dove / 2, -dove / 2);
    final asleep = gif._move == _Move.sleep;
    if (gif.sticker) {
      // Un bord blanc : le sticker se voit sur tous les fonds.
      final edge = w * .022;
      for (var i = 0; i < 12; i++) {
        final angle = i / 12 * 2 * math.pi;
        canvas
          ..save()
          ..translate(math.cos(angle) * edge, math.sin(angle) * edge);
        paintDove(
          canvas,
          Size.square(dove),
          Colors.white,
          flap: flap,
          asleep: asleep,
          branch: Colors.white,
        );
        canvas.restore();
      }
    }
    paintDove(
      canvas,
      Size.square(dove),
      gif.sticker ? Color(gif._top) : Colors.white,
      flap: flap,
      asleep: asleep,
      branch: Color(gif.sticker ? 0xFF2FB36B : 0xFF8FE8AE),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Scene old) => old.t != t || old.gif != gif;
}

/// Un GIF de COLOMBE qui bouge. Immobile si la personne préfère moins de mouvements.
class ColombeGifView extends StatefulWidget {
  const ColombeGifView(this.gif, {super.key, this.size = 190});
  final ColombeGif gif;
  final double size;

  @override
  State<ColombeGifView> createState() => _ColombeGifViewState();
}

class _ColombeGifViewState extends State<ColombeGifView>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
    value: .18,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        '${tr(widget.gif.sticker ? 'Sticker' : 'GIF')} : ${tr(widget.gif.label)}',
    excludeSemantics: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(widget.size * .09),
      child: SizedBox.square(
        dimension: widget.size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _clock,
                builder: (_, _) =>
                    CustomPaint(painter: _Scene(widget.gif, _clock.value)),
              ),
            ),
            if (widget.gif._sign case final sign?)
              Align(
                alignment: const Alignment(.92, -.86),
                child: Text.user(
                  sign,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: widget.size * .25, height: 1.15),
                ),
              ),
            Align(
              alignment: const Alignment(0, .88),
              child: FractionallySizedBox(
                widthFactor: .88,
                heightFactor: .17,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    // Le bord du mot, pour un sticker, vient de ses ombres.
                    widget.gif.label,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: 34,
                      height: 1.1,
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      shadows: [
                        if (widget.gif.sticker)
                          for (final (x, y) in const [
                            (2.0, 0.0),
                            (-2.0, 0.0),
                            (0.0, 2.0),
                            (0.0, -2.0),
                            (1.5, 1.5),
                            (-1.5, -1.5),
                            (1.5, -1.5),
                            (-1.5, 1.5),
                          ])
                            Shadow(
                              color: Color(widget.gif._top),
                              offset: Offset(x, y),
                            )
                        else
                          const Shadow(
                            color: Color(0x80000022),
                            blurRadius: 9,
                            offset: Offset(0, 2),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Les emojis animés du monde entier : Noto Emoji Animation (Google, CC BY 4.0),
/// allégés et servis par le site de COLOMBE.
class WorldGif {
  static List<String>? ready;

  static Future<List<String>> load() async => ready ??= List<String>.from(
    jsonDecode(await rootBundle.loadString('assets/emojis/animes.json'))
        as List,
  );

  static String codeOf(String emoji) =>
      'monde:${emoji.runes.map((r) => r.toRadixString(16)).join('_')}';

  static String emojiOf(String code) => String.fromCharCodes([
    for (final part in code.replaceFirst('monde:', '').split('_'))
      int.tryParse(part, radix: 16) ?? 0x2753,
  ]);

  static bool valid(String code) =>
      RegExp(r'^monde:[0-9a-f]{2,6}(_[0-9a-f]{2,6}){0,7}$').hasMatch(code);

  static final _loading = <String, Future<Uint8List>>{};

  /// Une seule fois par appareil : ensuite, le GIF est gardé.
  static Future<Uint8List> bytes(String code) {
    final name = code.replaceFirst('monde:', '');
    return _loading[name] ??= () async {
      final kept = await MediaStore.read('gif_$name', 'webp');
      if (kept != null) return kept;
      final reply = await http
          .get(Uri.parse('https://colombeapp.com/gif/$name.webp'))
          .timeout(const Duration(seconds: 25));
      if (reply.statusCode != 200) throw StateError('gif');
      await MediaStore.write('gif_$name', 'webp', reply.bodyBytes);
      return reply.bodyBytes;
    }()..ignore();
  }

  static void forget(String code) =>
      _loading.remove(code.replaceFirst('monde:', ''));
}

/// Le GIF d'un message.
class GifContent extends StatelessWidget {
  const GifContent(this.code, {super.key});
  final String code;

  @override
  Widget build(BuildContext context) {
    if (ColombeGif.find(code) case final gif?) return ColombeGifView(gif);
    if (!WorldGif.valid(code)) return const Text('GIF');
    final emoji = WorldGif.emojiOf(code);
    final still = Center(
      child: Text.user(
        emoji,
        textScaler: TextScaler.noScaling,
        style: const TextStyle(fontSize: 92, height: 1.15),
      ),
    );
    return SizedBox.square(
      dimension: 144,
      child: MediaQuery.disableAnimationsOf(context)
          ? still
          : FutureBuilder(
              future: WorldGif.bytes(code),
              builder: (_, found) {
                if (found.hasError) WorldGif.forget(code);
                return found.data == null
                    ? still
                    : Image.memory(
                        found.data!,
                        gaplessPlayback: true,
                        semanticLabel: 'GIF $emoji',
                        errorBuilder: (_, _, _) => still,
                      );
              },
            ),
    );
  }
}

/// Les deux familles de GIF, dans le panneau des emojis.
class GifGrid extends StatefulWidget {
  const GifGrid({
    super.key,
    required this.world,
    required this.onPick,
    this.stickers = false,
  });
  final bool world, stickers;
  final void Function(String code, String label) onPick;

  @override
  State<GifGrid> createState() => _GifGridState();
}

class _GifGridState extends State<GifGrid> {
  List<String> _world = WorldGif.ready ?? const [];
  List<ColombeGif> get _drawn =>
      widget.stickers ? ColombeGif.stickers : ColombeGif.all;

  @override
  void initState() {
    super.initState();
    if (widget.world && _world.isEmpty) {
      WorldGif.load().then((all) {
        if (mounted) setState(() => _world = all);
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.world
      ? GridView.builder(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 74,
            mainAxisExtent: 68,
          ),
          itemCount: _world.length,
          itemBuilder: (_, i) => Semantics(
            button: true,
            label: 'GIF ${_world[i]}',
            excludeSemantics: true,
            child: InkResponse(
              radius: 34,
              onTap: () => widget.onPick(WorldGif.codeOf(_world[i]), _world[i]),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text.user(
                    _world[i],
                    style: const TextStyle(fontSize: 38, height: 1.15),
                  ),
                  const Align(
                    alignment: Alignment(.75, .85),
                    child: Icon(
                      Icons.play_circle_fill_rounded,
                      size: 17,
                      color: Nuit.aqua,
                    ),
                  ),
                ],
              ),
            ),
          ),
        )
      : LayoutBuilder(
          builder: (_, box) {
            final columns = math.max(3, box.maxWidth ~/ 132);
            final side = (box.maxWidth - 20 - (columns - 1) * 8) / columns;
            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: _drawn.length,
              itemBuilder: (_, i) => GestureDetector(
                onTap: () => widget.onPick(_drawn[i].code, _drawn[i].label),
                child: ColombeGifView(_drawn[i], size: side),
              ),
            );
          },
        );
}
