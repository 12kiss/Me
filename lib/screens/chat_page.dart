import '../widgets/colombe_avatar.dart';
import '../services/notice_service.dart';
import '../services/avatar_design_service.dart';
import 'call_pages.dart';
import 'contact_profile_page.dart';

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/call_history.dart';
import '../services/chat_prefs.dart';
import '../services/chat_service.dart';
import '../services/community_service.dart';
import 'community_pages.dart';
import '../services/contact_service.dart';
import '../services/device_files.dart';
import '../services/media_service.dart';
import '../services/message_cache_service.dart';
import '../services/message_outbox_service.dart';
import '../services/product_content_service.dart';
import '../services/place_reader.dart';
import '../services/read_status_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/chat_call.dart';
import '../widgets/chat_motion.dart';
import '../widgets/emoji_tray.dart';
import '../widgets/media_content.dart';
import '../widgets/message_bubble.dart';
import '../widgets/message_tools.dart';
import '../widgets/message_extras.dart';
import '../widgets/nuit.dart';
import 'wallpaper_page.dart';
import 'forward_page.dart';
import 'group_pages.dart';
import 'private_chat.dart';
import 'photo_studio.dart';

class ChatPage extends StatefulWidget {
  final String conversationId;
  final String title;
  final bool isGroup;
  final bool embedded;
  final String? counterpartId;
  final Map<String, String>? initialProfiles;
  final Map<String, String>? initialAvatars;
  final Map<String, String>? initialStatuses;
  final Map<String, String>? initialPresence;

  const ChatPage({
    super.key,
    required this.conversationId,
    required this.title,
    this.isGroup = false,
    this.embedded = false,
    this.counterpartId,
    this.initialProfiles,
    this.initialAvatars,
    this.initialStatuses,
    this.initialPresence,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();

  bool _sending = false;
  bool _uploadingAttachment = false;
  bool _flushingOutbox = false;
  bool _messagesLoading = true;
  String? _messagesError;
  Map<String, String> _profiles = {};
  Map<String, String> _avatars = {};
  Map<String, int> _avatarDesigns = {};
  Map<String, String> _statuses = {};
  Map<String, String> _presence = {};
  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _olderMessages = [];
  bool _loadingOlder = false;
  bool _hasOlder = true;
  List<PendingMessage> _pendingMessages = [];
  StreamSubscription<List<Map<String, dynamic>>>? _messagesSubscription;
  Timer? _outboxRetryTimer;
  final _inputFocus = FocusNode();
  StreamSubscription<List<Map<String, dynamic>>>? _reactionsSubscription;
  StreamSubscription<List<Map<String, dynamic>>>? _readsSubscription;
  RealtimeChannel? _typingChannel;
  Timer? _presenceTimer;
  Timer? _typingTimer;
  DateTime _lastTypingSent = DateTime(2000);
  List<Map<String, dynamic>> _reactions = [];
  DateTime? _otherReadAt;
  DateTime? _otherReceivedAt;
  StreamSubscription<List<Map<String, dynamic>>>? _votesSubscription;
  StreamSubscription<List<Map<String, dynamic>>>? _deliveriesSubscription;
  List<Map<String, dynamic>> _votes = [];
  String? _presenceText;
  String? _typingName;
  int? _memberCount;

  Future<void> _countMembers() async {
    try {
      final rows = await supabase
          .from('conversation_members')
          .select('user_id')
          .eq('conversation_id', widget.conversationId);
      if (mounted && rows.isNotEmpty) {
        setState(() => _memberCount = rows.length);
      }
    } catch (_) {
      // Le titre du groupe reste affiché sans le nombre.
    }
  }

  Map<String, dynamic>? _replyingTo;
  Map<String, dynamic>? _editing;
  bool _canPost = true;

  /// Une discussion ouverte par un inconnu, encore sans réponse.
  ({bool fresh, bool mine})? _talk;
  bool _recording = false;
  bool _hasText = false;
  final List<OutgoingMedia> _pendingMedia = [];
  final Set<String> _forgotten = {};
  late final _prefs = ChatPrefs.of(_myId);

  /// Dernier message montré quand la personne relit plus haut : la suite attend.
  String? _heldAt;
  bool _away = false;
  bool _olderFailed = false;
  bool _emojiOpen = false;
  bool _flushAgain = false;
  Timer? _draftTimer;

  /// Messages déjà là : ceux-ci n'ont pas besoin d'animation d'arrivée.
  final Set<String> _settled = {};
  DateTime? _lastRead;
  bool _lastReadKnown = false;
  bool _streamSeen = false;
  String? _firstNew;

  String get _myId => supabase.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    NoticeService.entered('chat:${widget.conversationId}');
    // Après l'affichage : la liste derrière ne peut pas changer pendant ce temps.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _prefs.ready;
      if (mounted) await _prefs.setUnread(widget.conversationId, false);
    });
    _restoreDraft();
    _prefs.addListener(_prefsChanged);
    CallHistory.entries.addListener(_callsChanged);
    unawaited(CallHistory.load());
    _inputController.addListener(_textChanged);
    _scrollController.addListener(_scrolled);
    unawaited(_findLastRead());
    _profiles = Map<String, String>.from(widget.initialProfiles ?? {});
    _avatars = Map<String, String>.from(widget.initialAvatars ?? {});
    _statuses = Map<String, String>.from(widget.initialStatuses ?? {});
    _presence = Map<String, String>.from(widget.initialPresence ?? {});
    _loadProfiles();
    _subscribeExtras();
    unawaited(_restoreCacheAndSubscribe());
    _outboxRetryTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) => unawaited(_flushOutbox()),
    );
  }

  @override
  void dispose() {
    NoticeService.left('chat:${widget.conversationId}');
    _draftTimer?.cancel();
    if (_editing == null) {
      final prefs = _prefs,
          chat = widget.conversationId,
          text = _inputController.text;
      // La liste ne peut pas se redessiner pendant que cette page se ferme.
      Future.microtask(() => prefs.setDraft(chat, text));
    }
    _prefs.removeListener(_prefsChanged);
    CallHistory.entries.removeListener(_callsChanged);
    _inputController.dispose();
    _scrollController.dispose();
    _messagesSubscription?.cancel();
    _outboxRetryTimer?.cancel();
    _inputFocus.dispose();
    _reactionsSubscription?.cancel();
    _readsSubscription?.cancel();
    _votesSubscription?.cancel();
    _deliveriesSubscription?.cancel();
    _presenceTimer?.cancel();
    _typingTimer?.cancel();
    if (_typingChannel != null) {
      unawaited(supabase.removeChannel(_typingChannel!));
    }
    super.dispose();
  }

  Future<void> _loadTalk() async {
    try {
      final talk = await ContactService.talk(widget.conversationId);
      if (mounted) setState(() => _talk = talk.fresh ? talk : null);
    } catch (_) {
      // La discussion marche aussi sans ce bandeau.
    }
  }

  /// Le bandeau disparaît dès que l'autre personne a répondu.
  ({bool fresh, bool mine})? get _freshTalk {
    final talk = _talk;
    if (talk == null) return null;
    final answered = [
      ..._messages,
      for (final pending in _pendingMessages) pending.toMessageRow(),
    ].any((m) => (m['sender_id'] == _myId) != talk.mine);
    return answered ? null : talk;
  }

  Future<void> _answerTalk(String action) async {
    try {
      await ContactService.answerTalk(widget.conversationId, action);
      if (!mounted) return;
      if (action == 'accept') {
        setState(() => _talk = null);
      } else {
        showMsg(context, 'Cette personne ne peut plus t’écrire.');
        await Navigator.maybePop(context);
      }
    } catch (error) {
      if (mounted) {
        showMsg(context, ContactService.friendlyError(error), isError: true);
      }
    }
  }

  Widget _talkBar(bool mine) {
    final left =
        5 -
        _pendingMessages.length -
        _messages.where((m) => m['sender_id'] == _myId).length;
    return Container(
      width: double.infinity,
      color: Nuit.panel,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: mine
          ? Text(
              left > 0
                  ? 'Première discussion : 5 messages au plus avant sa réponse. Photos, vocaux et appels ensuite.'
                  : 'Tu as écrit 5 messages. La suite s’ouvre dès sa réponse.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Nuit.soft, fontSize: 13.5),
            )
          : Column(
              children: [
                const Text(
                  'Tu ne connais pas cette personne ? Réponds pour accepter, ou bloque-la.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Nuit.soft, fontSize: 13.5),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  children: [
                    TextButton(
                      onPressed: () => _answerTalk('accept'),
                      child: const Text('Accepter'),
                    ),
                    TextButton(
                      onPressed: () => _answerTalk('block'),
                      child: const Text('Bloquer'),
                    ),
                    TextButton(
                      onPressed: () => _answerTalk('report'),
                      child: const Text('Signaler et bloquer'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  /// Réactions, lecture, présence et « écrit… ». Rien ici ne bloque les messages.
  void _subscribeExtras() {
    if (widget.isGroup) {
      // Dans un salon d'annonces, on n'écrit que si l'on est responsable.
      _canPost = widget.title != defaultGroupName && _community == null;
      unawaited(
        ContactService.canPost(widget.conversationId).then((allowed) {
          if (mounted) setState(() => _canPost = allowed);
        }),
      );
    }
    if (!widget.isGroup) unawaited(_loadTalk());
    if (widget.isGroup) unawaited(_countMembers());
    _reactionsSubscription = supabase
        .from('message_reactions')
        .stream(primaryKey: ['message_id', 'user_id'])
        .eq('conversation_id', widget.conversationId)
        .listen((rows) {
          if (mounted) setState(() => _reactions = rows);
        }, onError: (Object _) {});
    _votesSubscription = supabase
        .from('poll_votes')
        .stream(primaryKey: ['message_id', 'user_id'])
        .eq('conversation_id', widget.conversationId)
        .listen((rows) {
          if (mounted) setState(() => _votes = rows);
        }, onError: (Object _) {});
    if (!widget.isGroup && widget.counterpartId != null) {
      _deliveriesSubscription = supabase
          .from('conversation_deliveries')
          .stream(primaryKey: ['conversation_id', 'user_id'])
          .eq('conversation_id', widget.conversationId)
          .listen((rows) {
            final row = rows
                .where((r) => r['user_id'] == widget.counterpartId)
                .firstOrNull;
            if (mounted) {
              setState(
                () => _otherReceivedAt = DateTime.tryParse(
                  row?['last_delivered_at']?.toString() ?? '',
                )?.toLocal(),
              );
            }
          }, onError: (Object _) {});
      _readsSubscription = supabase
          .from('conversation_reads')
          .stream(primaryKey: ['conversation_id', 'user_id'])
          .eq('conversation_id', widget.conversationId)
          .listen((rows) {
            final row = rows
                .where((r) => r['user_id'] == widget.counterpartId)
                .firstOrNull;
            if (mounted) {
              setState(
                () => _otherReadAt = DateTime.tryParse(
                  row?['last_read_at']?.toString() ?? '',
                )?.toLocal(),
              );
            }
          }, onError: (Object _) {});
      unawaited(_loadPresence());
      _presenceTimer = Timer.periodic(
        const Duration(seconds: 45),
        (_) => unawaited(_loadPresence()),
      );
    }
    _typingChannel = supabase
        .channel('colombe_typing_${widget.conversationId}')
        .onBroadcast(
          event: 'typing',
          callback: (payload) {
            final id = payload['user']?.toString();
            if (!mounted || id == null || id == _myId) return;
            final name = _profiles[id];
            if (name == null) return;
            setState(() => _typingName = name);
            _typingTimer?.cancel();
            _typingTimer = Timer(const Duration(seconds: 4), () {
              if (mounted) setState(() => _typingName = null);
            });
          },
        )
        .subscribe();
  }

  Future<void> _loadPresence() async {
    try {
      final row = await supabase.rpc(
        'colombe_presence',
        params: {'p_user': widget.counterpartId},
      );
      if (mounted) {
        setState(
          () => _presenceText = ChatService.presenceLabel(
            row as Map,
            DateTime.now(),
          ),
        );
      }
    } catch (_) {
      // Sans réseau, on garde le statut choisi par la personne.
    }
  }

  void _textChanged() {
    final hasText = _inputController.text.trim().isNotEmpty;
    if (hasText != _hasText && mounted) setState(() => _hasText = hasText);
    if (_editing != null) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 600), () {
      if (mounted && _editing == null) {
        unawaited(
          _prefs.setDraft(widget.conversationId, _inputController.text),
        );
      }
    });
  }

  void _prefsChanged() {
    if (mounted) setState(() {});
  }

  void _restoreDraft() {
    void put() {
      final draft = _prefs.draft(widget.conversationId);
      if (draft.isEmpty || _inputController.text.isNotEmpty) return;
      _inputController.text = draft;
      _hasText = true;
    }

    put();
    unawaited(
      _prefs.ready.then((_) {
        if (mounted) setState(put);
      }),
    );
  }

  static String _keyOf(Map<String, dynamic> message) =>
      (message['client_message_id'] ?? message['id']).toString();

  Future<void> _findLastRead() async {
    _lastRead = await ReadStatusService.getLastRead(
      _myId,
      widget.conversationId,
    );
    _lastReadKnown = true;
    _markFirstNew();
  }

  /// Place une seule fois le repère « Nouveaux messages », à l'ouverture.
  void _markFirstNew() {
    if (!mounted || !_lastReadKnown || !_streamSeen || _firstNew != null) {
      return;
    }
    final since = _lastRead;
    final first = since == null
        ? null
        : _visibleMessages.where((m) {
            final at = DateTime.tryParse(m['created_at']?.toString() ?? '');
            return m['sender_id'] != _myId && at != null && at.isAfter(since);
          }).firstOrNull;
    setState(() => _firstNew = first == null ? '' : _keyOf(first));
  }

  void _scrolled() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (!_away && position.pixels > 220) {
      setState(() {
        _away = true;
        final last = _visibleMessages.lastOrNull;
        _heldAt = last == null ? null : _keyOf(last);
      });
    } else if (_away && position.pixels < 40) {
      setState(() {
        _away = false;
        _heldAt = null;
      });
    }
    if (_hasOlder &&
        _streamSeen &&
        !_loadingOlder &&
        !_olderFailed &&
        position.pixels > position.maxScrollExtent - 300 &&
        position.pixels > 0) {
      unawaited(_loadOlder());
    }
  }

  void _toBottom() {
    if (_away) {
      setState(() {
        _away = false;
        _heldAt = null;
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (_scrollController.position.pixels > 2500) {
        _scrollController.jumpTo(900);
      }
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _reply(Map<String, dynamic> message) {
    if (_editing != null) _cancelCompose();
    setState(() {
      _replyingTo = message;
      _emojiOpen = false;
    });
    _inputFocus.requestFocus();
  }

  void _edit(Map<String, dynamic> message) {
    final draft = _editing == null ? _inputController.text : '';
    if (draft.trim().isNotEmpty) {
      unawaited(_prefs.setDraft(widget.conversationId, draft));
    }
    setState(() {
      _replyingTo = null;
      _editing = message;
      _emojiOpen = false;
    });
    _inputController.text = message['body']?.toString() ?? '';
    _inputFocus.requestFocus();
  }

  /// Clavier d'ordinateur : Entrée envoie, ↑ modifie, Échap annule.
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (_editing == null && _replyingTo == null && !_emojiOpen) {
        return KeyEventResult.ignored;
      }
      _emojiOpen = false;
      _cancelCompose();
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        !HardwareKeyboard.instance.isShiftPressed &&
        !_inputController.value.composing.isValid) {
      unawaited(_send());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp &&
        _inputController.text.isEmpty &&
        _editing == null) {
      final last = _visibleMessages.reversed.where((m) {
        return m['sender_id'] == _myId &&
            actionsFor(
              message: m,
              mine: true,
              now: DateTime.now(),
            ).contains(MessageAction.edit);
      }).firstOrNull;
      if (last == null) return KeyEventResult.ignored;
      _edit(last);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Supprimé pour moi : le message reste chez les autres.
  void _hideForMe(Map<String, dynamic> message) {
    final id = message['id'].toString();
    unawaited(_prefs.setGone(widget.conversationId, id, true));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Message supprimé pour toi.'),
          duration: const Duration(seconds: 5),
          persist: false,
          action: SnackBarAction(
            label: 'Annuler',
            onPressed: () =>
                unawaited(_prefs.setGone(widget.conversationId, id, false)),
          ),
        ),
      );
  }

  Future<void> _forward(Map<String, dynamic> message) async {
    final target = await Navigator.push<ForwardTarget>(
      context,
      MaterialPageRoute(
        builder: (_) => ForwardPage(except: widget.conversationId),
      ),
    );
    if (target == null || !mounted) return;
    try {
      if (MediaService.of(message) == null) {
        final pending = PendingMessage(
          clientMessageId: MessageOutboxService.newClientMessageId(),
          conversationId: target.id,
          senderId: _myId,
          body: message['body'].toString(),
          createdAt: DateTime.now().toUtc(),
        );
        await MessageOutboxService.enqueue(pending);
        try {
          await ChatService.send(pending);
          await MessageOutboxService.remove(pending);
        } catch (error) {
          if (!ChatService.isRefused(error)) {
            if (mounted) {
              showMsg(
                context,
                'Pas de réseau : le message partira à l’ouverture de la discussion avec ${target.title}.',
              );
            }
            return;
          }
          await MessageOutboxService.remove(pending);
          rethrow;
        }
      } else {
        final body = message['body']?.toString() ?? '';
        await MediaService.send(
          target.id,
          await preparePhoto(
            await MediaService.load(message),
            caption: body == '📷 Photo' ? '' : body,
          ),
        );
      }
      if (mounted) showMsg(context, 'Transféré à ${target.title}.');
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Transfert impossible.', isError: true);
      }
    }
  }

  void _onTyping(String text) {
    final now = DateTime.now();
    if (text.trim().isEmpty ||
        _editing != null ||
        now.difference(_lastTypingSent) < const Duration(seconds: 3)) {
      return;
    }
    _lastTypingSent = now;
    unawaited(
      _typingChannel
              ?.sendBroadcastMessage(event: 'typing', payload: {'user': _myId})
              .then((_) {}, onError: (Object _) {}) ??
          Future.value(),
    );
  }

  String? _authorOf(Map<String, dynamic>? message) {
    final id = message?['sender_id']?.toString();
    if (id == null) return null;
    return id == _myId ? 'Vous' : _profiles[id] ?? 'Membre';
  }

  List<PollVote> _votesOf(Object? messageId) => [
    for (final row in _votes)
      if (row['message_id'] == messageId)
        (
          user: row['user_id'].toString(),
          choice: (row['choice'] as num).toInt(),
        ),
  ];

  /// Le vote se voit tout de suite ; s'il est refusé, l'ancien revient.
  Future<void> _vote(String id, int? choice) async {
    final before = _votes;
    setState(
      () => _votes = [
        for (final row in _votes)
          if (row['message_id'] != id || row['user_id'] != _myId) row,
        if (choice != null)
          {'message_id': id, 'user_id': _myId, 'choice': choice},
      ],
    );
    if (!await _change(() => ChatService.vote(id, choice)) && mounted) {
      setState(() => _votes = before);
    }
  }

  Future<void> _newPoll() async {
    final poll =
        await Navigator.push<({String question, List<String> options})>(
          context,
          MaterialPageRoute(builder: (_) => const PollPage()),
        );
    if (poll == null || !mounted) return;
    try {
      await ChatService.sendPoll(
        widget.conversationId,
        poll.question,
        poll.options,
      );
      if (mounted) _toBottom();
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Sondage non envoyé. Vérifiez la connexion.',
          isError: true,
        );
      }
    }
  }

  bool _gifBusy = false;

  Future<void> _sendGif(String code, String label) async {
    if (_gifBusy) return;
    _gifBusy = true;
    try {
      await ChatService.sendGif(
        widget.conversationId,
        code,
        label,
        _replyingTo?['id']?.toString(),
      );
      if (mounted) {
        setState(() => _replyingTo = null);
        _toBottom();
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'GIF non envoyé. Vérifie la connexion.',
          isError: true,
        );
      }
    } finally {
      _gifBusy = false;
    }
  }

  Map<String, int> _reactionsOf(Object? messageId) {
    final result = <String, int>{};
    for (final row in _reactions) {
      if (row['message_id'] != messageId) continue;
      final emoji = row['emoji'].toString();
      result[emoji] = (result[emoji] ?? 0) + 1;
    }
    return result;
  }

  Future<void> _openActions(Map<String, dynamic> message, bool mine) async {
    final actions = actionsFor(
      message: message,
      mine: mine,
      now: DateTime.now(),
    );
    if (actions.isEmpty) return;
    final id = message['id'].toString();
    final choice = await showMessageActions(
      context,
      actions: actions,
      myReaction: _reactions
          .where((r) => r['message_id'] == id && r['user_id'] == _myId)
          .firstOrNull?['emoji']
          ?.toString(),
    );
    if (choice == null || !mounted) return;
    if (choice.reaction != null) {
      await _change(
        () => ChatService.react(
          id,
          choice.reaction!.isEmpty ? null : choice.reaction,
        ),
      );
      return;
    }
    switch (choice.action!) {
      case MessageAction.reply:
        _reply(message);
      case MessageAction.forward:
        await _forward(message);
      case MessageAction.hide:
        _hideForMe(message);
      case MessageAction.copy:
        await Clipboard.setData(
          ClipboardData(text: message['body']?.toString() ?? ''),
        );
        if (mounted) showMsg(context, 'Message copié.');
      case MessageAction.translate:
        await showTranslation(context, message['body']?.toString() ?? '');
      case MessageAction.edit:
        _edit(message);
      case MessageAction.delete:
        await _confirmDelete(id);
      case MessageAction.save:
        await _saveMedia(message);
      case MessageAction.report:
        await _reportMessage(id);
    }
  }

  Future<void> _saveMedia(Map<String, dynamic> message) async {
    try {
      final bytes = await MediaService.load(message);
      final place = await DeviceFiles.save(
        DeviceFiles.mediaName(
          message['id'].toString(),
          MediaService.extensionOf(MediaService.of(message)!),
        ),
        bytes,
      );
      if (mounted) {
        showMsg(
          context,
          place == null
              ? 'Autorise l’accès aux fichiers pour enregistrer.'
              : 'Enregistré dans ton appareil : $place.',
        );
      }
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Ce fichier n’est plus disponible.', isError: true);
      }
    }
  }

  Future<void> _reportMessage(String id) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Pourquoi signaler ce message ?'),
        children: [
          for (final text in const [
            'Il me met mal à l’aise',
            'Insulte ou harcèlement',
            'Photo choquante',
            'Arnaque ou faux compte',
            'Autre raison',
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, text),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(text),
              ),
            ),
        ],
      ),
    );
    if (reason == null) return;
    try {
      await ChatService.report(id, reason);
      if (mounted) {
        showMsg(
          context,
          'Message signalé à la direction. En cas de danger, parlez-en à un adulte de confiance.',
        );
      }
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Signalement impossible. Réessayez.', isError: true);
      }
    }
  }

  /// La position part une seule fois, après une confirmation.
  Future<void> _sendPlace() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Envoyer où tu es ?'),
        content: Text(
          widget.isGroup
              ? 'Tout le groupe verra l’endroit exact où tu te trouves. COLOMBE l’envoie une seule fois et ne te suit pas.'
              : 'Cette personne verra l’endroit exact où tu te trouves. Envoie-le seulement à quelqu’un de confiance. COLOMBE l’envoie une seule fois et ne te suit pas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Envoyer'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    showMsg(context, 'Recherche de ta position…');
    try {
      final place = await Place.read();
      if (!mounted) return;
      if (place == null) {
        showMsg(context, 'Autorise la position pour l’envoyer.', isError: true);
        return;
      }
      await _queueText(place.message);
    } catch (error) {
      if (!mounted) return;
      showMsg(
        context,
        '$error'.contains('off')
            ? 'Active la localisation du téléphone, puis réessaie.'
            : 'Position introuvable. Réessaie dehors ou près d’une fenêtre.',
        isError: true,
      );
    }
  }

  /// Combien de temps les nouveaux messages restent.
  Future<void> _chooseVanish() async {
    int? now;
    try {
      final row = await supabase
          .from('conversations')
          .select('vanish_days')
          .eq('id', widget.conversationId)
          .single();
      now = row['vanish_days'] as int?;
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Action impossible. Vérifiez Internet.',
          isError: true,
        );
      }
      return;
    }
    if (!mounted) return;
    final days = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Messages qui disparaissent'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'Les nouveaux messages, photos et vocaux s’effacent pour tout le monde après ce délai. Les documents restent. Quelqu’un peut toujours faire une capture d’écran.',
              style: TextStyle(color: Nuit.soft, fontSize: 14),
            ),
          ),
          for (final (value, label) in const [
            (0, 'Jamais'),
            (1, '24 heures'),
            (7, '7 jours'),
            (30, '30 jours'),
            (90, '90 jours'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, value),
              child: Row(
                children: [
                  Icon(
                    (now ?? 0) == value
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                  ),
                  const SizedBox(width: 12),
                  Text(label),
                ],
              ),
            ),
        ],
      ),
    );
    if (days == null || days == (now ?? 0)) return;
    try {
      await supabase.rpc(
        'colombe_set_vanish',
        params: {'p_conversation': widget.conversationId, 'p_days': days},
      );
    } catch (error) {
      if (!mounted) return;
      showMsg(
        context,
        '$error'.contains('Forbidden')
            ? 'Seul un responsable du groupe peut changer ce réglage.'
            : 'Action impossible. Vérifiez Internet.',
        isError: true,
      );
    }
  }

  Future<void> _attach() async {
    final picker = ImagePicker();
    final callable = widget.isGroup || widget.counterpartId != null;
    final items = [
      if (picker.supportsImageSource(ImageSource.camera))
        ('camera', 'Photo', Icons.photo_camera_rounded, Nuit.rose),
      ('gallery', 'Galerie', Icons.photo_library_rounded, Nuit.violet),
      ('music', 'Musique', Icons.music_note_rounded, Nuit.orange),
      ('file', 'Document', Icons.description_rounded, Nuit.bleu),
      ('poll', 'Sondage', Icons.bar_chart_rounded, Nuit.orange),
      // Jamais avec quelqu'un que l'on ne connaît pas encore.
      if (Place.available && _freshTalk == null)
        ('place', 'Position', Icons.place_rounded, Nuit.rouge),
      if (callable) ('audio', 'Appel', Icons.call_rounded, Nuit.vert),
      if (callable) ('video', 'Vidéo appel', Icons.videocam_rounded, Nuit.cyan),
    ];
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 14,
            children: [
              for (final (value, label, icon, color) in items)
                InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => Navigator.pop(context, value),
                  child: SizedBox(
                    width: 84,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GlowIcon(icon, color: color, size: 56),
                        const SizedBox(height: 6),
                        Text(
                          label,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'poll') return _newPoll();
    if (choice == 'place') return _sendPlace();
    if (choice == 'audio') return _call(audio: true);
    if (choice == 'video') return _call(audio: false);
    if (choice == 'file') {
      return _pickAndUploadAttachment(const [
        'pdf',
        'txt',
        'doc',
        'docx',
        'xls',
        'xlsx',
        'jpg',
        'jpeg',
        'png',
        'webp',
      ]);
    }
    if (choice == 'music') {
      return _pickAndUploadAttachment(const ['mp3', 'm4a', 'wav']);
    }
    try {
      final picked = await picker.pickImage(
        source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      final done = await PhotoStudio.open(context, bytes);
      if (done == null || !mounted) return;
      final caption = done.caption;
      final media = await preparePhoto(
        done.bytes,
        caption: caption,
        replyTo: _replyingTo?['id']?.toString(),
      );
      if (mounted) _queueMedia(media);
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Photo impossible à préparer. Essayez une autre photo.',
          isError: true,
        );
      }
    }
  }

  Future<String> _voicePath(String extension) async {
    if (kIsWeb) return '';
    final file = await MediaStore.file('enregistrement', extension);
    await file!.parent.create(recursive: true);
    return file.path;
  }

  void _stopRecording(String? problem) {
    setState(() => _recording = false);
    if (problem != null) showMsg(context, problem, isError: true);
  }

  void _queueMedia(OutgoingMedia media) {
    setState(() {
      _recording = false;
      _replyingTo = null;
      _pendingMedia.add(media);
    });
    _toBottom();
    unawaited(_sendMedia(media));
  }

  Future<void> _sendMedia(OutgoingMedia media) async {
    if (mounted) setState(() => media.failed = false);
    try {
      final id = await MediaService.send(widget.conversationId, media);
      if (!mounted) return;
      final row = media.toRow(widget.conversationId, _myId)
        ..['id'] = id
        ..['delivery_state'] = 'sent';
      (row['media'] as Map)['path'] =
          '${widget.conversationId}/$_myId/${media.clientMessageId}.${media.extension}';
      setState(() {
        _pendingMedia.remove(media);
        // Si le direct a déjà apporté le message, sa version est gardée.
        _messages = _deduplicateAndSort([..._messages, row]);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => media.failed = true);
      showMsg(context, MediaService.friendlyError(error), isError: true);
    }
  }

  OutgoingMedia? _pendingMediaOf(Map<String, dynamic> message) =>
      message['delivery_state'] != 'pending'
      ? null
      : _pendingMedia
            .where((m) => m.clientMessageId == message['client_message_id'])
            .firstOrNull;

  void _discard(Map<String, dynamic> message) {
    final media = _pendingMediaOf(message);
    if (media != null) {
      setState(() => _pendingMedia.remove(media));
    } else {
      unawaited(
        _discardPendingMessage(message['client_message_id'].toString()),
      );
    }
  }

  void _retry(Map<String, dynamic> message) {
    final media = _pendingMediaOf(message);
    if (media != null && media.failed) unawaited(_sendMedia(media));
  }

  /// Un message supprimé pour tous quitte aussi cet appareil.
  void _forgetDeleted(List<Map<String, dynamic>> rows) {
    for (final row in rows) {
      final id = row['id'].toString();
      if (row['deleted_at'] != null && _forgotten.add(id)) {
        unawaited(MediaStore.delete(id).then((_) {}, onError: (Object _) {}));
      }
    }
  }

  Future<void> _confirmDelete(String id) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer pour tous ?'),
        content: const Text('Le message disparaît chez tout le monde.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _change(() => ChatService.delete(id), () {
      _patch(id, {
        'body': 'Message supprimé',
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
        'media': null,
      });
    });
  }

  /// Le serveur décide d'abord ; l'écran change ensuite.
  Future<bool> _change(
    Future<void> Function() action, [
    VoidCallback? onDone,
  ]) async {
    try {
      await action();
      if (mounted) onDone?.call();
      return true;
    } catch (error) {
      if (mounted) {
        showMsg(
          context,
          ChatService.isRefused(error)
              ? 'Ce message ne peut plus être changé.'
              : 'Action impossible. Vérifiez la connexion.',
          isError: true,
        );
      }
      return false;
    }
  }

  void _patch(String id, Map<String, dynamic> values) {
    List<Map<String, dynamic>> apply(List<Map<String, dynamic>> rows) => [
      for (final row in rows) row['id'] == id ? {...row, ...values} : row,
    ];
    setState(() {
      _messages = apply(_messages);
      _olderMessages = apply(_olderMessages);
    });
  }

  Future<void> _saveEdit(String text) async {
    final id = _editing!['id'].toString();
    if (text == _editing!['body']) {
      _cancelCompose();
      return;
    }
    setState(() => _sending = true);
    final saved = await _change(
      () => ChatService.edit(id, text),
      () => _patch(id, {
        'body': text,
        'edited_at': DateTime.now().toUtc().toIso8601String(),
      }),
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (saved) _cancelCompose();
  }

  void _cancelCompose() {
    final wasEditing = _editing != null;
    setState(() {
      _editing = null;
      _replyingTo = null;
    });
    // Le brouillon commencé avant la modification revient.
    if (wasEditing) {
      _inputController.text = _prefs.draft(widget.conversationId);
    }
  }

  Future<void> _restoreCacheAndSubscribe() async {
    try {
      final userId = supabase.auth.currentUser?.id;
      if (userId != null) {
        final pending = await MessageOutboxService.list(
          userId: userId,
          conversationId: widget.conversationId,
        );
        final cached = await MessageCacheService.load(
          userId: userId,
          conversationId: widget.conversationId,
        );
        if (mounted && (cached.isNotEmpty || pending.isNotEmpty)) {
          setState(() {
            _messages = _deduplicateAndSort(cached);
            _pendingMessages = pending;
            _messagesLoading = false;
            _settled.addAll(_allMessages.map(_keyOf));
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _messagesLoading = false;
          _messagesError = 'Impossible de lire l’historique local.';
        });
      }
    } finally {
      if (mounted) _subscribeMessages();
    }
  }

  void _subscribeMessages() {
    _messagesSubscription = supabase
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', widget.conversationId)
        .order('created_at', ascending: false)
        .limit(100)
        .listen(
          (rows) {
            final messages = _deduplicateAndSort(rows);
            if (!mounted) return;
            _forgetDeleted(messages);
            setState(() {
              if (_olderMessages.isNotEmpty && messages.isNotEmpty) {
                _olderMessages = _deduplicateAndSort([
                  ..._olderMessages,
                  ..._messages.where(
                    (m) =>
                        (m['created_at'] ?? '').toString().compareTo(
                          messages.first['created_at'].toString(),
                        ) <
                        0,
                  ),
                ]);
              }
              if (!_streamSeen) _settled.addAll(messages.map(_keyOf));
              _messages = messages;
              if (messages.length < 100) _hasOlder = false;
              _messagesLoading = false;
              _messagesError = null;
              _streamSeen = true;
            });
            _markFirstNew();
            unawaited(
              MessageCacheService.save(
                userId: _myId,
                conversationId: widget.conversationId,
                messages: messages,
              ),
            );
            if (messages.isNotEmpty) {
              final latest = DateTime.tryParse(
                messages.last['created_at']?.toString() ?? '',
              );
              if (latest != null) {
                unawaited(
                  ReadStatusService.markAsRead(
                    _myId,
                    widget.conversationId,
                    timestamp: latest,
                  ),
                );
                if (messages.last['sender_id'] != _myId) {
                  unawaited(ChatService.markDelivered());
                }
              }
            }
            unawaited(_flushOutbox());
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _messagesLoading = false;
              _messagesError =
                  'Connexion indisponible. Historique local affiché.';
            });
          },
        );
  }

  String _profileStatusFor(String userId) {
    final status = _statuses[userId]?.trim() ?? '';
    if (status.isNotEmpty) return status;
    return switch (_presence[userId]) {
      'busy' => 'Occupé',
      'away' => 'Absent',
      _ => 'Disponible',
    };
  }

  Future<void> _loadProfiles() async {
    try {
      final rows = await supabase
          .from('profiles')
          .select('id, display_name, avatar_url, status_text, presence_status');
      final designs = await AvatarDesignService.load();
      final map = <String, String>{};
      final avatars = <String, String>{};
      final statuses = <String, String>{};
      final presence = <String, String>{};
      for (final row in rows) {
        final id = row['id']?.toString();
        final name = row['display_name']?.toString().trim();
        if (id == null) continue;
        if (name != null && name.isNotEmpty) map[id] = name;
        final avatar = row['avatar_url']?.toString().trim();
        final status = row['status_text']?.toString().trim();
        final currentPresence = row['presence_status']?.toString().trim();
        if (avatar != null && avatar.isNotEmpty) avatars[id] = avatar;
        if (status != null && status.isNotEmpty) statuses[id] = status;
        if (currentPresence != null && currentPresence.isNotEmpty) {
          presence[id] = currentPresence;
        }
      }
      if (mounted) {
        setState(() {
          _avatarDesigns = designs;
          _profiles = map;
          _avatars = avatars;
          _statuses = statuses;
          _presence = presence;
        });
      }
    } catch (_) {
      // Conservation du cache local si indisponible
    }
  }

  Future<void> _send() async {
    final text = _inputController.text.trim();
    if (text.isEmpty || _sending) return;
    if (text.length > 5000) {
      showMsg(
        context,
        'Un message ne peut pas dépasser 5 000 caractères.',
        isError: true,
      );
      return;
    }

    if (_editing != null) return _saveEdit(text);

    await _queueText(text, typed: true);
  }

  /// [typed] : le texte vient du champ, que l'on vide alors.
  Future<void> _queueText(String text, {bool typed = false}) async {
    setState(() => _sending = true);
    try {
      final pending = PendingMessage(
        replyTo: _replyingTo?['id']?.toString(),
        clientMessageId: MessageOutboxService.newClientMessageId(),
        conversationId: widget.conversationId,
        senderId: _myId,
        body: text,
        createdAt: DateTime.now().toUtc(),
      );
      await MessageOutboxService.enqueue(pending);
      if (!mounted) return;
      if (typed) {
        _inputController.clear();
        _draftTimer?.cancel();
        unawaited(_prefs.setDraft(widget.conversationId, ''));
      }
      setState(() {
        _pendingMessages = [..._pendingMessages, pending];
        _replyingTo = null;
      });
      _toBottom();
      unawaited(_flushOutbox());
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Impossible de conserver le message sur cet appareil.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Un message arrivé à sa date ne se montre plus, même sans Internet.
  static bool _expired(Map<String, dynamic> m) =>
      DateTime.tryParse(m['expires_at']?.toString() ?? '')
          ?.isBefore(DateTime.now()) ??
      false;

  List<Map<String, dynamic>> get _visibleMessages => [
    for (final m in _allMessages)
      if (!_prefs.isGone(widget.conversationId, m['id'].toString()) &&
          !_expired(m))
        m,
  ];

  List<Map<String, dynamic>> get _allMessages => _deduplicateAndSort([
    ..._olderMessages,
    ..._messages,
    ..._pendingMessages.map((message) => message.toMessageRow()),
    for (final media in _pendingMedia)
      if (!_messages.any(
        (m) => m['client_message_id'] == media.clientMessageId,
      ))
        media.toRow(widget.conversationId, _myId),
  ]);

  Future<void> _loadOlder() async {
    final current = _allMessages;
    if (_loadingOlder || current.isEmpty) return;
    final before = current.first['created_at']?.toString();
    if (before == null) return;
    setState(() {
      _loadingOlder = true;
      _olderFailed = false;
    });
    try {
      final rows = await supabase
          .from('messages')
          .select()
          .eq('conversation_id', widget.conversationId)
          .lt('created_at', before)
          .order('created_at', ascending: false)
          .limit(100);
      if (mounted) {
        setState(() {
          _settled.addAll(rows.map(_keyOf));
          _olderMessages = _deduplicateAndSort([..._olderMessages, ...rows]);
          _hasOlder = rows.length == 100;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _olderFailed = true);
        showMsg(context, 'Historique indisponible.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  /// Écrire maintenant, envoyer plus tard.
  Future<void> _schedule() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => ScheduledPage(
        conversation: widget.conversationId,
        text: _editing == null ? _inputController.text.trim() : '',
        onAdded: () {
          _inputController.clear();
          _draftTimer?.cancel();
          unawaited(_prefs.setDraft(widget.conversationId, ''));
        },
      ),
    ),
  );

  Future<void> _safetyAction(String action) async {
    if (action == 'files') return _showConversationFiles();
    if (action == 'members') return _openProfile();
    if (action == 'later') return _schedule();
    if (action == 'vanish') return _chooseVanish();
    if (action == 'fond') {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              WallpaperPage(chat: widget.conversationId, title: widget.title),
        ),
      );
      return;
    }
    try {
      if (action == 'mute') {
        final muted = (await NoticeService.settings()).muted.contains(
          widget.conversationId,
        );
        await NoticeService.mute(widget.conversationId, !muted);
        if (mounted) {
          showMsg(
            context,
            muted
                ? 'Les notifications de cette discussion sont remises.'
                : 'Les notifications de cette discussion sont coupées.',
          );
        }
        return;
      }
      if (action == 'block' && widget.counterpartId != null) {
        final existing = await supabase
            .from('user_blocks')
            .select()
            .eq('blocker_id', _myId)
            .eq('blocked_id', widget.counterpartId!)
            .maybeSingle();
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              existing == null
                  ? 'Bloquer ce contact ?'
                  : 'Débloquer ce contact ?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Confirmer'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        if (existing == null) {
          await supabase.from('user_blocks').insert({
            'blocker_id': _myId,
            'blocked_id': widget.counterpartId,
          });
        } else {
          await supabase
              .from('user_blocks')
              .delete()
              .eq('blocker_id', _myId)
              .eq('blocked_id', widget.counterpartId!);
        }
      } else if (action == 'report') {
        final reason = TextEditingController();
        final result = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Signaler la conversation'),
            content: TextField(
              controller: reason,
              maxLength: 1000,
              decoration: InputDecoration(labelText: tr('Motif')),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, reason.text.trim()),
                child: const Text('Envoyer'),
              ),
            ],
          ),
        );
        reason.dispose();
        if (result == null || result.isEmpty) return;
        await supabase.from('message_reports').insert({
          'reporter_id': _myId,
          'conversation_id': widget.conversationId,
          'reason': result,
        });
      } else if (action == 'search') {
        final query = TextEditingController();
        final term = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Rechercher un message'),
            content: TextField(
              controller: query,
              decoration: InputDecoration(labelText: tr('Texte')),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context, query.text.trim()),
                child: const Text('Chercher'),
              ),
            ],
          ),
        );
        query.dispose();
        if (term == null || term.isEmpty) return;
        final escaped = term
            .replaceAll(r'\', r'\\')
            .replaceAll('%', r'\%')
            .replaceAll('_', r'\_');
        final hits = await supabase
            .from('messages')
            .select('body,created_at')
            .eq('conversation_id', widget.conversationId)
            .ilike('body', '%$escaped%')
            .order('created_at', ascending: false)
            .limit(50);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Résultats'),
            content: SizedBox(
              width: 400,
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (hits.isEmpty) const Text('Aucun résultat'),
                  for (final hit in hits)
                    ListTile(
                      title: Text(hit['body'].toString()),
                      subtitle: Text(
                        formatChatListTime(
                          DateTime.tryParse(hit['created_at'].toString()),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Fermer'),
              ),
            ],
          ),
        );
      }
      if (mounted && action != 'search') {
        showMsg(context, 'Action enregistrée.');
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Action impossible. Vérifiez la connexion.',
          isError: true,
        );
      }
    }
  }

  Future<void> _flushOutbox() async {
    if (!mounted) return;
    if (_flushingOutbox) {
      _flushAgain = true;
      return;
    }
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return;
    _flushingOutbox = true;
    try {
      final pending = await MessageOutboxService.list(
        userId: userId,
        conversationId: widget.conversationId,
      );
      for (final message in pending) {
        try {
          final serverId = await ChatService.send(message);
          await MessageOutboxService.remove(message);
          if (!mounted) return;
          setState(() {
            _pendingMessages = _pendingMessages
                .where(
                  (item) => item.clientMessageId != message.clientMessageId,
                )
                .toList();
            _messages = _deduplicateAndSort([
              ..._messages,
              message.toMessageRow(deliveryState: 'sent')..['id'] = serverId,
            ]);
            _messagesError = null;
          });
          unawaited(
            MessageCacheService.save(
              userId: userId,
              conversationId: widget.conversationId,
              messages: _messages,
            ),
          );
        } catch (error) {
          if (mounted) {
            setState(() {
              _messagesError = ChatService.isRefused(error)
                  ? '$error'.contains('wait_reply')
                        ? 'Le message partira dès que la personne aura répondu.'
                        : 'Cette discussion n’accepte pas de nouveaux messages pour le moment.'
                  : 'Envoi en attente : le message sera réessayé dès que possible.';
            });
          }
          break;
        }
      }
    } catch (_) {
      // Keep the local queue and retry on the next timer or realtime event.
    } finally {
      _flushingOutbox = false;
      if (_flushAgain && mounted) {
        _flushAgain = false;
        unawaited(_flushOutbox());
      }
    }
  }

  Future<void> _discardPendingMessage(String clientMessageId) async {
    final index = _pendingMessages.indexWhere(
      (message) => message.clientMessageId == clientMessageId,
    );
    if (index == -1) return;
    final pending = _pendingMessages[index];
    try {
      await MessageOutboxService.remove(pending);
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Suppression du message en attente impossible.',
          isError: true,
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _pendingMessages = _pendingMessages
          .where((message) => message.clientMessageId != clientMessageId)
          .toList();
    });
  }

  Future<void> _pickAndUploadAttachment(List<String> extensions) async {
    if (_uploadingAttachment) return;
    setState(() => _uploadingAttachment = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: extensions,
      );
      if (file == null || !mounted) return;
      final length = await file.length();
      if (!mounted) return;
      if (length == null || length <= 0 || length > maxConversationFileBytes) {
        throw ArgumentError('Fichier vide ou plus grand que 25 Mo.');
      }
      final bytes = await file.readAsBytes();
      await ProductContentService.uploadConversationFile(
        conversationId: widget.conversationId,
        fileName: file.name,
        contentType: ProductContentService.contentTypeFor(file.name),
        bytes: bytes,
      );
      if (mounted) showMsg(context, 'Fichier partagé dans la conversation.');
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Envoi du fichier impossible. Limite : 25 Mo.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingAttachment = false);
    }
  }

  void _addEmoji(String emoji) {
    final value = _inputController.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final text = value.text.replaceRange(start, end, emoji);
    _inputController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  /// Efface la sélection, ou le dernier signe entier, même un emoji composé.
  void _erase() {
    final value = _inputController.value;
    final selection = value.selection;
    final end = selection.isValid ? selection.end : value.text.length;
    final before = value.text.substring(
      0,
      selection.isValid ? selection.start : end,
    );
    final kept = selection.isValid && !selection.isCollapsed
        ? before
        : before.characters.skipLast(1).toString();
    _inputController.value = TextEditingValue(
      text: kept + value.text.substring(end),
      selection: TextSelection.collapsed(offset: kept.length),
    );
  }

  Future<void> _showConversationFiles() async {
    try {
      final files = await ProductContentService.listConversationAttachments(
        widget.conversationId,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * 0.65,
            child: files.isEmpty
                ? const Center(child: Text('Aucun fichier partagé.'))
                : ListView.builder(
                    itemCount: files.length,
                    itemBuilder: (context, index) {
                      final file = files[index];
                      return ListTile(
                        leading: const Icon(Icons.attach_file),
                        title: Text.user(file.fileName),
                        subtitle: Text(
                          '${(file.sizeBytes / 1048576).toStringAsFixed(1)} Mo',
                        ),
                        trailing: IconButton(
                          tooltip: tr('Enregistrer dans mon appareil'),
                          icon: const Icon(Icons.download_for_offline_outlined),
                          onPressed: () async {
                            try {
                              await ProductContentService.cacheOffline(
                                id: 'attachment_${file.id}',
                                title: widget.title,
                                fileName: file.fileName,
                                contentType: file.contentType,
                                objectPath: file.objectPath,
                              );
                              if (sheetContext.mounted) {
                                showMsg(
                                  sheetContext,
                                  'Fichier enregistré dans ton appareil.',
                                );
                                Navigator.pop(sheetContext);
                              }
                            } catch (_) {
                              if (sheetContext.mounted) {
                                showMsg(
                                  sheetContext,
                                  'Téléchargement impossible.',
                                  isError: true,
                                );
                              }
                            }
                          },
                        ),
                      );
                    },
                  ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Impossible de charger les fichiers.', isError: true);
      }
    }
  }

  List<Map<String, dynamic>> _deduplicateAndSort(
    List<Map<String, dynamic>> raw,
  ) {
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];
    for (final row in raw) {
      final id = row['id']?.toString() ?? '';
      if (id.isNotEmpty && !seen.add(id)) continue;
      // Le même envoi, avant et après la réponse du serveur.
      final sent = row['client_message_id'];
      if (sent != null && !seen.add('${row['sender_id']}/$sent')) continue;
      result.add(row);
    }
    result.sort((a, b) {
      // Un envoi en cours reste en bas, même si l'heure du téléphone est fausse.
      final pa = a['delivery_state'] == 'pending';
      final pb = b['delivery_state'] == 'pending';
      if (pa != pb) return pa ? 1 : -1;
      final ta = DateTime.tryParse(a['created_at']?.toString() ?? '');
      final tb = DateTime.tryParse(b['created_at']?.toString() ?? '');
      if (ta == null || tb == null) return 0;
      return ta.compareTo(tb);
    });
    return result;
  }

  void _callsChanged() {
    if (mounted) setState(() {});
  }

  /// L'appel vient de finir : le serveur l'écrit un peu après.
  Future<void> _callEnded() async {
    await CallHistory.load();
    await Future<void>.delayed(const Duration(seconds: 4));
    if (mounted) await CallHistory.load();
  }

  Future<void> _call({required bool audio}) async {
    if (widget.isGroup) {
      await _groupCall(audio: audio);
      return unawaited(_callEnded());
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CallSessionPage(
          conversationId: widget.conversationId,
          conversationTitle: widget.title,
          callId: DateTime.now().microsecondsSinceEpoch.toString(),
          outgoing: true,
          targetUserId: widget.counterpartId,
          audioOnly: audio,
        ),
      ),
    );
    unawaited(_callEnded());
  }

  Future<void> _groupCall({required bool audio}) async {
    try {
      final rows = await supabase
          .from('conversation_members')
          .select('user_id')
          .eq('conversation_id', widget.conversationId);
      final ids = [
        for (final r in rows)
          if (r['user_id'].toString() != _myId) r['user_id'].toString(),
      ];
      final people = ids.isEmpty
          ? const <Map<String, dynamic>>[]
          : await supabase
                .from('profiles')
                .select('id, display_name')
                .inFilter('id', ids);
      if (!mounted) return;
      final names = {
        for (final p in people)
          p['id'].toString(): p['display_name']?.toString() ?? 'Membre',
      };
      await startGroupCall(
        context,
        conversationId: widget.conversationId,
        title: widget.title,
        members: {for (final id in ids) id: names[id] ?? 'Membre'},
        audio: audio,
      );
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Appel impossible. Vérifiez la connexion.',
          isError: true,
        );
      }
    }
  }

  /// Ce salon porte les annonces d'une communauté.
  Community? get _community =>
      CommunityService.byAnnounce(widget.conversationId);

  void _openProfile() {
    if (_community case final community?) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => CommunityPage(id: community.id)),
      );
      return;
    }
    if (widget.isGroup) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => GroupInfoPage(
            conversationId: widget.conversationId,
            title: widget.title,
          ),
        ),
      );
      return;
    }
    final person = widget.counterpartId;
    if (person == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ContactProfilePage(
          userId: person,
          name: widget.title,
          status: _presenceText ?? _profileStatusFor(person),
          photoUrl: _avatars[person],
          design: _avatarDesigns[person],
          onAudio: () => _call(audio: true),
          onVideo: () => _call(audio: false),
          onFiles: _showConversationFiles,
          onBlock: () => _safetyAction('block'),
          onReport: () => _safetyAction('report'),
        ),
      ),
    );
  }

  Widget _dayHeader(DateTime time) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Nuit.raised.withValues(alpha: .92),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        formatDayHeader(time),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Nuit.fort70,
        ),
      ),
    ),
  );

  Widget _messageRow(
    List<Map<String, dynamic>> rows,
    int index,
    Map<Object?, Map<String, dynamic>> byId,
  ) {
    DateTime? timeOf(int i) => i < 0 || i >= rows.length
        ? null
        : DateTime.tryParse(rows[i]['created_at']?.toString() ?? '')?.toLocal();
    bool sameDay(DateTime? a, DateTime? b) =>
        a != null && b != null && DateUtils.isSameDay(a, b);

    final m = rows[index];
    final senderId = m['sender_id']?.toString() ?? '';
    final mine = senderId == _myId;
    final time = timeOf(index);
    final newDay = time != null && !sameDay(time, timeOf(index - 1));
    if (m['call'] case final CallEntry call) {
      return Column(
        children: [
          if (newDay) _dayHeader(time),
          ChatCall(call, onCall: () => _call(audio: !call.video)),
        ],
      );
    }
    final firstNew = _keyOf(m) == _firstNew;
    // L'avatar se montre une seule fois, sous le dernier message d'une suite.
    final follows =
        !newDay &&
        !firstNew &&
        index > 0 &&
        rows[index - 1]['sender_id']?.toString() == senderId;
    final endsRun =
        index == rows.length - 1 ||
        rows[index + 1]['sender_id']?.toString() != senderId ||
        !sameDay(time, timeOf(index + 1)) ||
        _keyOf(rows[index + 1]) == _firstNew;
    final senderName = _profiles[senderId] ?? 'Membre';
    // En privé, on sait déjà qui parle : l'avatar ne sert que dans un groupe.
    final avatar = Padding(
      padding: const EdgeInsets.only(right: 7, bottom: 3),
      child: endsRun
          ? GestureDetector(
              onTap: _profiles[senderId] == null
                  ? null
                  : () => openPrivateChat(
                      context,
                      userId: senderId,
                      name: senderName,
                    ),
              child: ColombeAvatar(
                name: senderName,
                radius: 16,
                photoUrl: _avatars[senderId],
                design: _avatarDesigns[senderId],
              ),
            )
          : const SizedBox(width: 32),
    );
    final canReply =
        _canPost &&
        actionsFor(
          message: m,
          mine: mine,
          now: DateTime.now(),
        ).contains(MessageAction.reply);

    return Column(
      children: [
        if (newDay) _dayHeader(time),
        if (firstNew)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '— Nouveaux messages —',
              style: TextStyle(fontSize: 12, color: Nuit.aqua),
            ),
          ),
        SwipeToReply(
          onReply: canReply ? () => _reply(m) : null,
          child: Align(
            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
            child: GestureDetector(
              onTap: m['failed'] == true ? () => _retry(m) : null,
              onLongPress: () => _openActions(m, mine),
              onSecondaryTap: () => _openActions(m, mine),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (!mine && widget.isGroup) avatar,
                  Flexible(
                    child: Container(
                      margin: EdgeInsets.only(top: follows ? 1 : 8, bottom: 1),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 8,
                      ),
                      constraints: BoxConstraints(
                        // Une ligne trop longue se lit mal sur un grand écran.
                        maxWidth: widget.embedded
                            ? (MediaQuery.sizeOf(context).width * .42).clamp(
                                300,
                                620,
                              )
                            : (MediaQuery.sizeOf(context).width * .82).clamp(
                                0,
                                620,
                              ),
                      ),
                      decoration: BoxDecoration(
                        gradient: mine && !isSticker(m) ? Nuit.bulle : null,
                        color: mine || isSticker(m) ? null : Nuit.raised,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(20),
                          topRight: const Radius.circular(20),
                          bottomLeft: Radius.circular(
                            mine || !endsRun ? 20 : 5,
                          ),
                          bottomRight: Radius.circular(
                            mine && endsRun ? 5 : 20,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!mine && widget.isGroup && !follows)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text.user(
                                senderName,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Nuit.tint(Nuit.of(senderName), .4),
                                ),
                              ),
                            ),
                          MessageContent(
                            message: m,
                            mine: mine,
                            quotedAuthor: _authorOf(byId[m['reply_to']]),
                            quotedText: m['reply_to'] == null
                                ? null
                                : byId[m['reply_to']]?['body']?.toString() ??
                                      'Message plus ancien',
                            reactions: _reactionsOf(m['id']),
                            read:
                                mine &&
                                time != null &&
                                _otherReadAt != null &&
                                !time.isAfter(_otherReadAt!),
                            delivered:
                                mine &&
                                time != null &&
                                _otherReceivedAt != null &&
                                !time.isAfter(_otherReceivedAt!),
                            votes: _votesOf(m['id']),
                            me: _myId,
                            nameOf: (user) => _profiles[user] ?? 'Membre',
                            onVote: (choice) =>
                                _vote(m['id'].toString(), choice),
                            onHistory: () =>
                                showMessageHistory(context, message: m),
                            onDiscard: () => _discard(m),
                            preview: _pendingMediaOf(m)?.bytes,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        toolbarHeight: 66,
        titleSpacing: widget.embedded ? 16 : 0,
        backgroundColor: Nuit.panel,
        shape: const Border(bottom: BorderSide(color: Nuit.line)),
        actions: [
          if (widget.isGroup || widget.counterpartId != null)
            IconButton(
              tooltip: tr('Appel vidéo'),
              icon: const Icon(Icons.videocam_rounded, size: 25),
              onPressed: () => _call(audio: false),
            ),
          if (widget.isGroup || widget.counterpartId != null)
            IconButton(
              tooltip: tr('Appel audio'),
              icon: const Icon(Icons.call_rounded, size: 25),
              onPressed: () => _call(audio: true),
            ),
          PopupMenuButton<String>(
            onSelected: _safetyAction,
            itemBuilder: (_) => [
              if (widget.isGroup)
                const PopupMenuItem(
                  value: 'members',
                  child: Text('Membres du groupe'),
                ),
              const PopupMenuItem(value: 'search', child: Text('Rechercher')),
              if (_canPost)
                const PopupMenuItem(
                  value: 'later',
                  child: Text('Messages programmés'),
                ),
              if (_canPost && _freshTalk == null)
                const PopupMenuItem(
                  value: 'vanish',
                  child: Text('Messages qui disparaissent'),
                ),
              const PopupMenuItem(
                value: 'files',
                child: Text('Photos et fichiers partagés'),
              ),
              if (!widget.isGroup && widget.counterpartId != null)
                const PopupMenuItem(
                  value: 'block',
                  child: Text('Bloquer ou débloquer'),
                ),
              const PopupMenuItem(
                value: 'mute',
                child: Text('Couper ou remettre les notifications'),
              ),
              const PopupMenuItem(value: 'report', child: Text('Signaler')),
              const PopupMenuItem(
                value: 'fond',
                child: Text('Changer le fond'),
              ),
            ],
          ),
        ],
        title: InkWell(
          onTap: _openProfile,
          child: Row(
            children: [
              ColombeAvatar(
                name: widget.title,
                radius: 21,
                group: widget.isGroup,
                opens: true,
                actions: [
                  (
                    icon: Icons.call_rounded,
                    label: 'Audio',
                    onTap: () => _call(audio: true),
                  ),
                  (
                    icon: Icons.videocam_rounded,
                    label: 'Vidéo',
                    onTap: () => _call(audio: false),
                  ),
                  (
                    icon: Icons.info_outline_rounded,
                    label: 'Infos',
                    onTap: _openProfile,
                  ),
                ],
                photoUrl: _avatars[widget.counterpartId],
                design: _avatarDesigns[widget.counterpartId],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.user(
                      widget.title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (_typingName != null)
                      Text(
                        widget.isGroup ? '$_typingName écrit…' : 'écrit…',
                        style: const TextStyle(
                          fontSize: 13,
                          letterSpacing: 0,
                          fontWeight: FontWeight.w500,
                          color: Nuit.aqua,
                        ),
                      )
                    else if (widget.isGroup)
                      Text(
                        _memberCount == null
                            ? 'Groupe'
                            : '$_memberCount membre${_memberCount! > 1 ? 's' : ''}',
                        style: const TextStyle(
                          fontSize: 13,
                          letterSpacing: 0,
                          fontWeight: FontWeight.w500,
                          color: Nuit.soft,
                        ),
                      )
                    else if (widget.counterpartId != null)
                      Text(
                        _presenceText ??
                            _profileStatusFor(widget.counterpartId!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          letterSpacing: 0,
                          fontWeight: FontWeight.w500,
                          color: Nuit.soft,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: ChatWallpaper(
        chat: widget.conversationId,
        child: Column(
          children: [
            if (_messagesError != null)
              Container(
                width: double.infinity,
                color: const Color(0xFF7A4A08),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Text(
                  _messagesError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            Expanded(
              child: Builder(
                builder: (context) {
                  if (_messagesLoading) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final rows = withCalls(
                    _visibleMessages,
                    CallHistory.entries.value ?? const [],
                    widget.conversationId,
                    hasOlder: _hasOlder,
                  );
                  final byId = {for (final row in rows) row['id']: row};
                  if (rows.isEmpty) {
                    return Center(
                      child: Text(
                        _messagesError == null
                            ? 'Démarrez la conversation $appEmoji'
                            : 'Aucun historique hors connexion disponible.',
                        style: const TextStyle(
                          color: Nuit.fort70,
                          fontSize: 15,
                        ),
                      ),
                    );
                  }

                  var shown = rows;
                  var waiting = 0;
                  if (_away && _heldAt != null) {
                    final at = rows.lastIndexWhere((m) => _keyOf(m) == _heldAt);
                    if (at >= 0) {
                      shown = rows.sublist(0, at + 1);
                      waiting = rows.length - shown.length;
                    }
                  }
                  final typing = _typingName != null && !_away;
                  final extra = typing ? 1 : 0;
                  final places = {
                    for (var i = 0; i < shown.length; i++)
                      _keyOf(shown[i]): shown.length - 1 - i + extra,
                  };
                  return Stack(
                    children: [
                      ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        findChildIndexCallback: (key) =>
                            key is ValueKey<String> ? places[key.value] : null,
                        itemCount: shown.length + extra + (_hasOlder ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (typing && index == 0) {
                            return Padding(
                              key: const ValueKey('typing'),
                              padding: EdgeInsets.only(
                                left: widget.isGroup ? 39 : 0,
                                top: 4,
                              ),
                              child: const Align(
                                alignment: Alignment.centerLeft,
                                child: TypingDots(),
                              ),
                            );
                          }
                          final row = shown.length - 1 - (index - extra);
                          if (row < 0) {
                            return TextButton(
                              onPressed: _loadingOlder ? null : _loadOlder,
                              child: Text(
                                _loadingOlder
                                    ? 'Chargement…'
                                    : 'Charger les messages précédents',
                              ),
                            );
                          }
                          final key = _keyOf(shown[row]);
                          return KeyedSubtree(
                            key: ValueKey(key),
                            child: BubbleEntrance(
                              animate: _settled.add(key),
                              child: _messageRow(shown, row, byId),
                            ),
                          );
                        },
                      ),
                      if (_away)
                        Positioned(
                          right: 14,
                          bottom: 10,
                          child: Badge(
                            isLabelVisible: waiting > 0,
                            label: Text('$waiting'),
                            child: RoundAction(
                              tooltip: tr(
                                waiting > 0
                                    ? '$waiting nouveaux messages'
                                    : 'Aller en bas',
                              ),
                              icon: Icons.arrow_downward_rounded,
                              color: Nuit.raised,
                              size: 42,
                              onPressed: _toBottom,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            if (_editing != null || _replyingTo != null)
              Container(
                color: Nuit.panel,
                padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                child: Row(
                  children: [
                    Icon(
                      _editing != null
                          ? Icons.edit_outlined
                          : Icons.reply_rounded,
                      color: Nuit.aqua,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _editing != null
                                ? 'Modifier le message'
                                : 'Réponse à ${_authorOf(_replyingTo) ?? 'Membre'}',
                            style: const TextStyle(
                              color: Nuit.aqua,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            (_editing ?? _replyingTo)!['body'].toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Nuit.fort70),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Annuler'),
                      onPressed: _cancelCompose,
                      icon: const Icon(Icons.close, color: Nuit.fort),
                    ),
                  ],
                ),
              ),
            if (_freshTalk case final talk?) _talkBar(talk.mine),
            if (!_canPost)
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    widget.title == defaultGroupName
                        ? 'Seule la direction de COLOMBE publie des annonces ici.'
                        : 'Seuls les responsables de la communauté publient ici.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Nuit.fort70),
                  ),
                ),
              )
            else if (_recording)
              VoiceRecorderBar(
                path: _voicePath,
                onDone: _queueMedia,
                onCancel: _stopRecording,
              )
            else
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Focus(
                          onKeyEvent: _onKey,
                          canRequestFocus: false,
                          skipTraversal: true,
                          child: TextField(
                            controller: _inputController,
                            focusNode: _inputFocus,
                            onChanged: _onTyping,
                            style: const TextStyle(color: Nuit.fort),
                            minLines: 1,
                            maxLines: 5,
                            textCapitalization: TextCapitalization.sentences,
                            textInputAction: TextInputAction.send,
                            // Le clavier reste ouvert après l'envoi.
                            onEditingComplete: () {},
                            onTap: () {
                              if (_emojiOpen) {
                                setState(() => _emojiOpen = false);
                              }
                            },
                            onSubmitted: (_) => _send(),
                            decoration: InputDecoration(
                              hintText: tr('Message'),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 13,
                              ),
                              prefixIcon: IconButton(
                                tooltip: tr(
                                  _emojiOpen ? 'Clavier' : 'Choisir un emoji',
                                ),
                                icon: Icon(
                                  _emojiOpen
                                      ? Icons.keyboard_rounded
                                      : Icons.emoji_emotions_outlined,
                                  color: Nuit.soft,
                                ),
                                onPressed: () {
                                  setState(() => _emojiOpen = !_emojiOpen);
                                  _emojiOpen
                                      ? _inputFocus.unfocus()
                                      : _inputFocus.requestFocus();
                                },
                              ),
                              suffixIcon: IconButton(
                                tooltip: tr('Joindre'),
                                onPressed: _uploadingAttachment
                                    ? null
                                    : _attach,
                                icon: _uploadingAttachment
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.attach_file_rounded,
                                        color: Nuit.soft,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!_hasText && _editing == null && !_sending)
                        GradientAction(
                          tooltip: tr('Enregistrer un vocal'),
                          icon: Icons.mic_rounded,
                          onPressed: () => setState(() => _recording = true),
                        )
                      else
                        GradientAction(
                          tooltip: tr('Envoyer'),
                          icon: Icons.send_rounded,
                          busy: _sending,
                          onPressed: _send,
                        ),
                    ],
                  ),
                ),
              ),
            if (_emojiOpen && _canPost && !_recording)
              SafeArea(
                top: false,
                child: EmojiTray(
                  onPick: _addEmoji,
                  onErase: _erase,
                  onGif: _sendGif,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
