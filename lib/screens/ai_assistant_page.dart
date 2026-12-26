import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/colombe_ai_service.dart';
import '../services/media_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';
import 'ai_voice_page.dart';

class AiAssistantPage extends StatefulWidget {
  const AiAssistantPage({super.key});

  @override
  State<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends State<AiAssistantPage> {
  final _prompt = TextEditingController();
  final _scroll = ScrollController();
  final List<_AiMessage> _messages = [];
  bool _sending = false;
  bool _preparing = false;
  AiFile? _file;

  void _talk() => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => const AiVoicePage()),
  );

  Future<void> _attach() async {
    final picker = ImagePicker();
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final (value, label, icon, color) in [
                    if (picker.supportsImageSource(ImageSource.camera))
                      (
                        'camera',
                        'Photo',
                        Icons.photo_camera_rounded,
                        Nuit.rose,
                      ),
                    (
                      'gallery',
                      'Galerie',
                      Icons.photo_library_rounded,
                      Nuit.violet,
                    ),
                    (
                      'document',
                      'Document',
                      Icons.description_rounded,
                      Nuit.bleu,
                    ),
                  ])
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.pop(context, value),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          children: [
                            GlowIcon(icon, color: color, size: 56),
                            const SizedBox(height: 6),
                            Text(label, style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Photo, PDF ou texte, 4 Mo maximum. Le fichier part chez l’assistant IA ; COLOMBE ne le garde pas. N’envoie pas la photo d’une personne.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Nuit.soft),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => _preparing = true);
    try {
      AiFile? file;
      if (choice == 'document') {
        final picked = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: AiFile.extensions,
        );
        if (picked != null) {
          final length = await picked.length();
          if (length == null || length > 20 * 1024 * 1024) {
            throw const FormatException('size');
          }
          final bytes = await picked.readAsBytes();
          final image = RegExp(
            r'\.(jpe?g|png|webp)$',
            caseSensitive: false,
          ).hasMatch(picked.name);
          file = image
              ? AiFile.photo((await preparePhoto(bytes)).bytes)
              : AiFile.document(picked.name, bytes);
        }
      } else {
        final picked = await picker.pickImage(
          source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 2400,
          maxHeight: 2400,
        );
        if (picked != null) {
          file = AiFile.photo(
            (await preparePhoto(await picked.readAsBytes())).bytes,
          );
        }
      }
      if (mounted && file != null) setState(() => _file = file);
    } on FormatException catch (error) {
      if (mounted) {
        showMsg(
          context,
          error.message == 'size'
              ? 'Ce fichier est trop gros. Limite : 4 Mo.'
              : 'Choisis une photo, un PDF ou un fichier texte.',
          isError: true,
        );
      }
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Fichier impossible à ouvrir.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  @override
  void dispose() {
    _prompt.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final file = _file;
    final typed = _prompt.text.trim();
    if ((typed.isEmpty && file == null) || _sending || _preparing) return;
    final text = typed.isEmpty ? 'Explique-moi ce document.' : typed;
    // Le dernier fichier montré reste sous les yeux de l'assistant.
    final shown = file ?? _messages.map((m) => m.file).nonNulls.lastOrNull;
    final history = [
      for (final message in _messages.where((m) => !m.failed))
        {
          'role': message.isUser ? 'user' : 'assistant',
          'text': message.text.length > 1500
              ? message.text.substring(0, 1500)
              : message.text,
        },
    ];
    setState(() {
      _messages.add(_AiMessage(text, isUser: true, file: file));
      _file = null;
      _sending = true;
      _prompt.clear();
    });
    try {
      final answer = await ColombeAiService.ask(
        text,
        file: shown,
        history: history.length > 8
            ? history.sublist(history.length - 8)
            : history,
      );
      if (!mounted) return;
      setState(() => _messages.add(_AiMessage(answer)));
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _messages.add(_AiMessage(_friendlyError(error), failed: true)),
      );
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.animateTo(
              _scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
            );
          }
        });
      }
    }
  }

  String _friendlyError(Object error) {
    final message = error.toString();
    if (message.contains('daily_limit_reached')) {
      return 'Vous avez utilisé vos 30 questions du jour. Revenez demain, ou relisez vos échanges.';
    }
    if (message.contains('file_invalid')) {
      return 'Je n’arrive pas à lire ce fichier. Essaie avec une photo plus nette.';
    }
    if (message.contains('colombe-ai') ||
        message.contains('FunctionException')) {
      return 'L’assistant ne répond pas pour le moment. Réessaie plus tard.';
    }
    return 'Je n’ai pas pu joindre l’assistant. Vérifiez votre connexion puis réessayez.';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const GlowTitle('COLOMBE IA'),
      actions: [
        IconButton(
          tooltip: 'Choisir la voix',
          onPressed: () => pickAiVoice(context),
          icon: const Icon(Icons.record_voice_over_rounded),
        ),
      ],
    ),
    body: Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          child: const Text(
            'Assistant pédagogique. Évitez d’envoyer des informations personnelles ou confidentielles.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Nuit.soft),
          ),
        ),
        Expanded(
          child: _messages.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      children: [
                        const DoveOrb(),
                        const SizedBox(height: 6),
                        FilledButton.icon(
                          onPressed: _talk,
                          icon: const Icon(Icons.mic_rounded),
                          label: const Text('Parler à voix haute'),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Je t’explique, tu apprends.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Je ne fais pas les devoirs à ta place : je t’aide à trouver.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final idea in const [
                              'Explique-moi les fractions',
                              'Interroge-moi en géographie',
                              'Aide-moi à organiser mes révisions',
                            ])
                              ActionChip(
                                label: Text(idea),
                                onPressed: () {
                                  _prompt.text = idea;
                                  _send();
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: _messages.length + (_sending ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _messages.length) {
                      return const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }
                    final message = _messages[index];
                    return Align(
                      alignment: message.isUser
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 560),
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: message.isUser ? Nuit.mine : null,
                          color: message.isUser
                              ? null
                              : const Color(0xFF202A5C),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (message.file case final file?)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _FilePreview(file, ink: Nuit.ink),
                              ),
                            SelectableText(
                              message.text,
                              style: TextStyle(
                                color: message.isUser ? Nuit.ink : Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (_file case final file?)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            decoration: BoxDecoration(
              color: const Color(0xFF1C2358),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _FilePreview(file, ink: Colors.white, small: true),
                ),
                IconButton(
                  tooltip: 'Retirer le fichier',
                  onPressed: () => setState(() => _file = null),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                RoundAction(
                  tooltip: 'Joindre une photo ou un document',
                  icon: Icons.add_rounded,
                  color: Nuit.violet,
                  size: 48,
                  busy: _preparing,
                  onPressed: _attach,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _prompt,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 4000,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: 'Pose ta question…',
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                RoundAction(
                  tooltip: 'Parler à voix haute',
                  icon: Icons.mic_rounded,
                  color: Nuit.orange,
                  size: 48,
                  onPressed: _talk,
                ),
                const SizedBox(width: 6),
                RoundAction(
                  onPressed: _send,
                  busy: _sending,
                  icon: Icons.send_rounded,
                  color: Nuit.cyan,
                  size: 48,
                  tooltip: 'Envoyer',
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _AiMessage {
  final String text;
  final bool isUser;
  final bool failed;
  final AiFile? file;
  const _AiMessage(
    this.text, {
    this.isUser = false,
    this.failed = false,
    this.file,
  });
}

class _FilePreview extends StatelessWidget {
  const _FilePreview(this.file, {required this.ink, this.small = false});
  final AiFile file;
  final Color ink;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final photo = file.kind == 'image';
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(small ? 10 : 14),
      child: Image.memory(
        file.bytes,
        width: small ? 48 : 230,
        height: small ? 48 : null,
        fit: BoxFit.cover,
        semanticLabel: 'Photo jointe',
      ),
    );
    if (photo && !small) return picture;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        photo ? picture : Icon(Icons.description_rounded, color: ink, size: 30),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            file.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
