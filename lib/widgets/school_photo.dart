import 'dart:async';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../config/supabase_config.dart';
import '../screens/photo_studio.dart';
import '../services/media_service.dart';
import '../services/school_photos.dart';
import '../ui.dart';
import '../utils/ui_helpers.dart';
import 'nuit.dart';

/// Un portrait au format d'identité, avec un cadre vide s'il manque.
class IdPhoto extends StatelessWidget {
  const IdPhoto(this.path, {super.key, this.width = 84, this.bytes});
  final String? path;
  final double width;
  final Uint8List? bytes;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: width * 4 / 3,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: const Color(0xFFE6EAF5),
      borderRadius: BorderRadius.circular(width * .1),
      border: Border.all(color: const Color(0x55313B5C)),
    ),
    child: bytes != null
        ? Image.memory(bytes!, fit: BoxFit.cover)
        : path == null
        ? const _NoFace()
        : FutureBuilder(
            future: SchoolPhotos.load(path!),
            builder: (_, found) => found.data == null
                ? const _NoFace()
                : Image.memory(
                    found.data!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    semanticLabel: tr('Photo de l’élève'),
                    errorBuilder: (_, _, _) => const _NoFace(),
                  ),
          ),
  );
}

class _NoFace extends StatelessWidget {
  const _NoFace();
  @override
  Widget build(BuildContext context) => const FractionallySizedBox(
    widthFactor: .6,
    child: FittedBox(
      child: Icon(Icons.person_rounded, color: Color(0xFF7C88A8)),
    ),
  );
}

/// Choisir ou prendre la photo, la cadrer en 3 sur 4, puis l'envoyer.
/// Rend vrai quand elle est enregistrée.
Future<bool> askSchoolPhoto(
  BuildContext context,
  String school,
  String student,
) async {
  final picker = ImagePicker();
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (picker.supportsImageSource(ImageSource.camera))
            ListTile(
              leading: const GlowIcon(
                Icons.photo_camera_rounded,
                color: Nuit.rose,
              ),
              title: const Text('Prendre une photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ListTile(
            leading: const GlowIcon(
              Icons.photo_library_rounded,
              color: Nuit.violet,
            ),
            title: const Text('Choisir dans la galerie'),
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
  if (source == null || !context.mounted) return false;
  try {
    final file = await picker.pickImage(
      source: source,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 2400,
      maxHeight: 2400,
    );
    if (file == null) return false;
    final bytes = await file.readAsBytes();
    if (!context.mounted) return false;
    final done = await PhotoStudio.open(
      context,
      bytes,
      title: 'Photo pour l’école',
      action: 'Utiliser cette photo',
      caption: false,
      ratio: 3 / 4,
      hint: 'Le visage au milieu, de face, bien éclairé.',
    );
    if (done == null) return false;
    final ready = await preparePhoto(done.bytes, maxSide: 900);
    await SchoolPhotos.save(school, student, ready.bytes);
    if (context.mounted) showMsg(context, 'Photo enregistrée pour l’école.');
    return true;
  } catch (_) {
    if (context.mounted) {
      showMsg(
        context,
        'Photo non enregistrée. Vérifie Internet, puis réessaie.',
        isError: true,
      );
    }
    return false;
  }
}

/// Avant l'espace d'école : un élève admis ajoute d'abord sa photo.
class SchoolPhotoGate extends StatelessWidget {
  const SchoolPhotoGate({
    super.key,
    required this.school,
    required this.onAdd,
    this.onLater,
  });
  final String school;
  final VoidCallback onAdd;

  /// Null après sept jours : la photo devient obligatoire.
  final VoidCallback? onLater;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(26),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          children: [
            const IdPhoto(null, width: 132),
            const SizedBox(height: 22),
            const GlowTitle('Ajoute ta photo', size: 26),
            const SizedBox(height: 8),
            Text.user(
              school,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            const Text(
              'Tu es admis. L’école a besoin de ta photo : elle s’imprime toute seule sur ton bulletin.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            const Text(
              'Elle reste privée : toi, tes parents reliés, tes enseignants et la direction.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Nuit.soft, fontSize: 13.5),
            ),
            const SizedBox(height: 22),
            EnvolButton(label: 'Ajouter ma photo', onPressed: onAdd),
            const SizedBox(height: 8),
            if (onLater != null)
              TextButton(onPressed: onLater, child: const Text('Plus tard'))
            else
              const Text(
                'Pas d’appareil photo ? Ton parent ou l’école peut l’ajouter pour toi.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Nuit.soft, fontSize: 13.5),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Dans le profil d'un élève : une ligne par école.
class SchoolPhotoRows extends StatefulWidget {
  const SchoolPhotoRows({super.key});

  @override
  State<SchoolPhotoRows> createState() => _SchoolPhotoRowsState();
}

class _SchoolPhotoRowsState extends State<SchoolPhotoRows> {
  List<({String school, String name, String? path})> _rows = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final me = supabase.auth.currentUser?.id;
      if (me == null) return;
      final mine = await supabase
          .from('school_memberships')
          .select('school_id, schools(name)')
          .eq('user_id', me)
          .eq('role', 'student');
      final rows = <({String school, String name, String? path})>[];
      for (final row in mine) {
        final school = row['school_id'].toString();
        rows.add((
          school: school,
          name: (row['schools'] as Map?)?['name']?.toString() ?? '',
          path: (await SchoolPhotos.of(school))[me],
        ));
      }
      if (mounted) setState(() => _rows = rows);
    } catch (_) {
      // Hors connexion : la ligne attendra.
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final row in _rows)
        GlowRow(
          icon: Icons.badge_rounded,
          color: row.path == null ? Nuit.orange : Nuit.vert,
          title: 'Photo pour l’école',
          subtitle: row.path == null
              ? 'À ajouter : elle va sur ton bulletin'
              : 'Elle s’imprime sur ton bulletin',
          onTap: () async {
            final me = supabase.auth.currentUser?.id;
            if (me != null && await askSchoolPhoto(context, row.school, me)) {
              await _load();
            }
          },
        ),
    ],
  );
}
