import 'package:url_launcher/url_launcher.dart';

import '../services/campus.dart';
import '../services/live_captions.dart';
import '../ui.dart';
import '../widgets/lesson_audio.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_spaces.dart';
import 'live_room_page.dart' show LivePresencePage;

/// Après un direct : le revoir, relire ce qui a été dit, et la présence.
class ReplayPage extends StatefulWidget {
  const ReplayPage({
    super.key,
    required this.campus,
    required this.live,
    required this.staff,
  });
  final Campus campus;
  final Line live;
  final bool staff;

  @override
  State<ReplayPage> createState() => _ReplayPageState();
}

class _ReplayPageState extends State<ReplayPage> {
  late Line _live = widget.live;
  late final _captions = LiveCaptions(
    widget.campus,
    '${_live['id']}',
    live: false,
  );
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _captions.addListener(_changed);
    // Le cours est fini : une lecture suffit, puis les traductions suivent.
    _captions.choose('fr');
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _captions.removeListener(_changed);
    _captions.dispose();
    super.dispose();
  }

  Future<void> _do(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(campusError(error))));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<bool> _agreed() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Tout le monde est d’accord ?'),
          content: const Text(
            'On entend ou on voit peut-être des élèves. Il faut leur accord, et celui des parents pour un mineur.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Pas encore'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Oui, j’ai leur accord'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _link() async {
    final data = await schoolForm(context, 'Lien du replay', const [
      SchoolField('url', 'Lien YouTube ou autre (https://)'),
    ]);
    if (data == null || !mounted || !await _agreed()) return;
    await _do(() async {
      await widget.campus.replay('${_live['id']}', url: data['url']);
      _live = {..._live, 'replay_url': data['url'], 'replay_path': null};
    });
  }

  Future<void> _file() async {
    if (!await _agreed()) return;
    await _do(() async {
      final file = await Campus.pick(Campus.replayTypes);
      if (file == null) return;
      final path = await widget.campus.upload(
        '${_live['id']}',
        file.name,
        file.bytes,
        file.type,
      );
      try {
        await widget.campus.replay('${_live['id']}', path: path);
      } catch (_) {
        await widget.campus.discard(path);
        rethrow;
      }
      _live = {..._live, 'replay_url': null, 'replay_path': path};
    });
  }

  Future<void> _remove() => _do(() async {
    final path = _live['replay_path'];
    await widget.campus.replay('${_live['id']}');
    if (path != null) await widget.campus.discard('$path');
    _live = {..._live, 'replay_url': null, 'replay_path': null};
  });

  @override
  Widget build(BuildContext context) {
    final url = _live['replay_url'], path = _live['replay_path'];
    final video = '$path'.toLowerCase().endsWith('.mp4');
    final sound = path == null || video
        ? null
        : lessonSound(_live, 'replay_path');
    final lines = _captions.lines;
    return SpacePage(
      title: 'Replay',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.user(
            '${_live['title']}',
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          if (url != null)
            GlowRow(
              icon: Icons.play_circle_rounded,
              color: Nuit.rouge,
              title: 'Revoir le cours',
              onTap: () => _do(
                () => launchUrl(
                  Uri.parse('$url'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ),
          if (video)
            GlowRow(
              icon: Icons.play_circle_rounded,
              color: Nuit.rouge,
              title: 'Télécharger la vidéo du cours',
              onTap: () => _do(() => widget.campus.download('$path')),
            ),
          if (sound != null) LessonAudio(sound, title: 'Réécouter le cours'),
          if (url == null && path == null)
            Text(
              widget.staff
                  ? 'Aucun replay. Ajoutez le lien ou le fichier que vous avez enregistré : COLOMBE n’enregistre jamais un cours tout seul.'
                  : 'Le professeur n’a pas ajouté de replay.',
              style: const TextStyle(color: Nuit.soft),
            ),
          if (widget.staff) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : _link,
                  icon: const Icon(Icons.link_rounded),
                  label: const Text('Ajouter un lien'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _file,
                  icon: const Icon(Icons.upload_file_rounded),
                  label: const Text('Vidéo ou audio, 25 Mo'),
                ),
                if (url != null || path != null)
                  TextButton(
                    onPressed: _busy ? null : _remove,
                    child: const Text('Retirer le replay'),
                  ),
              ],
            ),
            GlowRow(
              icon: Icons.fact_check_rounded,
              color: Nuit.vert,
              title: 'Présence au direct',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => LivePresencePage(
                    campus: widget.campus,
                    session: '${_live['id']}',
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Ce qui a été dit',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          if (lines.isEmpty)
            const Text(
              'Ce cours n’avait pas de sous-titres.',
              style: TextStyle(color: Nuit.soft),
            )
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final MapEntry(:key, :value) in captionLangs.entries)
                  ChoiceChip(
                    label: Text.user(value),
                    selected: _captions.lang == key,
                    onSelected: (_) => _captions.choose(key),
                  ),
              ],
            ),
            if (_captions.limited)
              const Text(
                'La limite de traduction du jour est atteinte. Reviens demain.',
                style: TextStyle(color: Nuit.attention),
              ),
            const SizedBox(height: 10),
            SelectionArea(
              child: Text.user(
                [for (final l in lines) LiveCaptions.words(l)].join('\n'),
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
