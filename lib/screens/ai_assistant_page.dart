import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../ui.dart';

import '../services/ai_memory.dart';
import '../config/supabase_config.dart';
import '../services/colombe_ai_service.dart';
import '../services/guides.dart';
import '../services/media_service.dart';
import '../services/wake_word.dart';
import '../utils/ui_helpers.dart';
import '../widgets/ai_links.dart';
import '../widgets/ai_picture.dart';
import '../widgets/chat_motion.dart';
import '../widgets/guide_card.dart';
import '../widgets/media_content.dart';
import '../widgets/nuit.dart';
import '../widgets/voice_orb.dart';
import 'ai_history_page.dart';
import 'ai_voice_page.dart';
import 'lesson_page.dart';

class AiAssistantPage extends StatefulWidget {
  const AiAssistantPage({super.key, this.question});

  /// Une question déjà écrite, posée dès l'ouverture.
  final String? question;

  @override
  State<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends State<AiAssistantPage>
    with WidgetsBindingObserver {
  final _prompt = TextEditingController();
  final _writing = FocusNode();
  final _scroll = ScrollController();
  final List<_AiMessage> _messages = [];
  bool _sending = false;
  bool _preparing = false;
  AiFile? _file;

  /// Mes devoirs et mes notes, envoyés seulement si je le demande.
  String _school = '';
  bool _withSchool = false;

  /// La discussion en cours, gardée si la personne le veut bien.
  String? _chat;
  AiChat? _last;
  bool _reading = false;

  StreamSubscription<AiPiece>? _answer;
  bool _recording = false;
  bool _inFront = true;
  bool _wanted = false;
  late final _wake = WakeWord(
    onCall: () => unawaited(_talk()),
    canListen: () =>
        mounted &&
        _inFront &&
        !_recording &&
        !_sending &&
        (ModalRoute.of(context)?.isCurrent ?? false),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prompt.addListener(_typed);
    unawaited(_wakeIfWanted());
    unawaited(ColombeAiService.warm());
    unawaited(_findLast());
    unawaited(_findSchool());
    final question = widget.question?.trim() ?? '';
    if (question.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ask(question);
      });
    }
  }

  Future<void> _findSchool() async {
    try {
      final found = await supabase.rpc('colombe_school_context');
      if (mounted && found is String) setState(() => _school = found);
    } catch (_) {
      // Sans école, le choix ne s'affiche pas.
    }
  }

  Future<void> _findLast() async {
    try {
      final last = (await AiMemory.chats(limit: 1)).firstOrNull;
      if (mounted) setState(() => _last = last);
    } catch (_) {
      // Sans réseau, on commence une nouvelle discussion.
    }
  }

  Future<void> _history() async {
    final chat = await Navigator.push<AiChat>(
      context,
      MaterialPageRoute(builder: (_) => const AiHistoryPage()),
    );
    if (!mounted) return;
    if (chat != null) return _resume(chat);
    await _findLast();
  }

  /// Reprendre une discussion là où elle s'est arrêtée.
  Future<void> _resume(AiChat chat) async {
    if (_reading || _sending) return;
    setState(() => _reading = true);
    try {
      final lines = await AiMemory.lines(chat.id);
      if (!mounted || _sending) return;
      setState(() {
        _chat = chat.id;
        _file = null;
        _messages
          ..clear()
          ..addAll([
            for (final line in lines)
              _AiMessage(line.text, isUser: line.mine, spoken: line.spoken)
                ..links = line.mine ? const [] : linksIn(line.text),
          ]);
      });
      _down();
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Cette discussion ne s’ouvre pas. Vérifie Internet.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  void _fresh() {
    if (_sending) return;
    setState(() {
      _messages.clear();
      _chat = null;
      _file = null;
    });
    unawaited(_findLast());
  }

  void _typed() {
    if (_hasText != _prompt.text.trim().isNotEmpty) {
      setState(() => _hasText = !_hasText);
    }
  }

  bool _hasText = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _inFront = state == AppLifecycleState.resumed;

  Future<void> _wakeIfWanted() async {
    final wanted = await WakeWord.wanted();
    if (!mounted) return;
    setState(() => _wanted = wanted);
    if (wanted) await _wake.start();
  }

  Future<void> _setWake(bool on) async {
    if (!on) {
      await WakeWord.remember(false);
      await _wake.stop();
      if (mounted) setState(() => _wanted = false);
      return;
    }
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Appeler COLOMBE par son nom ?'),
        content: const Text(
          'Sur cette page, le micro écoute pour reconnaître « Colombe ». Le son passe par la reconnaissance vocale de ton appareil, souvent celle de Google. COLOMBE ne garde rien. L’écoute s’arrête après 3 minutes, ou quand tu quittes la page.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Non'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Oui, écouter'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final started = await _wake.start();
    if (!mounted) return;
    if (!started) {
      showMsg(
        context,
        'Cet appareil ne permet pas l’appel par la voix. Touche le bouton pour parler.',
        isError: true,
      );
      return;
    }
    await WakeWord.remember(true);
    if (mounted) setState(() => _wanted = true);
  }

  Future<void> _talk() async {
    await _wake.stop();
    if (!mounted) return;
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const AiVoicePage()),
    );
    // Après « au revoir », elle attend qu'on la rappelle.
    if (mounted && _wanted) await _wake.start();
    if (mounted && _messages.isEmpty) await _findLast();
  }

  Future<void> _record() async {
    await _wake.stop();
    if (mounted) setState(() => _recording = true);
  }

  void _recorded(String? problem) {
    setState(() => _recording = false);
    if (problem != null) showMsg(context, problem, isError: true);
    if (_wanted) unawaited(_wake.start());
  }

  Future<String> _audioPath(String extension) async {
    if (kIsWeb) return '';
    final file = await MediaStore.file('question_vocale', extension);
    await file!.parent.create(recursive: true);
    return file.path;
  }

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
              Wrap(
                alignment: WrapAlignment.spaceEvenly,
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
                    ('create', 'Créer', Icons.auto_awesome_rounded, Nuit.vert),
                    (
                      'search',
                      'Chercher',
                      Icons.travel_explore_rounded,
                      Nuit.cyan,
                    ),
                  ])
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.pop(context, value),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GlowIcon(icon, color: color, size: 52),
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
    if (choice == 'create' || choice == 'search') {
      final start = choice == 'create'
          ? 'Crée une image : '
          : 'Cherche en ligne : ';
      _prompt.value = TextEditingValue(
        text: start,
        selection: TextSelection.collapsed(offset: start.length),
      );
      _writing.requestFocus();
      return;
    }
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
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_answer?.cancel());
    _wake.dispose();
    _prompt.dispose();
    _writing.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final file = _file;
    final typed = _prompt.text.trim();
    if ((typed.isEmpty && file == null) || _sending || _preparing) return;
    _prompt.clear();
    _ask(typed.isEmpty ? 'Explique-moi ce document.' : typed);
  }

  /// Une question écrite, ou un message audio.
  void _ask(String text, {OutgoingMedia? audio}) {
    if (_sending) return;
    final file = _file;
    // Le dernier fichier montré reste sous les yeux de l'assistant.
    final shown = file ?? _messages.map((m) => m.file).nonNulls.lastOrNull;
    final history = [
      for (final message in _messages.where(
        (m) => !m.failed && m.text.isNotEmpty,
      ))
        {
          'role': message.isUser ? 'user' : 'assistant',
          'text': message.text.length > 1500
              ? message.text.substring(0, 1500)
              : message.text,
        },
    ];
    final question = _AiMessage(
      text,
      isUser: true,
      file: file,
      spoken: audio != null,
    );
    final answer = _AiMessage('')..live = true;
    setState(() {
      _messages.addAll([question, answer]);
      _file = null;
      _sending = true;
    });
    _down();
    void finish([Object? error]) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        answer.searching = false;
        if (error != null) {
          answer
            ..text = answer.text.isEmpty
                ? _friendlyError(error)
                : '${answer.text}…'
            ..failed = answer.text.isEmpty;
          if (question.text.isEmpty) question.failed = true;
        }
        if (Guide.read(answer.text).image case final wish?) {
          answer.picture = AiPicture(wish)..start();
        }
      });
      _down();
    }

    _answer =
        ColombeAiService.ask(
          text,
          file: shown,
          chat: _chat,
          audio: audio == null
              ? null
              : (bytes: audio.bytes, type: audio.contentType),
          history: [
            if (_withSchool && _school.isNotEmpty)
              {
                'role': 'user',
                'text':
                    'Pour m’aider, voici mes devoirs et mes notes à l’école :\n${_school.length > 1400 ? _school.substring(0, 1400) : _school}',
              },
            ...history.length > 7
                ? history.sublist(history.length - 7)
                : history,
          ],
        ).listen(
          (piece) {
            if (!mounted) return;
            setState(() {
              if (piece.chat != null) _chat = piece.chat;
              if (piece.question != null) question.text = piece.question!;
              answer.text += piece.text;
              answer.searching = piece.searching && answer.text.isEmpty;
              if (piece.links.isNotEmpty) answer.links = piece.links;
            });
            _down(near: true);
          },
          onError: finish,
          onDone: finish,
          cancelOnError: true,
        );
  }

  /// Couper la réponse, comme on coupe la parole.
  void _interrupt() {
    unawaited(_answer?.cancel());
    setState(() {
      _sending = false;
      final last = _messages.last;
      last.text = last.text.isEmpty ? 'Réponse arrêtée.' : '${last.text}…';
      if (last.text == 'Réponse arrêtée.') last.failed = true;
      final question = _messages[_messages.length - 2];
      if (question.text.isEmpty) question.failed = true;
    });
  }

  /// [near] : ne bouge pas si la personne relit plus haut.
  void _down({bool near = false}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final end = _scroll.position.maxScrollExtent;
        if (near && end - _scroll.offset > 160) return;
        if (near) {
          _scroll.jumpTo(end);
        } else {
          _scroll.animateTo(
            end,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      });

  String _friendlyError(Object error) {
    final message = error.toString();
    if (message.contains('daily_limit_reached')) {
      return 'Vous avez utilisé vos 30 questions du jour. Revenez demain, ou relisez vos échanges.';
    }
    if (message.contains('audio_silent')) {
      return 'Je n’ai rien entendu. Rapproche-toi du micro et réessaie.';
    }
    if (message.contains('audio_invalid')) {
      return 'Ce message audio est trop long. Reste en dessous de dix minutes.';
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
        if (_messages.isNotEmpty)
          IconButton(
            tooltip: tr('Nouvelle discussion'),
            onPressed: _sending ? null : _fresh,
            icon: const Icon(Icons.add_comment_rounded),
          ),
        IconButton(
          tooltip: tr('Mes discussions'),
          onPressed: _sending ? null : _history,
          icon: const Icon(Icons.history_rounded),
        ),
        IconButton(
          tooltip: tr('Choisir la voix'),
          onPressed: () => pickAiVoice(context),
          icon: const Icon(Icons.record_voice_over_rounded),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              child: const Text(
                'Je t’aide pour l’école, la vie de tous les jours et COLOMBE. Évitez d’envoyer des informations personnelles ou confidentielles.',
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
                            Semantics(
                              button: true,
                              label: tr('Parler à voix haute'),
                              child: GestureDetector(
                                onTap: _talk,
                                child: const VoiceOrb(
                                  mood: VoiceMood.listening,
                                  size: 220,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            FilledButton.icon(
                              onPressed: _talk,
                              icon: const Icon(Icons.mic_rounded),
                              label: const Text('Parler à voix haute'),
                            ),
                            if (WakeWord.possible)
                              ValueListenableBuilder(
                                valueListenable: _wake.listening,
                                builder: (context, on, _) => TextButton.icon(
                                  onPressed: () => on || !_wanted
                                      ? _setWake(!on)
                                      : _wake.start(),
                                  icon: Icon(
                                    on
                                        ? Icons.hearing_rounded
                                        : Icons.hearing_disabled_rounded,
                                  ),
                                  label: Text(
                                    on
                                        ? 'Dis « Colombe », j’arrive'
                                        : 'M’appeler en disant « Colombe »',
                                  ),
                                ),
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
                            const SizedBox(height: 14),
                            GlowRow(
                              icon: Icons.auto_awesome_rounded,
                              color: Nuit.violet,
                              title: 'Comprendre une matière',
                              subtitle: 'Une leçon ou un cours complet',
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => const LessonPage(),
                                ),
                              ),
                            ),
                            if (_last case final last?)
                              GlowRow(
                                icon: Icons.history_rounded,
                                color: Nuit.cyan,
                                title: 'Reprendre : ${last.title}',
                                subtitle: sinceDay(last.at, DateTime.now()),
                                onTap: _reading ? null : () => _resume(last),
                              ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                for (final idea in const [
                                  'Montre-moi comment ajouter un contact',
                                  'Que peut faire COLOMBE ?',
                                  'Crée l’image d’une colombe dorée',
                                  'Trouve des vidéos sur les fractions',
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
                      itemCount: _messages.length,
                      itemBuilder: (context, index) {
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
                              gradient: message.isUser ? Nuit.bulle : null,
                              color: message.isUser ? null : Nuit.raised,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (message.file case final file?)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: _FilePreview(
                                      file,
                                      ink: Colors.white,
                                    ),
                                  ),
                                if (message.spoken)
                                  const Padding(
                                    padding: EdgeInsets.only(bottom: 4),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.mic_rounded,
                                          size: 17,
                                          color: Colors.white,
                                        ),
                                        SizedBox(width: 5),
                                        Text(
                                          'Message audio',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (message.text.isEmpty && !message.failed)
                                  message.searching
                                      ? const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.travel_explore_rounded,
                                              size: 18,
                                              color: Nuit.aqua,
                                            ),
                                            SizedBox(width: 8),
                                            Flexible(
                                              child: Text(
                                                'Je cherche sur Internet…',
                                              ),
                                            ),
                                          ],
                                        )
                                      : const TypingDots()
                                else if (message.isUser)
                                  SelectableText(
                                    message.text,
                                    style: const TextStyle(color: Colors.white),
                                  )
                                else ...[
                                  if (Guide.read(message.text) case final answer
                                      when answer.text.isNotEmpty)
                                    AnswerText(
                                      answer.text,
                                      live: message.live,
                                      known: message.live
                                          ? {
                                              for (final l in message.links)
                                                l.url,
                                            }
                                          : null,
                                    ),
                                  if (message.links.isNotEmpty)
                                    LinkCards(
                                      message.links,
                                      subject: index > 0
                                          ? _messages[index - 1].text
                                          : '',
                                    ),
                                  for (final id in Guide.read(
                                    message.text,
                                  ).guides)
                                    GuideCard(id, key: ValueKey(id)),
                                  if (message.picture case final picture?)
                                    AiPictureCard(picture),
                                ],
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
                  color: Nuit.raised,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _FilePreview(file, ink: Nuit.fort, small: true),
                    ),
                    IconButton(
                      tooltip: tr('Retirer le fichier'),
                      onPressed: () => setState(() => _file = null),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
            if (_school.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: FilterChip(
                    avatar: const Icon(Icons.school_rounded, size: 18),
                    label: const Text('Avec mes devoirs et mes notes'),
                    selected: _withSchool,
                    onSelected: (v) => setState(() => _withSchool = v),
                  ),
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: _recording
                    ? VoiceRecorderBar(
                        path: _audioPath,
                        onDone: (media) {
                          _recorded(null);
                          _ask('', audio: media);
                        },
                        onCancel: _recorded,
                      )
                    : Row(
                        children: [
                          RoundAction(
                            tooltip: tr('Joindre une photo ou un document'),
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
                              focusNode: _writing,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: 4000,
                              onSubmitted: (_) => _send(),
                              decoration: InputDecoration(
                                hintText: tr('Pose ta question…'),
                                counterText: tr(''),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (_sending)
                            RoundAction(
                              onPressed: _interrupt,
                              icon: Icons.stop_rounded,
                              color: Nuit.rouge,
                              size: 48,
                              tooltip: tr('Arrêter la réponse'),
                            )
                          else if (_hasText || _file != null)
                            RoundAction(
                              onPressed: _send,
                              icon: Icons.send_rounded,
                              color: Nuit.cyan,
                              size: 48,
                              tooltip: tr('Envoyer'),
                            )
                          else ...[
                            RoundAction(
                              tooltip: tr('Envoyer un message audio'),
                              icon: Icons.mic_rounded,
                              color: Nuit.orange,
                              size: 48,
                              onPressed: _record,
                            ),
                            const SizedBox(width: 6),
                            RoundAction(
                              tooltip: tr('Parler à voix haute'),
                              icon: Icons.graphic_eq_rounded,
                              color: Nuit.rose,
                              size: 48,
                              onPressed: _talk,
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AiMessage {
  _AiMessage(this.text, {this.isUser = false, this.file, this.spoken = false});

  /// Grandit pendant que la réponse arrive.
  String text;
  bool failed = false;
  AiPicture? picture;

  /// Les liens vérifiés. [live] : la réponse vient d'arriver, seuls ceux-là se touchent.
  List<AiLink> links = const [];
  bool live = false;
  bool searching = false;
  final bool isUser;
  final AiFile? file;
  final bool spoken;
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
        semanticLabel: tr('Photo jointe'),
      ),
    );
    if (photo && !small) return picture;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        photo ? picture : Icon(Icons.description_rounded, color: ink, size: 30),
        const SizedBox(width: 10),
        Flexible(
          child: Text.user(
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
