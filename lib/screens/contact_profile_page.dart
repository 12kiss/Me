import '../ui.dart';

import '../services/status_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart';
import 'status_page.dart';

/// Le profil d'une personne, ouvert depuis sa conversation.
class ContactProfilePage extends StatelessWidget {
  const ContactProfilePage({
    super.key,
    required this.userId,
    required this.name,
    required this.status,
    required this.onAudio,
    required this.onVideo,
    required this.onFiles,
    required this.onBlock,
    required this.onReport,
    this.photoUrl,
    this.design,
  });
  final String userId, name, status;
  final String? photoUrl;
  final int? design;
  final VoidCallback onAudio, onVideo, onFiles, onBlock, onReport;

  Future<void> _statuses(BuildContext context) async {
    try {
      final threads = await StatusService.load();
      if (!context.mounted) return;
      final thread = threads.where((t) => t.last.userId == userId).firstOrNull;
      if (thread == null) {
        showMsg(context, '$name n’a pas de statut en ce moment.');
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => StatusViewerPage(thread: thread)),
      );
    } catch (error) {
      if (context.mounted) {
        showMsg(context, StatusService.friendlyError(error), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    void back(VoidCallback action) {
      Navigator.pop(context);
      action();
    }

    return SpacePage(
      title: 'Profil',
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: const Color(0x4D6D28D9),
              borderRadius: BorderRadius.circular(44),
              border: Border.all(color: const Color(0x33FFFFFF)),
            ),
            child: Column(
              children: [
                ColombeAvatar(
                  name: name,
                  photoUrl: photoUrl,
                  design: design,
                  radius: 56,
                  opens: true,
                ),
                const SizedBox(height: 12),
                Text.user(
                  name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(status, textAlign: TextAlign.center),
              ],
            ),
          ),
          const SizedBox(height: 12),
          GlowGrid(
            height: 104,
            children: [
              GlowTile(
                icon: Icons.chat_bubble_rounded,
                color: Nuit.cyan,
                title: 'Message',
                onTap: () => Navigator.pop(context),
              ),
              GlowTile(
                icon: Icons.call_rounded,
                color: Nuit.rose,
                title: 'Appel audio',
                onTap: () => back(onAudio),
              ),
              GlowTile(
                icon: Icons.videocam_rounded,
                color: Nuit.vert,
                title: 'Appel vidéo',
                onTap: () => back(onVideo),
              ),
              GlowTile(
                icon: Icons.track_changes_rounded,
                color: Nuit.orange,
                title: 'Statuts',
                onTap: () => _statuses(context),
              ),
            ],
          ),
          const SizedBox(height: 6),
          GlowRow(
            icon: Icons.photo_library_rounded,
            color: Nuit.violet,
            title: 'Photos et fichiers partagés',
            onTap: () => back(onFiles),
          ),
          GlowRow(
            icon: Icons.block_rounded,
            color: Nuit.rouge,
            title: 'Bloquer ou débloquer',
            onTap: () => back(onBlock),
          ),
          GlowRow(
            icon: Icons.flag_rounded,
            color: Nuit.orange,
            title: 'Signaler',
            subtitle: 'La direction de COLOMBE est prévenue',
            onTap: () => back(onReport),
          ),
        ],
      ),
    );
  }
}
