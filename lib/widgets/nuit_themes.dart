import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Le dessin du fond.
enum SkyStyle { calme, etoiles, aurore, grille, vagues, cristal, futur }

/// Un thème : les couleurs et le fond de toute l'application.
@immutable
class NuitPalette {
  const NuitPalette({
    required this.id,
    required this.name,
    required this.about,
    required this.sky,
    required this.ink,
    required this.panel,
    required this.card,
    required this.raised,
    required this.soft,
    required this.accent,
    required this.main,
    required this.main2,
    required this.ring,
    required this.ring2,
    required this.glow,
    required this.glow2,
    this.light = false,
  });

  /// Un thème de jour : fond clair, texte sombre.
  final bool light;
  final String id, name, about;
  final SkyStyle sky;

  /// Du plus sombre au plus clair, puis le texte discret.
  final Color ink, panel, card, raised, soft;

  /// [accent] : icônes et liens. [main], [main2] : mes messages et les boutons.
  final Color accent, main, main2, ring, ring2, glow, glow2;
}

/// Le thème choisi sur cet appareil.
abstract final class NuitTheme {
  static const _key = 'colombe_theme';
  static const all = <NuitPalette>[
    NuitPalette(
      id: 'nuit',
      name: 'Nuit COLOMBE',
      about: 'Le bleu nuit d’origine',
      sky: SkyStyle.calme,
      ink: Color(0xFF090D18),
      panel: Color(0xFF121827),
      card: Color(0xFF141B2B),
      raised: Color(0xFF1B2336),
      soft: Color(0xFF9AA6C0),
      accent: Color(0xFF5CE1F2),
      main: Color(0xFF2B6BE6),
      main2: Color(0xFF6C4DE6),
      ring: Color(0xFF5B8CFF),
      ring2: Color(0xFFA06BFF),
      glow: Color(0xFF5B4BE0),
      glow2: Color(0xFF0E8FB0),
    ),
    NuitPalette(
      id: 'blanc',
      name: 'Blanc',
      about: 'Clair et net, comme le jour',
      sky: SkyStyle.calme,
      light: true,
      ink: Color(0xFFF7F9FF),
      panel: Color(0xFFFFFFFF),
      card: Color(0xFFFFFFFF),
      raised: Color(0xFFE9EEFB),
      soft: Color(0xFF525B80),
      accent: Color(0xFF1B47D4),
      main: Color(0xFF2457EA),
      main2: Color(0xFF6A45F0),
      ring: Color(0xFF29A6F6),
      ring2: Color(0xFF8A3FF0),
      glow: Color(0xFF8A9BFF),
      glow2: Color(0xFF6FD3FF),
    ),
    NuitPalette(
      id: 'futur',
      name: 'Bleu futuriste',
      about: 'Bleu profond et lumière cyan',
      sky: SkyStyle.futur,
      ink: Color(0xFF050F33),
      panel: Color(0xFF0A1A4A),
      card: Color(0xFF0C1F56),
      raised: Color(0xFF132B70),
      soft: Color(0xFFA9BCEB),
      accent: Color(0xFF5CE1F2),
      main: Color(0xFF1D5BF2),
      main2: Color(0xFF0A74B8),
      ring: Color(0xFF29B6F6),
      ring2: Color(0xFF7D8BFF),
      glow: Color(0xFF2F6BFF),
      glow2: Color(0xFF19C6F0),
    ),
    NuitPalette(
      id: 'encre',
      name: 'Noir et blanc',
      about: 'Sans couleur, très élégant',
      sky: SkyStyle.calme,
      ink: Color(0xFF000000),
      panel: Color(0xFF0E0E10),
      card: Color(0xFF131316),
      raised: Color(0xFF212125),
      soft: Color(0xFFA9A9B2),
      accent: Color(0xFFFFFFFF),
      main: Color(0xFF3C3C44),
      main2: Color(0xFF5C5C68),
      ring: Color(0xFFFFFFFF),
      ring2: Color(0xFF8A8A96),
      glow: Color(0xFF3A3A42),
      glow2: Color(0xFF26262C),
    ),
    NuitPalette(
      id: 'galaxie',
      name: 'Galaxie',
      about: 'La colombe parmi les étoiles',
      sky: SkyStyle.etoiles,
      ink: Color(0xFF090719),
      panel: Color(0xFF13102B),
      card: Color(0xFF171334),
      raised: Color(0xFF221C49),
      soft: Color(0xFFABA5D2),
      accent: Color(0xFFC0A8FF),
      main: Color(0xFF6D3FE0),
      main2: Color(0xFF2F62DB),
      ring: Color(0xFF8E6BFF),
      ring2: Color(0xFFFF8AD8),
      glow: Color(0xFF7A3FF0),
      glow2: Color(0xFFB0308F),
    ),
    NuitPalette(
      id: 'aurore',
      name: 'Aurore',
      about: 'Des voiles de lumière verte',
      sky: SkyStyle.aurore,
      ink: Color(0xFF061217),
      panel: Color(0xFF0D1D24),
      card: Color(0xFF0F222A),
      raised: Color(0xFF17303A),
      soft: Color(0xFF9BB7BE),
      accent: Color(0xFF63F5C6),
      main: Color(0xFF0B8276),
      main2: Color(0xFF2C5FD0),
      ring: Color(0xFF35C6D8),
      ring2: Color(0xFF7C83FF),
      glow: Color(0xFF16C79A),
      glow2: Color(0xFF4B63F0),
    ),
    NuitPalette(
      id: 'neon',
      name: 'Néon',
      about: 'Une ville du futur, la nuit',
      sky: SkyStyle.grille,
      ink: Color(0xFF0A0613),
      panel: Color(0xFF150D22),
      card: Color(0xFF191028),
      raised: Color(0xFF261A3A),
      soft: Color(0xFFB3A4CC),
      accent: Color(0xFFFF7BDB),
      main: Color(0xFFC02489),
      main2: Color(0xFF5A3BEA),
      ring: Color(0xFF9A5BFF),
      ring2: Color(0xFF3FE0F5),
      glow: Color(0xFFE0309F),
      glow2: Color(0xFF2B5BF0),
    ),
    NuitPalette(
      id: 'ocean',
      name: 'Océan',
      about: 'Les profondeurs, calmes et bleues',
      sky: SkyStyle.vagues,
      ink: Color(0xFF04111D),
      panel: Color(0xFF0A1C2E),
      card: Color(0xFF0C2136),
      raised: Color(0xFF132F49),
      soft: Color(0xFF95B0C8),
      accent: Color(0xFF5BCBFF),
      main: Color(0xFF0B6DC4),
      main2: Color(0xFF0A7E96),
      ring: Color(0xFF2E9BFF),
      ring2: Color(0xFF3FE0C8),
      glow: Color(0xFF0E7FD6),
      glow2: Color(0xFF0FA7A0),
    ),
    NuitPalette(
      id: 'braise',
      name: 'Coucher de soleil',
      about: 'Orange et rose sur la ville',
      sky: SkyStyle.aurore,
      ink: Color(0xFF14090D),
      panel: Color(0xFF221217),
      card: Color(0xFF27151B),
      raised: Color(0xFF372028),
      soft: Color(0xFFCBA9AC),
      accent: Color(0xFFFFB572),
      main: Color(0xFFC4402A),
      main2: Color(0xFFA0267C),
      ring: Color(0xFFFF7A59),
      ring2: Color(0xFFFF6BB0),
      glow: Color(0xFFE8562F),
      glow2: Color(0xFFB02A86),
    ),
    NuitPalette(
      id: 'or',
      name: 'Or royal',
      about: 'Noir profond et éclats dorés',
      sky: SkyStyle.cristal,
      ink: Color(0xFF0D0B07),
      panel: Color(0xFF1A160E),
      card: Color(0xFF1F1A11),
      raised: Color(0xFF2D2619),
      soft: Color(0xFFBDB196),
      accent: Color(0xFFF6D27A),
      main: Color(0xFF946512),
      main2: Color(0xFFAD4527),
      ring: Color(0xFFE0A93B),
      ring2: Color(0xFFFF9B6B),
      glow: Color(0xFFC08A1E),
      glow2: Color(0xFF8A3D1E),
    ),
    NuitPalette(
      id: 'emeraude',
      name: 'Émeraude',
      about: 'Le rameau de la colombe',
      sky: SkyStyle.cristal,
      ink: Color(0xFF05110B),
      panel: Color(0xFF0C1E15),
      card: Color(0xFF0F241A),
      raised: Color(0xFF173326),
      soft: Color(0xFF99B9A8),
      accent: Color(0xFF7BEBA6),
      main: Color(0xFF0B7A4C),
      main2: Color(0xFF0C6F80),
      ring: Color(0xFF35C98A),
      ring2: Color(0xFFC6E86B),
      glow: Color(0xFF12A566),
      glow2: Color(0xFF0E7F92),
    ),
    NuitPalette(
      id: 'noir',
      name: 'Noir absolu',
      about: 'Très sobre, repose les yeux',
      sky: SkyStyle.calme,
      ink: Color(0xFF000000),
      panel: Color(0xFF0C0E13),
      card: Color(0xFF0F1218),
      raised: Color(0xFF1A1E27),
      soft: Color(0xFF9BA3B1),
      accent: Color(0xFFA6E6FF),
      main: Color(0xFF2B6BE6),
      main2: Color(0xFF6C4DE6),
      ring: Color(0xFF5B8CFF),
      ring2: Color(0xFFA06BFF),
      glow: Color(0xFF1B2030),
      glow2: Color(0xFF10151F),
    ),
  ];

  static final choice = ValueNotifier<NuitPalette>(all.first);
  static NuitPalette get now => choice.value;

  static NuitPalette find(String? id) =>
      all.firstWhere((p) => p.id == id, orElse: () => all.first);

  static Future<void> load() async {
    try {
      choice.value = find(
        (await SharedPreferences.getInstance()).getString(_key),
      );
    } catch (_) {
      // Le thème d'origine convient toujours.
    }
  }

  static Future<void> choose(NuitPalette palette) async {
    choice.value = palette;
    await (await SharedPreferences.getInstance()).setString(_key, palette.id);
  }
}

/// Une couleur constante dans le code, mais qui suit le thème choisi.
class NuitTone extends Color {
  const NuitTone(this._pick, super.value);
  final Color Function(NuitPalette) _pick;
  Color get _now => _pick(NuitTheme.now);

  @override
  double get a => _now.a;
  @override
  double get r => _now.r;
  @override
  double get g => _now.g;
  @override
  double get b => _now.b;
}

/// Le ciel d'un thème, très léger pour que le texte reste facile à lire.
class NuitSky extends CustomPainter {
  const NuitSky({this.palette, this.strength = 1});

  /// Pour montrer un autre thème que celui choisi.
  final NuitPalette? palette;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette ?? NuitTheme.now;
    final area = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(area)
      ..drawRect(area, Paint()..color = p.ink);
    void glow(double x, double y, double radius, Color color, double alpha) =>
        canvas.drawRect(
          area,
          Paint()
            ..shader = RadialGradient(
              center: Alignment(x * 2 - 1, y * 2 - 1),
              radius: radius,
              colors: [
                color.withValues(alpha: alpha * strength),
                color.withValues(alpha: 0),
              ],
            ).createShader(area),
        );
    glow(.9, -.05, .8, p.glow, .13);
    glow(.05, -.05, .7, p.glow2, .09);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    switch (p.sky) {
      case SkyStyle.calme:
        break;
      case SkyStyle.etoiles:
        glow(.75, .7, .75, p.glow, .12);
        final random = Random(7);
        final count = (size.width * size.height / 5200).clamp(24, 240).toInt();
        for (var i = 0; i < count; i++) {
          final at = Offset(
            random.nextDouble() * size.width,
            random.nextDouble() * size.height,
          );
          final big = i % 9 == 0;
          canvas.drawCircle(
            at,
            big ? 1.5 : .8,
            Paint()
              ..color = (i.isEven ? Colors.white : p.accent).withValues(
                alpha: (big ? .5 : .28) * strength.clamp(0, 1.6),
              ),
          );
        }
      case SkyStyle.aurore:
        for (final (i, color) in [p.glow, p.glow2, p.glow].indexed) {
          final top = size.height * (.02 + i * .1);
          final veil = Path()..moveTo(0, top + size.height * .1);
          for (var k = 0; k <= 24; k++) {
            final x = size.width * k / 24;
            veil.lineTo(
              x,
              top +
                  sin(x / size.width * pi * 2 + i * 1.7) * size.height * .05 +
                  size.height * .07,
            );
          }
          veil
            ..lineTo(size.width, top + size.height * .42)
            ..lineTo(0, top + size.height * .42)
            ..close();
          canvas.drawPath(
            veil,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: .1 * strength),
                  color.withValues(alpha: 0),
                ],
              ).createShader(veil.getBounds()),
          );
        }
      case SkyStyle.grille:
        // Un sol en perspective, comme une route de lumière.
        final horizon = size.height * .62;
        final middle = size.width / 2;
        for (var i = 0; i < 9; i++) {
          final t = i / 8;
          stroke.color = p.accent.withValues(alpha: .1 * t * strength);
          final y = horizon + (size.height - horizon) * t * t;
          canvas.drawLine(Offset(0, y), Offset(size.width, y), stroke);
        }
        for (var i = -8; i <= 8; i++) {
          final low = Offset(middle + i * size.width * .28, size.height);
          final high = Offset(middle + i * size.width * .05, horizon);
          canvas.drawLine(
            high,
            low,
            Paint()
              ..strokeWidth = 1
              ..shader =
                  LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      p.ring2.withValues(alpha: 0),
                      p.ring2.withValues(alpha: .11 * strength),
                    ],
                  ).createShader(
                    Rect.fromLTRB(0, horizon, size.width, size.height),
                  ),
          );
        }
        glow(.5, .62, .5, p.glow, .12);
      case SkyStyle.futur:
        // De grands cercles de lumière, comme un écran de vaisseau.
        glow(.85, .12, .9, p.glow, .3);
        glow(.05, .95, .8, p.glow2, .16);
        final heart = Offset(size.width * .92, size.height * .08);
        for (var i = 1; i <= 7; i++) {
          stroke.color = p.accent.withValues(
            alpha: (.13 - i * .014) * strength,
          );
          canvas.drawArc(
            Rect.fromCircle(center: heart, radius: i * 74.0),
            pi * (.45 + i * .07),
            pi * (.55 + (i % 3) * .16),
            false,
            stroke,
          );
          final angle = pi * (.45 + i * .07);
          canvas.drawCircle(
            heart + Offset(cos(angle), sin(angle)) * (i * 74.0),
            1.8,
            Paint()..color = p.accent.withValues(alpha: .4 * strength),
          );
        }
      case SkyStyle.vagues:
        for (var i = 0; i < 5; i++) {
          final base = size.height * (.66 + i * .075);
          final wave = Path()..moveTo(0, size.height);
          for (var k = 0; k <= 30; k++) {
            final x = size.width * k / 30;
            wave.lineTo(
              x,
              base +
                  sin(x / size.width * pi * (2 + i * .35) + i * 1.3) *
                      size.height *
                      .018,
            );
          }
          wave
            ..lineTo(size.width, size.height)
            ..close();
          canvas.drawPath(
            wave,
            Paint()
              ..color = (i.isEven ? p.glow : p.glow2).withValues(
                alpha: .055 * strength,
              ),
          );
        }
      case SkyStyle.cristal:
        const step = 64.0;
        final side = step / sqrt(3);
        for (var row = -1; row * side * 1.5 < size.height + step; row++) {
          for (var column = -1; column * step < size.width + step; column++) {
            final center = Offset(
              column * step + (row.isOdd ? step / 2 : 0),
              row * side * 1.5,
            );
            final far = (center - Offset(size.width, 0)).distance;
            final light = (1 - far / (size.longestSide * .85)).clamp(0.0, 1.0);
            if (light == 0) continue;
            final cell = Path();
            for (var k = 0; k < 6; k++) {
              final angle = pi / 6 + k * pi / 3;
              final at = center + Offset(cos(angle), sin(angle)) * (side - 2);
              k == 0 ? cell.moveTo(at.dx, at.dy) : cell.lineTo(at.dx, at.dy);
            }
            cell.close();
            stroke.color = p.accent.withValues(alpha: .075 * light * strength);
            canvas.drawPath(cell, stroke);
            if ((row * 7 + column * 3) % 11 == 0) {
              canvas.drawPath(
                cell,
                Paint()
                  ..color = p.accent.withValues(alpha: .035 * light * strength),
              );
            }
          }
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(NuitSky old) =>
      old.palette != palette || old.strength != strength;
}
