import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../ui.dart';

import '../utils/ui_helpers.dart';
import 'nuit.dart';
import 'profile_photo.dart';

/// Les visages dessinés de la simulation.
class AvatarDesign {
  final String label;
  final Color background, skin, clothes;

  /// 0 : court, 1 : longs, 2 : chignon.
  final int hair;
  const AvatarDesign(
    this.label,
    this.background,
    this.skin,
    this.hair,
    this.clothes,
  );
}

const avatarDesigns = <AvatarDesign>[
  AvatarDesign('Rose', Color(0xFFF7A8C4), Color(0xFF8D5A3B), 2, Nuit.violet),
  AvatarDesign(
    'Ciel',
    Color(0xFF9ECBFF),
    Color(0xFF6F4429),
    0,
    Color(0xFF0F766E),
  ),
  AvatarDesign(
    'Menthe',
    Color(0xFF9FE3C0),
    Color(0xFFA86F4A),
    1,
    Color(0xFFE11D48),
  ),
  AvatarDesign(
    'Lavande',
    Color(0xFFC4B5FD),
    Color(0xFF7A4A2E),
    0,
    Color(0xFF1D4ED8),
  ),
  AvatarDesign(
    'Soleil',
    Color(0xFFFDE68A),
    Color(0xFF8D5A3B),
    1,
    Color(0xFFBE185D),
  ),
  AvatarDesign(
    'Mangue',
    Color(0xFFFDBA74),
    Color(0xFF5F3A22),
    0,
    Color(0xFF334155),
  ),
  AvatarDesign(
    'Lagon',
    Color(0xFF7DE3EE),
    Color(0xFF5F3A22),
    2,
    Color(0xFFEA580C),
  ),
  AvatarDesign(
    'Corail',
    Color(0xFFFCA5A5),
    Color(0xFFA86F4A),
    0,
    Color(0xFF0369A1),
  ),
  AvatarDesign(
    'Forêt',
    Color(0xFF86D9A0),
    Color(0xFF6F4429),
    2,
    Color(0xFF7E22CE),
  ),
  AvatarDesign(
    'Nuit',
    Color(0xFF8FA0F8),
    Color(0xFFC68B63),
    1,
    Color(0xFF0F766E),
  ),
  AvatarDesign(
    'Sable',
    Color(0xFFE9D5B5),
    Color(0xFFC68B63),
    0,
    Color(0xFF9F1239),
  ),
  AvatarDesign(
    'Prune',
    Color(0xFFE0A3F5),
    Color(0xFF7A4A2E),
    1,
    Color(0xFF166534),
  ),
];

class PortraitPainter extends CustomPainter {
  const PortraitPainter(this.design);
  final AvatarDesign design;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    Paint fill(Color color) => Paint()..color = color;
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 100, 100),
      fill(design.background),
    );
    canvas.drawPath(
      Path()
        ..moveTo(16, 100)
        ..quadraticBezierTo(20, 72, 50, 72)
        ..quadraticBezierTo(80, 72, 84, 100)
        ..close(),
      fill(design.clothes),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(42, 62, 16, 16),
        const Radius.circular(7),
      ),
      fill(design.skin),
    );
    canvas.drawOval(const Rect.fromLTRB(26, 19, 74, 71), fill(design.skin));
    final dark = fill(const Color(0xFF1B1210));
    final hair = Path();
    switch (design.hair) {
      case 0:
        hair
          ..moveTo(22, 46)
          ..quadraticBezierTo(20, 14, 50, 15)
          ..quadraticBezierTo(80, 14, 78, 46)
          ..lineTo(72, 34)
          ..quadraticBezierTo(50, 22, 28, 34)
          ..close();
      case 1:
        hair
          ..moveTo(19, 74)
          ..quadraticBezierTo(12, 14, 50, 14)
          ..quadraticBezierTo(88, 14, 81, 74)
          ..lineTo(70, 74)
          ..lineTo(70, 36)
          ..quadraticBezierTo(50, 24, 30, 36)
          ..lineTo(30, 74)
          ..close();
      default:
        canvas.drawCircle(const Offset(50, 15), 11, dark);
        hair
          ..moveTo(23, 48)
          ..quadraticBezierTo(22, 19, 50, 20)
          ..quadraticBezierTo(78, 19, 77, 48)
          ..quadraticBezierTo(66, 30, 50, 30)
          ..quadraticBezierTo(34, 30, 23, 48)
          ..close();
    }
    canvas.drawPath(hair, dark);
    canvas.drawCircle(const Offset(41, 47), 2.8, dark);
    canvas.drawCircle(const Offset(59, 47), 2.8, dark);
    canvas.drawPath(
      Path()
        ..moveTo(41, 58)
        ..quadraticBezierTo(50, 66, 59, 58),
      Paint()
        ..color = const Color(0xFF3A1A14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(PortraitPainter oldDelegate) =>
      oldDelegate.design != design;
}

class ColombeAvatar extends StatelessWidget {
  final String name;
  final String? photoUrl;
  final int? design;
  final double radius;
  final bool group;

  /// Un trait par statut autour de la photo : vrai s'il n'est pas encore vu.
  final List<bool> story;
  const ColombeAvatar({
    super.key,
    required this.name,
    this.photoUrl,
    this.design,
    this.radius = 24,
    this.group = false,
    this.story = const [],
    this.opens = false,
    this.actions = const [],
  });

  /// Toucher la photo l'ouvre en grand.
  final bool opens;
  final List<PhotoAction> actions;

  @override
  Widget build(BuildContext context) {
    final style =
        design != null && design! >= 0 && design! < avatarDesigns.length
        ? avatarDesigns[design!]
        : null;
    final photo =
        !group && style == null && (photoUrl?.startsWith('https://') ?? false);
    final tint = Nuit.of(name);
    final face = CustomPaint(
      painter: story.isEmpty ? null : StoryRingPainter(story),
      child: Container(
        width: radius * 2,
        height: radius * 2,
        padding: EdgeInsets.all(story.isEmpty ? 0 : radius * .14),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: photo ? null : Nuit.plein(tint),
            color: photo ? Nuit.raised : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: photo
              ? Image.network(
                  photoUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => DecoratedBox(
                    decoration: BoxDecoration(gradient: Nuit.plein(tint)),
                    child: _initials(),
                  ),
                )
              : group
              ? Icon(Icons.groups_rounded, color: Colors.white, size: radius)
              : style != null
              ? CustomPaint(
                  painter: PortraitPainter(style),
                  size: Size.infinite,
                )
              : _initials(),
        ),
      ),
    );
    if (!opens || group) return face;
    return Semantics(
      button: true,
      label: tr('Voir la photo de $name'),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showProfilePhoto(
          context,
          name: name,
          photoUrl: photoUrl,
          design: design,
          actions: actions,
        ),
        child: face,
      ),
    );
  }

  Widget _initials() => Center(
    child: Text.user(
      initialsFor(name),
      style: TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: radius * .7,
      ),
    ),
  );
}

/// L'anneau des statuts, avec un trait pour chacun.
class StoryRingPainter extends CustomPainter {
  const StoryRingPainter(this.parts);
  final List<bool> parts;

  @override
  void paint(Canvas canvas, Size size) {
    final area = (Offset.zero & size).deflate(1.2);
    final fresh = Nuit.anneau.createShader(area);
    const turn = 2 * math.pi;
    final gap = parts.length == 1 ? 0.0 : math.min(.2, turn / parts.length / 3);
    for (var i = 0; i < parts.length; i++) {
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.4;
      parts[i] ? line.shader = fresh : line.color = Nuit.trait;
      canvas.drawArc(
        area,
        -math.pi / 2 + turn * i / parts.length + gap / 2,
        turn / parts.length - gap,
        false,
        line,
      );
    }
  }

  @override
  bool shouldRepaint(StoryRingPainter oldDelegate) =>
      !listEquals(oldDelegate.parts, parts);
}
