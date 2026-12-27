import '../ui.dart';
import 'colombe_avatar.dart';

/// Ce qu'on peut faire depuis la photo de quelqu'un.
typedef PhotoAction = ({IconData icon, String label, VoidCallback onTap});

/// Ouvre la photo de profil en grand. On peut zoomer avec deux doigts.
Future<void> showProfilePhoto(
  BuildContext context, {
  required String name,
  String? photoUrl,
  int? design,
  List<PhotoAction> actions = const [],
}) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    opaque: false,
    barrierColor: const Color(0xF2060A16),
    barrierDismissible: true,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (_, _, _) => ProfilePhotoPage(
      name: name,
      photoUrl: photoUrl,
      design: design,
      actions: actions,
    ),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: Tween(
          begin: .94,
          end: 1.0,
        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
        child: child,
      ),
    ),
  ),
);

class ProfilePhotoPage extends StatelessWidget {
  const ProfilePhotoPage({
    super.key,
    required this.name,
    this.photoUrl,
    this.design,
    this.actions = const [],
  });
  final String name;
  final String? photoUrl;
  final int? design;
  final List<PhotoAction> actions;

  @override
  Widget build(BuildContext context) {
    final photo = design == null && (photoUrl?.startsWith('https://') ?? false);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: SafeArea(
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: tr('Fermer'),
                    color: Colors.white,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text.user(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: photo
                        ? Image.network(
                            photoUrl!,
                            fit: BoxFit.contain,
                            width: double.infinity,
                            semanticLabel: name,
                            loadingBuilder: (_, child, wait) => wait == null
                                ? child
                                : const CircularProgressIndicator(),
                            errorBuilder: (_, _, _) => _face(context),
                          )
                        : _face(context),
                  ),
                ),
              ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final action in actions)
                        Flexible(
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () {
                              Navigator.pop(context);
                              action.onTap();
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(action.icon, size: 26),
                                const SizedBox(height: 5),
                                Text(
                                  action.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _face(BuildContext context) {
    final size = MediaQuery.sizeOf(context).shortestSide;
    return ColombeAvatar(
      name: name,
      design: design,
      radius: (size * .38).clamp(80, 260),
    );
  }
}
