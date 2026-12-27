import 'dart:async';

import 'package:image_picker/image_picker.dart';

import '../services/media_service.dart';
import '../services/wallpaper.dart';
import '../ui.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';

/// Choisir le fond des discussions, avec un aperçu qui change tout de suite.
class WallpaperPage extends StatefulWidget {
  const WallpaperPage({super.key, this.chat, this.title});

  /// Null : toutes les discussions.
  final String? chat, title;

  @override
  State<WallpaperPage> createState() => _WallpaperPageState();
}

class _WallpaperPageState extends State<WallpaperPage> {
  bool _busy = false;

  Future<void> _photo() async {
    setState(() => _busy = true);
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final media = await preparePhoto(await file.readAsBytes(), maxSide: 1280);
      await WallpaperService.setPhoto(media.bytes);
      await _choose(ChatBackground.photo);
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Photo impossible à préparer. Essayez une autre photo.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose(ChatBackground look) => WallpaperService.choose(
    widget.chat,
    (look: look, drawings: WallpaperService.of(widget.chat).drawings),
  );

  Widget _bubble(String text, {required bool mine}) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: mine ? null : Nuit.raised,
        gradient: mine ? Nuit.bulle : null,
        borderRadius: BorderRadius.circular(17),
      ),
      child: Text(
        text,
        style: TextStyle(color: mine ? Colors.white : Nuit.fort),
      ),
    ),
  );

  Widget _tile(ChatBackground look, bool selected) => Semantics(
    button: true,
    selected: selected,
    label: tr(look.name),
    excludeSemantics: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: _busy
          ? null
          : look == ChatBackground.photo &&
                (selected || WallpaperService.photo.value == null)
          ? _photo
          : () => unawaited(_choose(look)),
      child: Column(
        children: [
          Expanded(
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected ? Nuit.aqua : Nuit.trait,
                  width: selected ? 3 : 1,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (look == ChatBackground.photo &&
                      WallpaperService.photo.value == null)
                    const Icon(Icons.add_photo_alternate_outlined, size: 30)
                  else
                    WallpaperView((look: look, drawings: false)),
                  if (selected)
                    const Align(
                      alignment: Alignment.bottomRight,
                      child: Padding(
                        padding: EdgeInsets.all(7),
                        child: Icon(
                          Icons.check_circle_rounded,
                          color: Nuit.aqua,
                          size: 22,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            look.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Fond des discussions', size: 22)),
    body: ListenableBuilder(
      listenable: Listenable.merge([
        WallpaperService.choices,
        WallpaperService.photo,
      ]),
      builder: (context, _) {
        final now = WallpaperService.of(widget.chat);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
              children: [
                if (widget.title != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'Seulement pour cette discussion',
                      style: const TextStyle(color: Nuit.soft),
                    ),
                  ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: SizedBox(
                    height: 190,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        WallpaperView(now),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _bubble('Ton fond sera comme ça.', mine: false),
                              _bubble('Il est joli !', mine: true),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                GridView.extent(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  maxCrossAxisExtent: 116,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: .72,
                  children: [
                    for (final look in [
                      ChatBackground.photo,
                      ...ChatBackground.all,
                    ])
                      _tile(look, look == now.look),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: now.drawings,
                  onChanged: (on) => unawaited(
                    WallpaperService.choose(widget.chat, (
                      look: now.look,
                      drawings: on,
                    )),
                  ),
                  title: const Text('Petits dessins'),
                  subtitle: const Text(
                    'Livres, étoiles et crayons, très légers',
                  ),
                ),
                if (widget.chat != null &&
                    WallpaperService.choices.value.containsKey(widget.chat))
                  TextButton(
                    onPressed: () =>
                        unawaited(WallpaperService.reset(widget.chat!)),
                    child: const Text('Reprendre le fond habituel'),
                  ),
                const Text(
                  'Le fond reste sur ton appareil. L’autre personne ne le voit pas.',
                  style: TextStyle(color: Nuit.soft, fontSize: 13),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
