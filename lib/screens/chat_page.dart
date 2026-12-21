import '../widgets/colombe_avatar.dart';
import '../services/avatar_design_service.dart';
import 'call_pages.dart';

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../config/supabase_config.dart';
import '../services/message_cache_service.dart';
import '../services/message_outbox_service.dart';
import '../services/product_content_service.dart';
import '../services/read_status_service.dart';
import '../utils/ui_helpers.dart';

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
  int _lastCount = 0;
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

  String get _myId => supabase.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _profiles = Map<String, String>.from(widget.initialProfiles ?? {});
    _avatars = Map<String, String>.from(widget.initialAvatars ?? {});
    _statuses = Map<String, String>.from(widget.initialStatuses ?? {});
    _presence = Map<String, String>.from(widget.initialPresence ?? {});
    _loadProfiles();
    unawaited(_restoreCacheAndSubscribe());
    _outboxRetryTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) => unawaited(_flushOutbox()),
    );
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    _messagesSubscription?.cancel();
    _outboxRetryTimer?.cancel();
    super.dispose();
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
          });
          _scrollToBottomIfNeeded(_visibleMessages.length);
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
              _messages = messages;
              if (messages.length < 100) _hasOlder = false;
              _messagesLoading = false;
              _messagesError = null;
            });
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
              }
            }
            _scrollToBottomIfNeeded(_visibleMessages.length);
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

    setState(() => _sending = true);
    try {
      final pending = PendingMessage(
        clientMessageId: MessageOutboxService.newClientMessageId(),
        conversationId: widget.conversationId,
        senderId: _myId,
        body: text,
        createdAt: DateTime.now().toUtc(),
      );
      await MessageOutboxService.enqueue(pending);
      if (!mounted) return;
      _inputController.clear();
      setState(() => _pendingMessages = [..._pendingMessages, pending]);
      _scrollToBottomIfNeeded(_visibleMessages.length);
      await _flushOutbox();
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

  List<Map<String, dynamic>> get _visibleMessages => _deduplicateAndSort([
    ..._olderMessages,
    ..._messages,
    ..._pendingMessages.map((message) => message.toMessageRow()),
  ]);

  Future<void> _loadOlder() async {
    final current = _visibleMessages;
    if (_loadingOlder || current.isEmpty) return;
    final before = current.first['created_at']?.toString();
    if (before == null) return;
    setState(() => _loadingOlder = true);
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
          _olderMessages = _deduplicateAndSort([..._olderMessages, ...rows]);
          _hasOlder = rows.length == 100;
        });
      }
    } catch (_) {
      if (mounted) showMsg(context, 'Historique indisponible.', isError: true);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _safetyAction(String action) async {
    try {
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
              decoration: const InputDecoration(labelText: 'Motif'),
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
              decoration: const InputDecoration(labelText: 'Texte'),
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
                      subtitle: Text(hit['created_at'].toString()),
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
    if (_flushingOutbox || !mounted) return;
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
          final serverId = await supabase.rpc(
            'send_message_idempotent',
            params: {
              'p_conversation_id': message.conversationId,
              'p_client_message_id': message.clientMessageId,
              'p_body': message.body,
            },
          );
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
              message.toMessageRow(deliveryState: 'sent')
                ..['id'] = serverId.toString(),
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
          _scrollToBottomIfNeeded(_visibleMessages.length);
        } catch (_) {
          if (mounted) {
            setState(() {
              _messagesError = 'Envoi en attente : le message sera réessayé dès que possible.';
            });
          }
          break;
        }
      }
    } catch (_) {
      // Keep the local queue and retry on the next timer or realtime event.
    } finally {
      _flushingOutbox = false;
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

  Future<void> _pickAndUploadAttachment() async {
    if (_uploadingAttachment) return;
    setState(() => _uploadingAttachment = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: [
          'pdf',
          'jpg',
          'jpeg',
          'png',
          'webp',
          'mp4',
          'mov',
          'mp3',
          'm4a',
          'wav',
          'txt',
          'doc',
          'docx',
          'xls',
          'xlsx',
        ],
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

  Future<void> _pickEmoji() async {
    const emojis = [
      '😀',
      '😊',
      '😂',
      '😍',
      '🥰',
      '😎',
      '🤔',
      '😢',
      '🙏',
      '👍',
      '👏',
      '❤️',
      '🎉',
      '🔥',
      '✨',
      '✅',
      '📚',
      '🕊️',
      '👋',
      '💡',
    ];
    final emoji = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in emojis)
                IconButton(
                  tooltip: item,
                  onPressed: () => Navigator.pop(context, item),
                  icon: Text(item, style: const TextStyle(fontSize: 26)),
                ),
            ],
          ),
        ),
      ),
    );
    if (emoji == null || !mounted) return;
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
                        title: Text(file.fileName),
                        subtitle: Text(
                          '${(file.sizeBytes / 1048576).toStringAsFixed(1)} Mo',
                        ),
                        trailing: IconButton(
                          tooltip: 'Enregistrer hors connexion',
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
                                  'Fichier enregistré hors connexion.',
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
      result.add(row);
    }
    result.sort((a, b) {
      final ta = DateTime.tryParse(a['created_at']?.toString() ?? '');
      final tb = DateTime.tryParse(b['created_at']?.toString() ?? '');
      if (ta == null || tb == null) return 0;
      return ta.compareTo(tb);
    });
    return result;
  }

  void _scrollToBottomIfNeeded(int count) {
    if (count == _lastCount) return;
    _lastCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF101B2A),
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        backgroundColor: const Color(0xFF14243A),
        foregroundColor: Colors.white,
        titleSpacing: 0,
        actions: [
          if (!widget.isGroup && widget.counterpartId != null)
            IconButton(
              tooltip: 'Appel vidéo privé',
              icon: const Icon(Icons.videocam_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CallSessionPage(
                    conversationId: widget.conversationId,
                    conversationTitle: widget.title,
                    callId: DateTime.now().microsecondsSinceEpoch.toString(),
                    outgoing: true,
                    targetUserId: widget.counterpartId,
                  ),
                ),
              ),
            ),
          PopupMenuButton<String>(
            onSelected: _safetyAction,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'search', child: Text('Rechercher')),
              if (!widget.isGroup && widget.counterpartId != null)
                const PopupMenuItem(
                  value: 'block',
                  child: Text('Bloquer ou débloquer'),
                ),
              const PopupMenuItem(value: 'report', child: Text('Signaler')),
            ],
          ),
          IconButton(
            tooltip: 'Fichiers partagés',
            icon: const Icon(Icons.folder_open_outlined),
            onPressed: _showConversationFiles,
          ),
        ],
        title: Row(
          children: [
            ColombeAvatar(
              name: widget.title,
              radius: 18,
              group: widget.isGroup,
              photoUrl: _avatars[widget.counterpartId],
              design: _avatarDesigns[widget.counterpartId],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (widget.isGroup)
                    const Text(
                      'Jusqu’à $maxAuthorizedMembers membres',
                      style: TextStyle(fontSize: 11, color: Colors.white70),
                    )
                  else if (widget.counterpartId != null)
                    Text(
                      _profileStatusFor(widget.counterpartId!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white70,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_messagesError != null)
            Container(
              width: double.infinity,
              color: const Color(0xFFFFF2D8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                _messagesError!,
                style: const TextStyle(color: Color(0xFF72520A), fontSize: 12),
              ),
            ),
          Expanded(
            child: Builder(
              builder: (context) {
                if (_messagesLoading) {
                  return const Center(child: CircularProgressIndicator());
                }

                final rows = _visibleMessages;
                if (rows.isEmpty) {
                  return Center(
                    child: Text(
                      _messagesError == null
                          ? 'Démarrez la conversation $appEmoji'
                          : 'Aucun historique hors connexion disponible.',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 15,
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  itemCount: rows.length + (_hasOlder ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_hasOlder && index == 0) {
                      return TextButton(
                        onPressed: _loadingOlder ? null : _loadOlder,
                        child: Text(
                          _loadingOlder
                              ? 'Chargement…'
                              : 'Charger les messages précédents',
                        ),
                      );
                    }
                    final rowIndex = index - (_hasOlder ? 1 : 0);
                    final m = rows[rowIndex];
                    final senderId = m['sender_id']?.toString() ?? '';
                    final mine = senderId == _myId;
                    final time = DateTime.tryParse(
                      m['created_at']?.toString() ?? '',
                    )?.toLocal();

                    bool showDateHeader = false;
                    if (time != null) {
                      if (rowIndex == 0) {
                        showDateHeader = true;
                      } else {
                        final prevTime = DateTime.tryParse(
                          rows[rowIndex - 1]['created_at']?.toString() ?? '',
                        )?.toLocal();
                        if (prevTime == null ||
                            prevTime.year != time.year ||
                            prevTime.month != time.month ||
                            prevTime.day != time.day) {
                          showDateHeader = true;
                        }
                      }
                    }

                    final senderName = _profiles[senderId] ?? 'Membre';
                    final senderAvatar = _avatars[senderId];
                    final senderStatus = _profileStatusFor(senderId);

                    return Column(
                      children: [
                        if (showDateHeader && time != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF24374C),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                formatDayHeader(time),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ),
                        Align(
                          alignment: mine
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 8,
                            ),
                            constraints: BoxConstraints(
                              maxWidth: widget.embedded
                                  ? 480
                                  : MediaQuery.of(context).size.width * 0.78,
                            ),
                            decoration: BoxDecoration(
                              color: mine
                                  ? const Color(0xFF48DAE0)
                                  : const Color(0xFF24374C),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.04),
                                  blurRadius: 2,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!mine) ...[
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ColombeAvatar(
                                        name: senderName,
                                        radius: 12,
                                        photoUrl: senderAvatar,
                                        design: _avatarDesigns[senderId],
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              senderName,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF62E5E8),
                                              ),
                                            ),
                                            Text(
                                              senderStatus,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 10,
                                                color: Colors.white70,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                ],
                                SelectableText(
                                  (m['body'] ?? '').toString(),
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: mine
                                        ? const Color(0xFF102838)
                                        : Colors.white,
                                  ),
                                ),
                                if (time != null) ...[
                                  const SizedBox(height: 3),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      if (m['delivery_state'] == 'pending') ...[
                                        const Icon(
                                          Icons.schedule,
                                          size: 11,
                                          color: Colors.black45,
                                        ),
                                        const SizedBox(width: 3),
                                      ],
                                      Text(
                                        DateFormat('HH:mm').format(time),
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: mine
                                              ? const Color(0xFF24485A)
                                              : Colors.white70,
                                        ),
                                      ),
                                      if (mine &&
                                          m['delivery_state'] != 'pending') ...[
                                        const SizedBox(width: 4),
                                        const Icon(
                                          Icons.check_rounded,
                                          size: 14,
                                          color: Color(0xFF087F70),
                                        ),
                                      ],
                                      if (m['delivery_state'] == 'pending')
                                        IconButton(
                                          tooltip:
                                              'Supprimer le message en attente',
                                          visualDensity: VisualDensity.compact,
                                          constraints:
                                              const BoxConstraints.tightFor(
                                                width: 26,
                                                height: 26,
                                              ),
                                          padding: EdgeInsets.zero,
                                          onPressed: () =>
                                              _discardPendingMessage(
                                                m['client_message_id']
                                                    .toString(),
                                              ),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            size: 14,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Joindre un fichier (25 Mo maximum)',
                    onPressed: _uploadingAttachment
                        ? null
                        : _pickAndUploadAttachment,
                    icon: _uploadingAttachment
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.attach_file, color: Colors.white70),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      style: const TextStyle(color: Colors.white),
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Écrire un message...',
                        prefixIcon: IconButton(
                          tooltip: 'Choisir un emoji',
                          onPressed: _pickEmoji,
                          icon: const Icon(
                            Icons.emoji_emotions_outlined,
                            color: Colors.white70,
                          ),
                        ),
                        filled: true,
                        fillColor: const Color(0xFF24374C),
                        hintStyle: const TextStyle(color: Colors.white60),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    radius: 23,
                    backgroundColor: const Color(0xFF087F70),
                    child: IconButton(
                      onPressed: _sending ? null : _send,
                      icon: _sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.send,
                              color: Colors.white,
                              size: 20,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
