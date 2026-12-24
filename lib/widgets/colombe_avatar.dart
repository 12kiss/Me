import 'package:material_ui/material_ui.dart';

import '../utils/ui_helpers.dart';
import 'nuit.dart';

class AvatarDesign {
  final String label;
  final Color start;
  final Color end;
  final IconData icon;
  const AvatarDesign(this.label, this.start, this.end, this.icon);
}

const avatarDesigns = <AvatarDesign>[
  AvatarDesign('Océan', Color(0xff087f8c), Color(0xff164e87), Icons.water),
  AvatarDesign(
    'Colombe',
    Color(0xff3167d5),
    Color(0xff5136a3),
    Icons.flutter_dash,
  ),
  AvatarDesign('Soleil', Color(0xffffb43b), Color(0xffd76820), Icons.wb_sunny),
  AvatarDesign('Forêt', Color(0xff15966c), Color(0xff205c44), Icons.park),
  AvatarDesign(
    'Violette',
    Color(0xff8f55d5),
    Color(0xff5035a1),
    Icons.local_florist,
  ),
  AvatarDesign('Rose', Color(0xffef6493), Color(0xffb43670), Icons.favorite),
  AvatarDesign('Étoile', Color(0xffdb9c22), Color(0xff865214), Icons.star),
  AvatarDesign('Livre', Color(0xff267fb8), Color(0xff17477c), Icons.menu_book),
  AvatarDesign(
    'Montagne',
    Color(0xff54728e),
    Color(0xff314559),
    Icons.landscape,
  ),
  AvatarDesign(
    'Musique',
    Color(0xffb04bb8),
    Color(0xff702c93),
    Icons.music_note,
  ),
  AvatarDesign('Éclair', Color(0xffef793d), Color(0xffb52c38), Icons.bolt),
  AvatarDesign('Globe', Color(0xff158f99), Color(0xff176078), Icons.public),
];

class ColombeAvatar extends StatelessWidget {
  final String name;
  final String? photoUrl;
  final int? design;
  final double radius;
  final bool group;
  const ColombeAvatar({
    super.key,
    required this.name,
    this.photoUrl,
    this.design,
    this.radius = 24,
    this.group = false,
  });

  @override
  Widget build(BuildContext context) {
    final style =
        design != null && design! >= 0 && design! < avatarDesigns.length
        ? avatarDesigns[design!]
        : null;
    final photo =
        !group && style == null && (photoUrl?.startsWith('https://') ?? false);
    final ring = radius >= 32 ? 3.0 : 2.0;
    final tint = Nuit.of(name);
    return Container(
      width: radius * 2,
      height: radius * 2,
      padding: EdgeInsets.all(ring),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(
          colors: [
            Nuit.aqua,
            Color(0xFFA78BFA),
            Color(0xFFF472B6),
            Color(0xFFFBBF24),
            Nuit.aqua,
          ],
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF0B0F2C), width: ring),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: style == null
                ? [Color.lerp(tint, Colors.white, .15)!, tint]
                : [style.start, style.end],
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: photo
            ? Image.network(
                photoUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _initials(),
              )
            : group
            ? Icon(Icons.groups_rounded, color: Colors.white, size: radius)
            : style != null
            ? Icon(style.icon, color: Colors.white, size: radius)
            : _initials(),
      ),
    );
  }

  Widget _initials() => Center(
    child: Text(
      initialsFor(name),
      style: TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: radius * .72,
      ),
    ),
  );
}
