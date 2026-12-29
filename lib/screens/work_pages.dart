import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

import '../services/campus.dart';
import '../services/grades.dart';
import '../services/media_service.dart' show preparePhoto;
import '../services/school_work.dart';
import '../ui.dart';
import '../widgets/media_content.dart' show PhotoViewer;
import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart';

String _t(Object? value) => value?.toString() ?? '';

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Les fichiers d'une copie : les photos se voient, les autres se téléchargent.
class WorkFiles extends StatelessWidget {
  const WorkFiles(this.paths, {super.key, this.onRemove});
  final List<String> paths;
  final ValueChanged<String>? onRemove;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final path in paths)
        if (SchoolWork.isPicture(path) && onRemove == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FutureBuilder(
              future: SchoolWork.load(path),
              builder: (_, found) => found.hasError
                  ? const Text('Photo impossible à ouvrir.')
                  : found.data == null
                  ? const SizedBox(
                      height: 160,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : InkWell(
                      onTap: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PhotoViewer(bytes: found.data!),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Image.memory(found.data!, fit: BoxFit.contain),
                      ),
                    ),
            ),
          )
        else
          GlowRow(
            icon: SchoolWork.isPicture(path)
                ? Icons.photo_rounded
                : Icons.description_rounded,
            color: Nuit.bleu,
            title: SchoolWork.nameOf(path),
            onTap: () async {
              try {
                await SchoolWork.save(path);
              } catch (_) {
                if (context.mounted) {
                  _say(context, 'Téléchargement impossible.');
                }
              }
            },
            trailing: onRemove == null
                ? null
                : IconButton(
                    tooltip: tr('Retirer'),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => onRemove!(path),
                  ),
          ),
    ],
  );
}

/// Rendre un devoir : écrire, photographier son cahier ou joindre un fichier.
class SubmitPage extends StatefulWidget {
  const SubmitPage({
    super.key,
    required this.item,
    required this.send,
    this.before,
  });
  final Line item;

  /// La copie déjà rendue, quand on la corrige.
  final Line? before;
  final Future<void> Function(
    String answer,
    List<String> kept,
    List<WorkFile> added,
  )
  send;

  @override
  State<SubmitPage> createState() => _SubmitPageState();
}

class _SubmitPageState extends State<SubmitPage> {
  late final _answer = TextEditingController(
    text: _t(widget.before?['answer']),
  );
  late final _kept = List<String>.from(
    (widget.before?['files'] as List?) ?? const [],
  );
  final _added = <WorkFile>[];
  bool _busy = false;

  int get _count => _kept.length + _added.length;

  @override
  void initState() {
    super.initState();
    _answer.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Future<void> _photo(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (file == null) return;
      final ready = await preparePhoto(await file.readAsBytes());
      if (!mounted) return;
      setState(
        () => _added.add((
          name: 'page_${_count + 1}.jpg',
          type: 'image/jpeg',
          bytes: ready.bytes,
        )),
      );
    } catch (_) {
      if (mounted) _say(context, 'Photo impossible à préparer.');
    }
  }

  Future<void> _file() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: workTypes.keys.toList(),
    );
    if (files.isEmpty) return;
    final file = files.single, bytes = await files.single.readAsBytes();
    final type = workTypes[file.extension?.toLowerCase()];
    if (!mounted) return;
    if (type == null || bytes.lengthInBytes > 10485760) {
      _say(context, 'Un fichier PDF, Word ou photo de 10 Mo au plus.');
      return;
    }
    setState(() => _added.add((name: file.name, type: type, bytes: bytes)));
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      await widget.send(_answer.text.trim(), _kept, _added);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say(context, campusError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = ImagePicker().supportsImageSource(ImageSource.camera);
    final full = _count >= 5;
    return SpacePage(
      title: 'Rendre le devoir',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.user(
            _t(widget.item['title']),
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          if (_t(widget.item['body']).isNotEmpty) ...[
            const SizedBox(height: 6),
            Text.user(_t(widget.item['body'])),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _answer,
            minLines: 4,
            maxLines: 14,
            maxLength: 20000,
            decoration: InputDecoration(
              hintText: tr('Écris ta réponse, ou ajoute une photo du cahier'),
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          WorkFiles(
            _kept,
            onRemove: (path) => setState(() => _kept.remove(path)),
          ),
          for (final file in _added)
            GlowCard(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  if (file.type.startsWith('image/'))
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        file.bytes,
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    const GlowIcon(Icons.description_rounded, color: Nuit.bleu),
                  const SizedBox(width: 12),
                  Expanded(child: Text.user(file.name)),
                  IconButton(
                    tooltip: tr('Retirer'),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() => _added.remove(file)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (camera)
                OutlinedButton.icon(
                  onPressed: full || _busy
                      ? null
                      : () => _photo(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_rounded),
                  label: const Text('Photographier'),
                ),
              OutlinedButton.icon(
                onPressed: full || _busy
                    ? null
                    : () => _photo(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_rounded),
                label: const Text('Galerie'),
              ),
              OutlinedButton.icon(
                onPressed: full || _busy ? null : _file,
                icon: const Icon(Icons.attach_file_rounded),
                label: const Text('Fichier'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          EnvolButton(
            label: widget.before == null ? 'Rendre' : 'Rendre de nouveau',
            busy: _busy,
            onPressed: _answer.text.trim().isEmpty && _count == 0
                ? null
                : _send,
          ),
        ],
      ),
    );
  }
}

/// Une copie devant le professeur : la réponse, les photos, puis la note.
class CopyPage extends StatefulWidget {
  const CopyPage({
    super.key,
    required this.item,
    required this.copy,
    required this.name,
    required this.grade,
  });
  final Line? item;
  final Line copy;
  final String name;
  final Future<void> Function(num score, String feedback) grade;

  @override
  State<CopyPage> createState() => _CopyPageState();
}

class _CopyPageState extends State<CopyPage> {
  late final _score = TextEditingController(
    text: widget.copy['score'] == null ? '' : points(widget.copy['score']),
  );
  late final _feedback = TextEditingController(
    text: _t(widget.copy['feedback']),
  );
  bool _busy = false;

  num get _max => num.tryParse(_t(widget.item?['max_points'])) ?? 20;

  @override
  void dispose() {
    _score.dispose();
    _feedback.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final score = readMark(_score.text, _max);
    if (score == null) {
      _say(context, 'La note va de 0 à ${points(_max)}.');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.grade(score, _feedback.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say(context, campusError(error));
    }
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: widget.name,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.user(
          _t(widget.item?['title']),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        if (_t(widget.copy['answer']).isNotEmpty)
          SpacePanel(
            child: SelectionArea(
              child: Text.user(
                _t(widget.copy['answer']),
                style: const TextStyle(height: 1.5),
              ),
            ),
          ),
        WorkFiles(
          List<String>.from((widget.copy['files'] as List?) ?? const []),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _score,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: tr('Note sur ${points(_max)}'),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _feedback,
          minLines: 2,
          maxLines: 5,
          maxLength: 300,
          decoration: InputDecoration(
            labelText: tr('Commentaire'),
            counterText: '',
          ),
        ),
        const SizedBox(height: 16),
        EnvolButton(
          label: 'Enregistrer la note',
          busy: _busy,
          onPressed: _save,
        ),
      ],
    ),
  );
}
