import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/read_status_service.dart';
import '../utils/ui_helpers.dart';
import 'chat_page.dart';
import 'profile_page.dart';

class _ChatSummary {
  final String id;
  final String kind;
  final String title;
  final String? lastBody;
  final DateTime? lastAt;
  final bool hasUnread;

  const _ChatSummary({
    required this.id,
    required this.kind,
    required this.title,
    this.lastBody,
    this.lastAt,
    this.hasUnread = false,
  });
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _loading = true;
  _ChatSummary? _groupChat;
  List<_ChatSummary> _directChats = [];
  Map<String, String> _profiles = {};
  RealtimeChannel? _messagesChannel;

  String get _myId => supabase.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _loadChats();
    _subscribeRealtime();
  }

  @override
  void dispose() {
    if (_messagesChannel != null) {
      supabase.removeChannel(_messagesChannel!);
    }
    super.dispose();
  }

  void _subscribeRealtime() {
    _messagesChannel = supabase
        .channel('home_messages_$_myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (_) {
            if (mounted) _loadChats(silent: true);
          },
        )
        .subscribe();
  }

  Future<void> _loadChats({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);

    try {
      final profileRows = await supabase
          .from('profiles')
          .select('id, display_name');
      final profileMap = <String, String>{};
      for (final p in profileRows) {
        final id = p['id']?.toString();
        final name = p['display_name']?.toString().trim();
        if (id != null && name != null && name.isNotEmpty) {
          profileMap[id] = name;
        }
      }

      final memberRows = await supabase
          .from('conversation_members')
          .select('conversation_id, conversations(id, kind, title, created_at)')
          .eq('user_id', _myId);

      final rawConvs = <Map<String, dynamic>>[];
      for (final row in memberRows) {
        final c = row['conversations'];
        if (c != null) {
          rawConvs.add(Map<String, dynamic>.from(c as Map));
        }
      }

      final convIds = rawConvs
          .map((c) => c['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toList();

      final otherMemberNameByConv = <String, String>{};
      if (convIds.isNotEmpty) {
        try {
          final coMembers = await supabase
              .from('conversation_members')
              .select('conversation_id, user_id')
              .inFilter('conversation_id', convIds)
              .neq('user_id', _myId);

          for (final cm in coMembers) {
            final cid = cm['conversation_id']?.toString();
            final uid = cm['user_id']?.toString();
            if (cid != null && uid != null && profileMap.containsKey(uid)) {
              otherMemberNameByConv[cid] = profileMap[uid]!;
            }
          }
        } catch (_) {
          // Si RLS limite la lecture, on conserve le titre existant
        }
      }

      final latestByConv = <String, Map<String, dynamic>>{};
      if (convIds.isNotEmpty) {
        try {
          // A single global limit can omit quiet conversations when another
          // conversation is very active. Fetch one latest row per conversation
          // in small concurrent batches instead.
          for (var start = 0; start < convIds.length; start += 20) {
            final batch = convIds.skip(start).take(20);
            final latestRows = await Future.wait(
              batch.map(
                (conversationId) => supabase
                    .from('messages')
                    .select('conversation_id, sender_id, body, created_at')
                    .eq('conversation_id', conversationId)
                    .order('created_at', ascending: false)
                    .limit(1),
              ),
            );

            for (final rows in latestRows) {
              if (rows.isNotEmpty) {
                final msg = Map<String, dynamic>.from(rows.first as Map);
                final cid = msg['conversation_id']?.toString();
                if (cid != null) latestByConv[cid] = msg;
              }
            }
          }
        } catch (_) {
          // Pas bloquant pour l'affichage de la liste
        }
      }

      _ChatSummary? groupSummary;
      final directs = <_ChatSummary>[];

      for (final c in rawConvs) {
        final cid = c['id'].toString();
        final kind = (c['kind'] ?? 'direct').toString();
        final last = latestByConv[cid];
        final lastAt = DateTime.tryParse(
          last?['created_at']?.toString() ?? c['created_at']?.toString() ?? '',
        );
        final lastSender = last?['sender_id']?.toString();
        final lastBody = last?['body']?.toString();

        bool hasUnread = false;
        if (last != null && lastSender != _myId && lastAt != null) {
          final lastRead = await ReadStatusService.getLastRead(_myId, cid);
          if (lastRead == null || lastAt.toUtc().isAfter(lastRead)) {
            hasUnread = true;
          }
        }

        if (kind == 'group') {
          final title = (c['title']?.toString().trim().isNotEmpty ?? false)
              ? c['title'].toString().trim()
              : defaultGroupName;
          groupSummary = _ChatSummary(
            id: cid,
            kind: kind,
            title: title,
            lastBody: lastBody,
            lastAt: lastAt,
            hasUnread: hasUnread,
          );
        } else {
          final resolvedTitle =
              otherMemberNameByConv[cid] ??
              ((c['title']?.toString().trim().isNotEmpty ?? false)
                  ? c['title'].toString().trim()
                  : 'Discussion privée');
          directs.add(
            _ChatSummary(
              id: cid,
              kind: kind,
              title: resolvedTitle,
              lastBody: lastBody,
              lastAt: lastAt,
              hasUnread: hasUnread,
            ),
          );
        }
      }

      directs.sort((a, b) {
        if (a.lastAt == null && b.lastAt == null) {
          return a.title.compareTo(b.title);
        }
        if (a.lastAt == null) return 1;
        if (b.lastAt == null) return -1;
        return b.lastAt!.compareTo(a.lastAt!);
      });

      if (mounted) {
        setState(() {
          _profiles = profileMap;
          _groupChat = groupSummary;
          _directChats = directs;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _openChat(_ChatSummary chat) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatPage(
          conversationId: chat.id,
          title: chat.title,
          isGroup: chat.kind == 'group',
          initialProfiles: _profiles,
        ),
      ),
    );
    if (mounted) {
      await _loadChats(silent: true);
    }
  }

  Future<void> _openGroupFallback() async {
    if (_groupChat != null) {
      await _openChat(_groupChat!);
      return;
    }
    try {
      final row = await supabase
          .from('conversations')
          .select('id, title')
          .eq('kind', 'group')
          .limit(1)
          .single();
      if (!mounted) return;
      final title = (row['title']?.toString().trim().isNotEmpty ?? false)
          ? row['title'].toString().trim()
          : defaultGroupName;
      await _openChat(
        _ChatSummary(id: row['id'].toString(), kind: 'group', title: title),
      );
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Le $defaultGroupName doit être initialisé sur le serveur.',
          isError: true,
        );
      }
    }
  }

  Future<void> _createPrivateChat() async {
    try {
      final users = await supabase
          .from('profiles')
          .select('id, display_name')
          .neq('id', _myId)
          .order('display_name');

      if (!mounted) return;
      if (users.isEmpty) {
        showMsg(context, 'Aucun autre membre disponible pour le moment.');
        return;
      }

      final chosen = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  'Nouvelle discussion privée',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
              const Divider(height: 1),
              ...users.map((u) {
                final name =
                    (u['display_name']?.toString().trim().isNotEmpty ?? false)
                    ? u['display_name'].toString().trim()
                    : 'Membre';
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF087F70),
                    child: Text(
                      initialsFor(name),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  title: Text(name),
                  onTap: () =>
                      Navigator.pop(context, Map<String, dynamic>.from(u)),
                );
              }),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );

      if (chosen == null) return;

      final result = await supabase.rpc(
        'create_direct_conversation',
        params: {'other_user_id': chosen['id']},
      );
      final convId = result.toString();
      final name = (chosen['display_name'] ?? 'Discussion').toString();

      await _loadChats(silent: true);
      if (mounted) {
        await _openChat(_ChatSummary(id: convId, kind: 'direct', title: name));
      }
    } catch (e) {
      if (mounted) {
        showMsg(context, 'Création impossible : $e', isError: true);
      }
    }
  }

  Widget _buildChatTile(_ChatSummary chat, {bool isGroup = false}) {
    final subtitleText = (chat.lastBody?.trim().isNotEmpty ?? false)
        ? chat.lastBody!.trim()
        : (isGroup
              ? 'Groupe privé · jusqu’à $maxAuthorizedMembers membres'
              : 'Ouvrir la conversation');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: CircleAvatar(
        radius: 24,
        backgroundColor: isGroup
            ? const Color(0xFF075E54)
            : const Color(0xFF087F70),
        child: isGroup
            ? const Text(appEmoji, style: TextStyle(fontSize: 22))
            : Text(
                initialsFor(chat.title),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
      ),
      title: Text(
        chat.title,
        style: TextStyle(
          fontWeight: chat.hasUnread ? FontWeight.bold : FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitleText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: chat.hasUnread ? FontWeight.w600 : FontWeight.normal,
          color: chat.hasUnread ? Colors.black87 : Colors.black54,
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (chat.lastAt != null)
            Text(
              formatChatListTime(chat.lastAt),
              style: TextStyle(
                fontSize: 11,
                fontWeight: chat.hasUnread
                    ? FontWeight.bold
                    : FontWeight.normal,
                color: chat.hasUnread
                    ? const Color(0xFF087F70)
                    : Colors.black54,
              ),
            ),
          if (chat.hasUnread) ...[
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF087F70),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Nouveau',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ],
      ),
      onTap: () => isGroup ? _openGroupFallback() : _openChat(chat),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groupItem =
        _groupChat ??
        const _ChatSummary(id: '', kind: 'group', title: defaultGroupName);

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Text('$appEmoji ', style: TextStyle(fontSize: 24)),
            Text(appName, style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Profil utilisateur',
            icon: const Icon(Icons.person_outline),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProfilePage()),
              );
              if (mounted) _loadChats(silent: true);
            },
          ),
          IconButton(
            tooltip: 'Déconnexion',
            icon: const Icon(Icons.logout),
            onPressed: () => supabase.auth.signOut(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: const Color(0xFF087F70),
        foregroundColor: Colors.white,
        tooltip: 'Nouvelle discussion',
        onPressed: _createPrivateChat,
        child: const Icon(Icons.message),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => _loadChats(),
              child: ListView(
                children: [
                  _buildChatTile(groupItem, isGroup: true),
                  const Divider(height: 1),
                  if (_directChats.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Text(
                        'Aucune discussion privée pour le moment.\nTouchez le bouton en bas à droite pour démarrer.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.black54),
                      ),
                    ),
                  ..._directChats.map((c) => _buildChatTile(c)),
                ],
              ),
            ),
    );
  }
}
