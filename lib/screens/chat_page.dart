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
  Map<String, String> _statuses = {};
  Map<String, String> _presence = {};
  List<Map<String, dynamic>> _messages = [];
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
        .order('created_at', ascending: true)
        .listen(
          (rows) {
            final messages = _deduplicateAndSort(rows);
            if (!mounted) return;
            setState(() {
              _messages = messages;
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
    ..._messages,
    ..._pendingMessages.map((message) => message.toMessageRow()),
  ]);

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
      backgroundColor: const Color(0xFFEFEAE2),
      appBar: AppBar(
        titleSpacing: 0,
        actions: [
          IconButton(
            tooltip: 'Fichiers partagés',
            icon: const Icon(Icons.folder_open_outlined),
            onPressed: _showConversationFiles,
          ),
        ],
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: const Color(0xFF087F70),
              backgroundImage: !widget.isGroup &&
                      widget.counterpartId != null &&
                      _avatars[widget.counterpartId] != null
                  ? NetworkImage(_avatars[widget.counterpartId]!)
                  : null,
              child: widget.isGroup
                  ? const Text(appEmoji, style: TextStyle(fontSize: 18))
                  : widget.counterpartId == null ||
                          _avatars[widget.counterpartId] == null
                      ? Text(
                          initialsFor(widget.title),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        )
                      : null,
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
                      style: const TextStyle(fontSize: 11, color: Colors.white70),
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
                        color: Colors.black54,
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
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final m = rows[index];
                    final senderId = m['sender_id']?.toString() ?? '';
                    final mine = senderId == _myId;
                    final time = DateTime.tryParse(
                      m['created_at']?.toString() ?? '',
                    )?.toLocal();

                    bool showDateHeader = false;
                    if (time != null) {
                      if (index == 0) {
                        showDateHeader = true;
                      } else {
                        final prevTime = DateTime.tryParse(
                          rows[index - 1]['created_at']?.toString() ?? '',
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
                                color: Colors.white.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                formatDayHeader(time),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black54,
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
                              maxWidth:
                                  MediaQuery.of(context).size.width * 0.78,
                            ),
                            decoration: BoxDecoration(
                              color: mine
                                  ? const Color(0xFFD9FDD3)
                                  : Colors.white,
                              borderRadius: BorderRadius.only(
                                topLeft: const Radius.circular(14),
                                topRight: const Radius.circular(14),
                                bottomLeft: Radius.circular(mine ? 14 : 4),
                                bottomRight: Radius.circular(mine ? 4 : 14),
                              ),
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
                                      CircleAvatar(
                                        radius: 11,
                                        backgroundColor: const Color(0xFF087F70),
                                        backgroundImage: senderAvatar == null
                                            ? null
                                            : NetworkImage(senderAvatar),
                                        child: senderAvatar == null
                                            ? Text(
                                                initialsFor(senderName),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 8,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              )
                                            : null,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              senderName,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF075E54),
                                              ),
                                            ),
                                            Text(
                                              senderStatus,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 10,
                                                color: Colors.black54,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                ],
                                Text(
                                  (m['body'] ?? '').toString(),
                                  style: const TextStyle(fontSize: 15),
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
                                        style: const TextStyle(
                                          fontSize: 10,
                                          color: Colors.black54,
                                        ),
                                      ),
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
                        : const Icon(Icons.attach_file),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Écrire un message...',
                        filled: true,
                        fillColor: Colors.white,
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
