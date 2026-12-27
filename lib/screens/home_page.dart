import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/colombe_avatar.dart';
import '../widgets/colombe_brand.dart';
import '../widgets/nuit.dart';
import '../widgets/school_groups.dart';
import '../services/avatar_design_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/account_service.dart';
import '../services/calendar.dart';
import '../services/call_history.dart';
import '../services/chat_prefs.dart';
import '../services/chat_service.dart';
import '../services/contact_service.dart';
import '../services/contacts_reader.dart';
import '../services/language_service.dart';
import '../services/notice_service.dart';
import '../services/phone_service.dart';
import '../services/read_status_service.dart';
import '../services/status_service.dart';
import '../utils/ui_helpers.dart';
import 'account_page.dart';
import 'ai_assistant_page.dart';
import 'calendar_page.dart';
import 'chat_page.dart';
import 'contact_pages.dart';
import 'group_pages.dart';
import 'my_code_page.dart';
import 'notices_page.dart';
import 'people_listing.dart';
import 'phone_contacts.dart';
import 'private_chat.dart';
import 'profile_page.dart';
import 'status_page.dart';
import 'themes_page.dart';

class _ChatSummary {
  final String id;
  final String kind;
  final String title;
  final String? lastBody;
  final String? lastSender;
  final DateTime? lastAt;
  final bool hasUnread;
  final int unread;
  final String? profileId;
  final String? avatarUrl;
  final String? statusText;
  final String? presenceStatus;

  const _ChatSummary({
    required this.id,
    required this.kind,
    required this.title,
    this.lastBody,
    this.lastSender,
    this.lastAt,
    this.hasUnread = false,
    this.unread = 0,
    this.profileId,
    this.avatarUrl,
    this.statusText,
    this.presenceStatus,
  });
}

enum HomeSection { all, messages, groups }

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.section = HomeSection.all,
    this.onSchool,
    this.onDashboard,
  });
  final HomeSection section;
  final VoidCallback? onSchool;
  final VoidCallback? onDashboard;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _loading = true;
  List<_ChatSummary> _groupChats = [];
  String _search = '';
  int _filter = 0;
  List<String> _today = const [];
  List<String> _allToday = const [];
  bool _expanded = false;
  bool _greetingOpen = false;
  List<StatusThread> _stories = const [];
  Map<String, DateTime> _readAt = const {};
  Map<String, DateTime> _deliveredAt = const {};
  Listing? _listing;
  List<PhoneContact> _contacts = const [];
  bool _askPhone = false;
  List<Map<String, dynamic>> _suggestions = const [];
  List<Map<String, dynamic>> _people = const [];
  List<Map<String, dynamic>> _found = const [];
  Timer? _searchDelay;
  final _searchField = TextEditingController();
  _ChatSummary? _selectedChat;
  final Set<String> _favorites = {};
  late final _prefs = ChatPrefs.of(_myId);
  String? _loadError;
  int _requestCount = 0;
  Timer? _refreshTimer;
  List<_ChatSummary> _directChats = [];
  Map<String, String> _profiles = {};
  Map<String, String> _profileAvatars = {};
  Map<String, int> _avatarDesigns = {};
  Map<String, String> _profileStatuses = {};
  Map<String, String> _profilePresence = {};
  RealtimeChannel? _messagesChannel;

  String get _myId => supabase.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _loadChats();
    unawaited(_loadToday());
    unawaited(_loadPeople(first: true));
    unawaited(_loadStories());
    unawaited(_loadContacts());
    unawaited(_loadFavorites());
    _prefs.addListener(_prefsChanged);
    _subscribeRealtime();
  }

  @override
  void dispose() {
    _searchField.dispose();
    _searchDelay?.cancel();
    _refreshTimer?.cancel();
    _prefs.removeListener(_prefsChanged);
    if (_messagesChannel != null) {
      supabase.removeChannel(_messagesChannel!);
    }
    super.dispose();
  }

  void _prefsChanged() {
    if (mounted) setState(() {});
    _countUnread();
  }

  /// Le nombre de la barre du bas : tous les messages non lus.
  void _countUnread() {
    var total = 0;
    for (final chat in [..._directChats, ..._groupChats]) {
      if (_isUnread(chat) && !_prefs.isHidden(chat.id, chat.lastAt)) {
        total += chat.unread > 0 ? chat.unread : 1;
      }
    }
    CallHistory.unreadMessages.value = total;
  }

  bool _isUnread(_ChatSummary chat) =>
      chat.hasUnread || _prefs.isUnread(chat.id);

  /// Appui long sur une discussion : la ranger comme on veut.
  Future<void> _chatMenu(_ChatSummary chat) async {
    final favorite = _favorites.contains(chat.id);
    final pinned = _prefs.isPinned(chat.id);
    final marked = _prefs.isUnread(chat.id);
    final archived = _prefs.isHidden(chat.id, chat.lastAt);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (id, icon, label) in [
              (
                'favorite',
                favorite ? Icons.star_rounded : Icons.star_outline_rounded,
                favorite ? 'Retirer des favoris' : 'Ajouter aux favoris',
              ),
              (
                'pin',
                pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                pinned ? 'Ne plus épingler' : 'Épingler en haut',
              ),
              if (!chat.hasUnread)
                (
                  'unread',
                  Icons.mark_chat_unread_outlined,
                  marked ? 'Marquer comme lu' : 'Marquer comme non lu',
                ),
              (
                'mute',
                Icons.notifications_off_outlined,
                'Couper ou remettre les notifications',
              ),
              (
                'hide',
                archived ? Icons.unarchive_outlined : Icons.archive_outlined,
                archived ? 'Désarchiver' : 'Archiver',
              ),
            ])
              ListTile(
                iconColor: Nuit.soft,
                textColor: Nuit.text,
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(context, id),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'favorite':
        await _toggleFavorite(chat.id);
      case 'pin':
        await _prefs.togglePin(chat.id);
      case 'unread':
        await _prefs.setUnread(chat.id, !marked);
      case 'mute':
        try {
          final muted = (await NoticeService.settings()).muted.contains(
            chat.id,
          );
          await NoticeService.mute(chat.id, !muted);
          if (mounted) {
            showMsg(
              context,
              muted ? 'Notifications remises.' : 'Notifications coupées.',
            );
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
      case 'hide' when archived:
        await _prefs.unhide(chat.id);
      case 'hide':
        await _prefs.hide(chat.id, chat.lastAt);
        if (!mounted) return;
        if (_selectedChat?.id == chat.id) setState(() => _selectedChat = null);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text(
                'Discussion archivée. Elle revient au prochain message.',
              ),
              duration: const Duration(seconds: 5),
              persist: false,
              action: SnackBarAction(
                label: 'Annuler',
                onPressed: () => unawaited(_prefs.unhide(chat.id)),
              ),
            ),
          );
    }
  }

  void _subscribeRealtime() {
    _messagesChannel = supabase
        .channel('home_messages_$_myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (_) {
            _refreshTimer?.cancel();
            _refreshTimer = Timer(const Duration(milliseconds: 450), () {
              if (mounted) _loadChats(silent: true);
            });
          },
        )
        .subscribe();
  }

  Future<void> _loadChats({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    unawaited(_loadRequests());

    try {
      final profileRows = await supabase
          .from('profiles')
          .select('id, display_name, avatar_url, status_text, presence_status');
      final designs = await AvatarDesignService.load();
      final profileMap = <String, String>{};
      final avatarMap = <String, String>{};
      final statusMap = <String, String>{};
      final presenceMap = <String, String>{};
      for (final p in profileRows) {
        final id = p['id']?.toString();
        final name = p['display_name']?.toString().trim();
        if (id != null) {
          if (name != null && name.isNotEmpty) profileMap[id] = name;
          final avatar = p['avatar_url']?.toString().trim();
          final status = p['status_text']?.toString().trim();
          final presence = p['presence_status']?.toString().trim();
          if (avatar != null && avatar.isNotEmpty) avatarMap[id] = avatar;
          if (status != null && status.isNotEmpty) statusMap[id] = status;
          if (presence != null && presence.isNotEmpty) {
            presenceMap[id] = presence;
          }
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
      final otherMemberIdByConv = <String, String>{};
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
            if (cid != null && uid != null) {
              otherMemberIdByConv[cid] = uid;
              if (profileMap.containsKey(uid)) {
                otherMemberNameByConv[cid] = profileMap[uid]!;
              }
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

      final groupSummaries = <_ChatSummary>[];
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
        var unread = 0;
        if (last != null && lastSender != _myId && lastAt != null) {
          final lastRead = await ReadStatusService.getLastRead(_myId, cid);
          if (lastRead == null || lastAt.toUtc().isAfter(lastRead)) {
            hasUnread = true;
            try {
              final query = supabase
                  .from('messages')
                  .count(CountOption.exact)
                  .eq('conversation_id', cid)
                  .neq('sender_id', _myId);
              unread = await (lastRead == null
                  ? query
                  : query.gt('created_at', lastRead.toIso8601String()));
            } catch (_) {
              unread = 1;
            }
          }
        }

        if (kind == 'group') {
          final title = (c['title']?.toString().trim().isNotEmpty ?? false)
              ? c['title'].toString().trim()
              : defaultGroupName;
          groupSummaries.add(
            _ChatSummary(
              id: cid,
              kind: kind,
              title: title,
              lastBody: lastBody,
              lastSender: lastSender,
              lastAt: lastAt,
              hasUnread: hasUnread,
              unread: unread,
            ),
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
              lastSender: lastSender,
              lastAt: lastAt,
              hasUnread: hasUnread,
              unread: unread,
              profileId: otherMemberIdByConv[cid],
              avatarUrl: avatarMap[otherMemberIdByConv[cid]],
              statusText: statusMap[otherMemberIdByConv[cid]],
              presenceStatus: presenceMap[otherMemberIdByConv[cid]],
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
          _avatarDesigns = designs;
          _profiles = profileMap;
          _profileAvatars = avatarMap;
          _profileStatuses = statusMap;
          _profilePresence = presenceMap;
          _groupChats = groupSummaries
            ..sort(
              (a, b) => (b.lastAt ?? DateTime(1970)).compareTo(
                a.lastAt ?? DateTime(1970),
              ),
            );
          _loadError = null;
          _directChats = directs;
          _loading = false;
        });
        _countUnread();
        unawaited(ChatService.markDelivered());
        unawaited(_loadTicks());
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError =
              'Impossible de charger les discussions. Vérifiez la connexion.';
        });
      }
    }
  }

  /// Les cours du jour et les devoirs des 7 prochains jours.
  Future<void> _loadToday() async {
    if (widget.section != HomeSection.messages) return;
    try {
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day + 1);
      final found = await Future.wait<List<Map<String, dynamic>>>([
        supabase
            .from('school_items')
            .select('title, starts_at')
            .eq('published', true)
            .eq('kind', 'timetable')
            .gte('starts_at', now.toUtc().toIso8601String())
            .lt('starts_at', midnight.toUtc().toIso8601String())
            .order('starts_at', ascending: true)
            .limit(20),
        supabase
            .from('school_items')
            .select('title, due_at')
            .eq('published', true)
            .eq('kind', 'assignment')
            .gte('due_at', now.toUtc().toIso8601String())
            .lt(
              'due_at',
              now.add(const Duration(days: 7)).toUtc().toIso8601String(),
            )
            .order('due_at', ascending: true)
            .limit(20),
        const CalendarService().taskRows().then(
          (rows) => [
            for (final entry in CalendarData({'tasks': rows}).on(now))
              if (!entry.done)
                <String, dynamic>{
                  'title': entry.title,
                  'at': entry.allDay ? null : hourOf(entry.start),
                },
          ],
        ),
      ]);
      String hour(Object? value) {
        final time = DateTime.parse(value.toString()).toLocal();
        final minutes = time.minute == 0
            ? ''
            : ' ${time.minute.toString().padLeft(2, '0')}';
        return '${time.hour} h$minutes';
      }

      if (!mounted) return;
      String day(Object? value) {
        final date = DateTime.parse(value.toString()).toLocal();
        return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';
      }

      setState(() {
        _today = [
          if (found[0].isNotEmpty)
            '📅 ${found[0].take(3).map((r) => '${r['title']} à ${hour(r['starts_at'])}').join(' · ')}',
          if (found[1].isNotEmpty)
            '📝 À rendre : ${found[1].take(3).map((r) => r['title']).join(', ')}',
          if (found[2].isNotEmpty)
            '✅ À faire : ${found[2].take(3).map((r) => r['title']).join(', ')}',
        ];
        _allToday = [
          for (final r in found[2])
            '✅ ${r['at'] == null ? '' : '${r['at']} · '}${r['title']}',
          for (final r in found[0])
            '📅 ${hour(r['starts_at'])} · ${r['title']}',
          for (final r in found[1])
            '📝 Pour le ${day(r['due_at'])} · ${r['title']}',
        ];
      });
    } catch (_) {
      // Sans école, la carte montre seulement les messages.
    }
  }

  /// Jusqu'où l'autre personne a reçu et lu, pour les coches de la liste.
  Future<void> _loadTicks() async {
    final ids = [for (final chat in _directChats) chat.id];
    if (ids.isEmpty) return;
    Future<Map<String, DateTime>> latest(String table, String column) async => {
      for (final row
          in await supabase
              .from(table)
              .select('conversation_id, user_id, $column')
              .inFilter('conversation_id', ids)
              .neq('user_id', _myId))
        if (row['user_id'] != _myId)
          row['conversation_id'].toString(): ?DateTime.tryParse(
            '${row[column]}',
          ),
    };
    try {
      final found = await Future.wait([
        latest('conversation_reads', 'last_read_at'),
        latest('conversation_deliveries', 'last_delivered_at'),
      ]);
      if (mounted) {
        setState(() {
          _readAt = found[0];
          _deliveredAt = found[1];
        });
      }
    } catch (_) {
      // Sans ces dates, une seule coche s'affiche.
    }
  }

  Future<void> _loadStories() async {
    if (widget.section == HomeSection.groups) return;
    try {
      final stories = await StatusService.load();
      if (mounted) setState(() => _stories = stories);
    } catch (_) {
      // Les discussions s'affichent sans les statuts.
    }
  }

  Future<void> _openStory(StatusThread? thread) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => thread == null
            ? const StatusPage()
            : StatusViewerPage(thread: thread),
      ),
    );
    await _loadStories();
  }

  Widget _storyPlace({
    required String label,
    required Widget avatar,
    required VoidCallback onTap,
    bool bold = false,
  }) => SizedBox(
    width: 80,
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Column(
        children: [
          const SizedBox(height: 4),
          avatar,
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: bold ? Nuit.text : Nuit.soft,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    ),
  );

  /// Les statuts des contacts, en haut des discussions.
  Widget _storyStrip() => SizedBox(
    height: 104,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      children: [
        _storyPlace(
          label: 'Mon statut',
          onTap: () => _openStory(null),
          avatar: Stack(
            clipBehavior: Clip.none,
            children: [
              ColombeAvatar(
                name: _profiles[_myId] ?? 'Moi',
                radius: 32,
                photoUrl: _profileAvatars[_myId],
                design: _avatarDesigns[_myId],
                story:
                    _stories.where((thread) => thread.mine).firstOrNull?.ring ??
                    const [],
              ),
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Nuit.aqua,
                    shape: BoxShape.circle,
                    border: Border.all(color: Nuit.ink, width: 2.5),
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    size: 14,
                    color: Nuit.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (final thread in _stories.where((thread) => !thread.mine))
          _storyPlace(
            label: thread.last.name.split(' ').first,
            bold: !thread.allSeen,
            onTap: () => _openStory(thread),
            avatar: ColombeAvatar(
              name: thread.last.name,
              radius: 32,
              photoUrl: thread.last.avatarUrl,
              design: thread.last.avatarDesign,
              story: thread.ring,
            ),
          ),
      ],
    ),
  );

  /// La liste « Personnes ». La première fois, propose de choisir sa ville.
  Future<void> _loadPeople({bool first = false}) async {
    if (widget.section == HomeSection.groups) return;
    try {
      final listing = await ContactService.myListing();
      final people = listing.visible
          ? await ContactService.near()
          : const <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _listing = listing;
        _people = people;
      });
      if (!first || listing.decided || listing.pupil) return;
      final prefs = await SharedPreferences.getInstance();
      final key = 'colombe_name_search_asked_$_myId';
      if (prefs.getBool(key) == true || !mounted) return;
      await prefs.setBool(key, true);
      await _chooseListing();
    } catch (_) {
      // Les discussions s'affichent sans cette liste.
    }
  }

  Future<void> _chooseListing() async {
    final listing = _listing;
    if (listing == null || !mounted) return;
    if (await showListingSheet(context, listing)) await _loadPeople();
  }

  /// La recherche montre aussi les personnes, pas seulement les discussions.
  void _searchChanged(String value) {
    setState(() {
      _search = value;
      _found = const [];
    });
    _searchDelay?.cancel();
    final query = value.trim();
    if (query.length < 3 || widget.section == HomeSection.groups) return;
    _searchDelay = Timer(const Duration(milliseconds: 350), () async {
      try {
        final people = await ContactService.find(query);
        if (mounted && _search.trim() == query) {
          setState(
            () => _found = [
              for (final person in people)
                if (relationOf(person) != Relation.contact) person,
            ],
          );
        }
      } catch (_) {
        // Les discussions trouvées restent affichées.
      }
    });
  }

  Widget _personTile(Map<String, dynamic> person) {
    final name = person['display_name']?.toString() ?? 'Membre';
    void write() =>
        openPrivateChat(context, userId: person['id'].toString(), name: name);
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 14, right: 10),
      minVerticalPadding: 10,
      leading: ColombeAvatar(
        name: name,
        radius: 28,
        photoUrl: person['avatar_url']?.toString(),
        design: person['avatar_design'] as int?,
      ),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
      ),
      subtitle: Text(
        person['city']?.toString() ??
            (person['username'] == null
                ? 'Sur COLOMBE'
                : '@${person['username']}'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Nuit.soft, fontSize: 15),
      ),
      trailing: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: Nuit.raised,
          foregroundColor: Nuit.text,
          minimumSize: const Size(64, 38),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        onPressed: write,
        child: const Text('Écrire'),
      ),
      onTap: write,
    );
  }

  /// Les contacts trouvés par leur numéro.
  Future<void> _loadContacts() async {
    if (widget.section == HomeSection.groups) return;
    unawaited(_loadSuggestions());
    try {
      final mine = await PhoneService.mine();
      final contacts = await PhoneService.contacts();
      if (mounted) {
        setState(() {
          _askPhone = mine == null;
          _contacts = contacts;
        });
      }
    } catch (_) {
      // Les discussions s'affichent sans les contacts.
    }
  }

  Future<void> _addMyPhone() async {
    if (await showPhoneSheet(context, mine: true) == null || !mounted) return;
    if (canReadContacts) await importPhoneContacts(context);
    await _loadContacts();
  }

  Future<void> _loadSuggestions() async {
    try {
      final found = await ContactService.suggestions();
      if (mounted) setState(() => _suggestions = found);
    } catch (_) {
      // Les discussions s'affichent sans les suggestions.
    }
  }

  Future<void> _hideSuggestion(Map<String, dynamic> person) async {
    setState(
      () => _suggestions = [
        for (final other in _suggestions)
          if (other['id'] != person['id']) other,
      ],
    );
    try {
      await ContactService.hideSuggestion(person['id'].toString());
    } catch (_) {
      // La suggestion reviendra, sans autre effet.
    }
  }

  List<Widget> _suggestionSection() => [
    if (_suggestions.isNotEmpty) ...[
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(
          'Vous connaissez peut-être',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
      ),
      SizedBox(
        height: 206,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          children: [
            for (final person in _suggestions)
              SuggestionCard(
                key: ValueKey(person['id']),
                person: person,
                onHide: () => _hideSuggestion(person),
                onWrite: () => openPrivateChat(
                  context,
                  userId: person['id'].toString(),
                  name: person['display_name'].toString(),
                ),
              ),
          ],
        ),
      ),
    ],
  ];

  Future<void> _addContact() async {
    if (await addPhoneContact(context) != null) await _loadContacts();
  }

  List<Widget> _contactSection() {
    // Ceux à qui j'écris déjà sont dans les discussions.
    final found = [
      for (final contact in _contacts)
        for (final person in contact.people)
          if (person['relation'] != 'contact') (contact, person),
    ];
    return [
      if (_askPhone)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: GlowRow(
            icon: Icons.phone_rounded,
            color: Nuit.bleu,
            title: 'Ajouter mon numéro',
            subtitle: 'Pour que vos proches vous trouvent',
            onTap: _addMyPhone,
          ),
        ),
      if (found.isNotEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 2),
          child: Text(
            'Contacts sur COLOMBE',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
        ),
      for (final (contact, person) in found.take(10))
        PhonePersonTile(contact: contact, person: person),
    ];
  }

  List<Widget> _peopleSection() {
    final listing = _listing;
    if (listing == null || listing.pupil) return const [];
    if (!listing.visible) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: GlowRow(
            icon: Icons.location_city_rounded,
            color: Nuit.orange,
            title: 'Trouver des gens de votre ville',
            subtitle: listing.byName
                ? 'On vous trouve déjà par votre nom'
                : 'Par leur nom, ou près de vous',
            onTap: _chooseListing,
          ),
        ),
      ];
    }
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 6, 2),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Personnes · ${listing.city}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              onPressed: _chooseListing,
              child: const Text('Modifier'),
            ),
          ],
        ),
      ),
      if (_people.isEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Text(
            'Vous êtes dans la liste. Les nouveaux inscrits apparaîtront ici.',
            style: TextStyle(color: Nuit.soft),
          ),
        ),
      for (final person
          in _people
              .where((p) => _suggestions.every((s) => s['id'] != p['id']))
              .take(10))
        _personTile(person),
      if (_people.length > 10)
        TextButton(
          onPressed: _createPrivateChat,
          child: const Text('Voir tout le monde'),
        ),
    ];
  }

  Future<void> _loadRequests() async {
    if (widget.section == HomeSection.groups) return;
    try {
      final count = (await ContactService.received()).length;
      if (mounted) setState(() => _requestCount = count);
    } catch (_) {
      // La liste des discussions reste utilisable.
    }
  }

  Future<void> _openRequests() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ContactRequestsPage()),
    );
    if (mounted) await _loadChats(silent: true);
  }

  Future<void> _openChat(_ChatSummary chat) async {
    if (_filter != 5) unawaited(_prefs.unhide(chat.id));
    if (_splitView && mounted) {
      setState(() => _selectedChat = chat);
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatPage(
          conversationId: chat.id,
          title: chat.title,
          isGroup: chat.kind == 'group',
          counterpartId: chat.profileId,
          initialProfiles: _profiles,
          initialAvatars: _profileAvatars,
          initialStatuses: _profileStatuses,
          initialPresence: _profilePresence,
        ),
      ),
    );
    if (mounted) {
      await _loadChats(silent: true);
    }
  }

  Future<void> _createPrivateChat() async {
    try {
      final chosen = await Navigator.push<Map<String, dynamic>>(
        context,
        MaterialPageRoute(builder: (_) => const FindPeoplePage()),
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
        final chosenId = chosen['id']?.toString();
        await _openChat(
          _ChatSummary(
            id: convId,
            kind: 'direct',
            title: name,
            profileId: chosenId,
            avatarUrl: chosen['avatar_url']?.toString(),
            statusText: chosen['status_text']?.toString(),
            presenceStatus: chosen['presence_status']?.toString(),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        showMsg(
          context,
          e.toString().contains('recipient_unavailable')
              ? 'Cette personne n’est pas disponible.'
              : 'Création impossible. Vérifiez votre connexion.',
          isError: true,
        );
      }
    }
  }

  Future<void> _createGroup() async {
    final people = await Navigator.push<List<Map<String, dynamic>>>(
      context,
      MaterialPageRoute(
        builder: (_) => const PeoplePickerPage(
          title: 'Nouveau groupe',
          multiple: true,
          empty: 'Rejoignez votre école ou commencez une discussion. Vous pourrez ensuite créer un groupe avec ces personnes.',
          load: ContactService.known,
        ),
      ),
    );
    if (people == null || people.isEmpty || !mounted) return;
    final title = await askGroupName(context);
    if (title == null) return;
    try {
      final id = await ChatService.createGroup(title, [
        for (final person in people) person['id'].toString(),
      ]);
      await _loadChats(silent: true);
      if (mounted) {
        await _openChat(_ChatSummary(id: id, kind: 'group', title: title));
      }
    } catch (error) {
      if (mounted) {
        showMsg(context, ChatService.groupError(error), isError: true);
      }
    }
  }

  Widget _buildChatTile(_ChatSummary chat, {bool isGroup = false}) {
    final profileStatus = chat.statusText?.trim() ?? '';
    final draft = _prefs.draft(chat.id).trim().replaceAll('\n', ' ');
    final unread = _isUnread(chat);
    final subtitleText = (chat.lastBody?.trim().isNotEmpty ?? false)
        ? chat.lastBody!.trim()
        : profileStatus.isNotEmpty
        ? profileStatus
        : (isGroup ? 'Ouvrir le groupe' : 'Ouvrir la conversation');

    const presence = Color(0xFF2FD37F);
    final story = _stories
        .where((t) => !t.mine && t.last.userId == chat.profileId)
        .firstOrNull;
    final mineLast =
        draft.isEmpty && chat.lastBody != null && chat.lastSender == _myId;
    bool reached(Map<String, DateTime> until) {
      final at = until[chat.id];
      return at != null && chat.lastAt != null && !chat.lastAt!.isAfter(at);
    }

    final read = mineLast && reached(_readAt);
    const kinds = {
      '📷': Icons.photo_camera_rounded,
      '🎤': Icons.mic_rounded,
      '📊': Icons.poll_rounded,
      '📎': Icons.description_rounded,
    };
    final kind = draft.isNotEmpty
        ? null
        : kinds.entries
              .where((entry) => subtitleText.startsWith(entry.key))
              .firstOrNull;
    final preview = kind == null
        ? subtitleText
        : subtitleText.substring(kind.key.length).trim();
    final sender = chat.lastSender;
    final author = draft.isNotEmpty || (chat.lastBody ?? '').trim().isEmpty
        ? ''
        : isGroup && sender != _myId && _profiles[sender] != null
        ? '${_profiles[sender]!.split(' ').first} : '
        : '';
    final selected = _splitView && _selectedChat?.id == chat.id;
    return Material(
      color: selected ? Nuit.aqua.withValues(alpha: .12) : Colors.transparent,
      child: InkWell(
        onLongPress: () => _chatMenu(chat),
        onTap: () => _openChat(chat),
        child: Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  GestureDetector(
                    onTap: story == null ? null : () => _openStory(story),
                    child: ColombeAvatar(
                      name: chat.title,
                      radius: 28,
                      group: isGroup,
                      photoUrl: chat.avatarUrl,
                      design: _avatarDesigns[chat.profileId],
                      story: story?.ring ?? const [],
                    ),
                  ),
                  if (!isGroup && chat.presenceStatus == 'available')
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: presence,
                          shape: BoxShape.circle,
                          border: Border.all(color: Nuit.ink, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 74),
                  padding: const EdgeInsets.fromLTRB(0, 10, 16, 10),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              chat.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 17,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (chat.lastAt != null)
                            Text(
                              formatChatListTime(chat.lastAt),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: unread ? Nuit.aqua : Nuit.soft,
                                fontWeight: unread ? FontWeight.w700 : null,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (mineLast)
                            Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: Icon(
                                read || reached(_deliveredAt)
                                    ? Icons.done_all_rounded
                                    : Icons.done_rounded,
                                size: 18,
                                color: read ? Nuit.aqua : Nuit.soft,
                                semanticLabel: read ? 'Lu' : 'Envoyé',
                              ),
                            ),
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  if (draft.isNotEmpty)
                                    const TextSpan(
                                      text: 'Brouillon : ',
                                      style: TextStyle(
                                        color: Color(0xFFFF9BC2),
                                      ),
                                    ),
                                  if (author.isNotEmpty) TextSpan(text: author),
                                  if (kind != null)
                                    WidgetSpan(
                                      alignment: PlaceholderAlignment.middle,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          right: 4,
                                        ),
                                        child: Icon(
                                          kind.value,
                                          size: 17,
                                          color: Nuit.soft,
                                        ),
                                      ),
                                    ),
                                  TextSpan(
                                    text: draft.isNotEmpty ? draft : preview,
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: unread
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: unread ? Colors.white : Nuit.soft,
                              ),
                            ),
                          ),
                          if (_favorites.contains(chat.id))
                            const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Icon(
                                Icons.star_rounded,
                                size: 17,
                                color: Color(0xFFFBBF24),
                              ),
                            ),
                          if (_prefs.isPinned(chat.id))
                            const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Icon(
                                Icons.push_pin_rounded,
                                size: 16,
                                color: Nuit.soft,
                              ),
                            ),
                          if (unread)
                            Container(
                              margin: const EdgeInsets.only(left: 8),
                              constraints: const BoxConstraints(
                                minWidth: 23,
                                minHeight: 23,
                              ),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Nuit.aqua,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                chat.unread > 99
                                    ? '99+'
                                    : chat.unread > 0
                                    ? '${chat.unread}'
                                    : '•',
                                semanticsLabel: 'Messages non lus',
                                style: const TextStyle(
                                  color: Nuit.ink,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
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
  }

  /// Bonjour du jour, avec le vrai nombre de discussions non lues.
  Widget _greetingCard() {
    final hour = DateTime.now().hour;
    final name = (_profiles[_myId] ?? '').split(' ').first;
    final unread = [..._directChats, ..._groupChats]
        .where(
          (chat) => _isUnread(chat) && !_prefs.isHidden(chat.id, chat.lastAt),
        )
        .length;
    final hello = '${hour < 18 ? 'Bonjour' : 'Bonsoir'} $name'.trim();
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Nuit.card,
        border: Border.all(color: Nuit.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hello,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text('Belle journée à toi.'),
          if (unread > 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '💬 $unread discussion${unread > 1 ? 's' : ''} non lue${unread > 1 ? 's' : ''}',
              ),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 170),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in _expanded ? _allToday : _today)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(line),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (_allToday.isNotEmpty)
                ActionChip(
                  label: Text(_expanded ? 'Réduire' : 'Tout voir'),
                  onPressed: () => setState(() => _expanded = !_expanded),
                ),
              if (widget.onDashboard != null)
                ActionChip(
                  label: const Text('Mon tableau de bord'),
                  onPressed: widget.onDashboard,
                ),
              if (widget.onSchool != null)
                ActionChip(
                  label: const Text('Voir mon école'),
                  onPressed: widget.onSchool,
                ),
              ActionChip(
                label: const Text('Fermer'),
                onPressed: () => setState(() => _greetingOpen = false),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _push(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
    if (mounted) await _loadChats(silent: true);
  }

  Future<void> _newDiscussion() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const GlowIcon(
                Icons.person_add_alt_1_rounded,
                color: Nuit.bleu,
                size: 40,
              ),
              title: const Text('Nouveau contact'),
              subtitle: const Text('Avec son numéro de téléphone'),
              onTap: () => Navigator.pop(context, 2),
            ),
            ListTile(
              leading: const GlowIcon(
                Icons.chat_bubble_rounded,
                color: Nuit.vert,
                size: 40,
              ),
              title: Text(translate(context, 'Nouvelle discussion')),
              subtitle: const Text('Message privé avec une personne'),
              onTap: () => Navigator.pop(context, 0),
            ),
            ListTile(
              leading: const GlowIcon(
                Icons.group_add_rounded,
                color: Nuit.violet,
                size: 40,
              ),
              title: Text(translate(context, 'Nouveau groupe')),
              onTap: () => Navigator.pop(context, 1),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    await switch (choice) {
      0 => _createPrivateChat(),
      1 => _createGroup(),
      _ => _addContact(),
    };
  }

  Future<void> _loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final values = prefs.getStringList('colombe_favorites_$_myId') ?? [];
    if (mounted) setState(() => _favorites.addAll(values));
  }

  Future<void> _toggleFavorite(String id) async {
    setState(() {
      if (!_favorites.remove(id)) _favorites.add(id);
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('colombe_favorites_$_myId', _favorites.toList());
  }

  static final _pill = OutlineInputBorder(
    borderRadius: BorderRadius.circular(30),
    borderSide: BorderSide.none,
  );

  bool get _splitView =>
      widget.section != HomeSection.all &&
      MediaQuery.sizeOf(context).width >= 1100;

  @override
  Widget build(BuildContext context) {
    if (!_splitView) return _buildList(context);
    final chat = _selectedChat;
    return Row(
      children: [
        SizedBox(width: 350, child: _buildList(context)),
        const VerticalDivider(width: 1, thickness: 1, color: Color(0x26FFFFFF)),
        Expanded(
          child: chat == null
              ? _welcomePanel()
              : ChatPage(
                  key: ValueKey(chat.id),
                  embedded: true,
                  conversationId: chat.id,
                  title: chat.title,
                  isGroup: chat.kind == 'group',
                  counterpartId: chat.profileId,
                  initialProfiles: _profiles,
                  initialAvatars: _profileAvatars,
                  initialStatuses: _profileStatuses,
                  initialPresence: _profilePresence,
                ),
        ),
      ],
    );
  }

  Widget _welcomePanel() => SizedBox.expand(
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const DoveOrb(size: 110),
              const SizedBox(height: 22),
              const Text(
                'Messagerie COLOMBE',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Sélectionnez une discussion pour échanger vos messages et vos fichiers.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 15,
                  height: 1.5,
                ),
              ),
              if (widget.section != HomeSection.groups) ...[
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: _createPrivateChat,
                  icon: const Icon(Icons.edit_rounded),
                  label: const Text('Nouvelle discussion'),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget _buildList(BuildContext context) {
    final groups = widget.section == HomeSection.groups;
    final all = widget.section == HomeSection.all;
    final source = groups
        ? _groupChats
        : ([..._directChats, ..._groupChats]..sort(
            (a, b) => (b.lastAt ?? DateTime(1970)).compareTo(
              a.lastAt ?? DateTime(1970),
            ),
          ));
    final query = _search.trim().toLowerCase();
    final found = source
        .where(
          (chat) =>
              (query.isNotEmpty ||
                  _prefs.isHidden(chat.id, chat.lastAt) == (_filter == 5)) &&
              (query.isEmpty ||
                  ('${chat.title} ${chat.lastBody ?? ''}')
                      .toLowerCase()
                      .contains(query)) &&
              (_filter == 0 ||
                  switch (_filter) {
                    1 => _isUnread(chat),
                    2 => _favorites.contains(chat.id),
                    4 => chat.kind != 'group',
                    5 => true,
                    _ => chat.kind == 'group',
                  }),
        )
        .toList();
    // Les discussions épinglées passent devant, sans changer l'ordre des autres.
    final chats = [
      ...found.where((chat) => _prefs.isPinned(chat.id)),
      ...found.where((chat) => !_prefs.isPinned(chat.id)),
    ];
    return Scaffold(
      appBar: AppBar(
        title: groups
            ? const GlowTitle('Groupes')
            : const Row(
                children: [
                  ColombeDove(size: 34),
                  SizedBox(width: 8),
                  GlowTitle('COLOMBE', size: 26),
                ],
              ),
        actions: [
          if (!groups)
            IconButton(
              tooltip: 'Calendrier',
              icon: const Icon(Icons.calendar_month_outlined),
              onPressed: () async {
                await _push(const CalendarPage());
                await _loadToday();
              },
            ),
          const NoticeBell(),
          if (!groups)
            PopupMenuButton<VoidCallback>(
              tooltip: 'Plus',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                for (final (label, action) in <(String, VoidCallback)>[
                  (
                    'Ma journée',
                    () => setState(() => _greetingOpen = !_greetingOpen),
                  ),
                  ('Nouveau groupe', _createGroup),
                  (
                    'Contacts',
                    () async {
                      await _push(const PhoneContactsPage());
                      await _loadContacts();
                    },
                  ),
                  ('Mon code', () => _push(const MyCodePage())),
                  (
                    'Appareils connectés',
                    () => _push(const DevicesPage(api: SupabaseAccountApi())),
                  ),
                  (
                    'Mon compte',
                    () =>
                        _push(AccountPage(displayName: _profiles[_myId] ?? '')),
                  ),
                  ('Thèmes', () => _push(const ThemesPage())),
                ])
                  PopupMenuItem(value: action, child: Text(label)),
              ],
            ),
          if (all)
            IconButton(
              tooltip: 'Profil utilisateur',
              icon: const Icon(Icons.person_outline),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProfilePage()),
              ),
            ),
          if (all)
            IconButton(
              tooltip: 'Déconnexion',
              icon: const Icon(Icons.logout),
              onPressed: () => supabase.auth.signOut(),
            ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!groups) ...[
            Tooltip(
              message: 'COLOMBE IA',
              child: Material(
                color: Nuit.raised,
                elevation: 4,
                borderRadius: BorderRadius.circular(15),
                child: InkWell(
                  borderRadius: BorderRadius.circular(15),
                  onTap: () => _push(const AiAssistantPage()),
                  child: SizedBox.square(
                    dimension: 46,
                    child: Center(
                      child: ShaderMask(
                        shaderCallback: Nuit.anneau.createShader,
                        child: const ColombeDove(size: 30),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          GradientAction(
            icon: groups ? Icons.group_add_rounded : Icons.add_comment_rounded,
            size: 58,
            radius: 19,
            tooltip: groups ? 'Nouveau groupe' : 'Nouvelle discussion',
            onPressed: groups ? _createGroup : _newDiscussion,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: () async {
                      unawaited(_loadPeople());
                      unawaited(_loadContacts());
                      unawaited(_loadStories());
                      await _loadChats(silent: true);
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 160),
                      children: [
                        // Toujours deux places avant la recherche : sinon le
                        // champ perd le clavier dès la première lettre.
                        if (!groups && _greetingOpen && _loadError == null)
                          _greetingCard()
                        else
                          const SizedBox.shrink(),
                        if (!groups && query.isEmpty)
                          _storyStrip()
                        else
                          const SizedBox.shrink(),
                        Padding(
                          key: const ValueKey('recherche'),
                          padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                          child: TextField(
                            controller: _searchField,
                            onChanged: _searchChanged,
                            decoration: InputDecoration(
                              hintText: groups
                                  ? translate(context, 'Rechercher')
                                  : translate(
                                      context,
                                      'Demander à COLOMBE IA ou rechercher',
                                    ),
                              prefixIcon: const Icon(Icons.search_rounded),
                              border: _pill,
                              enabledBorder: _pill,
                            ),
                          ),
                        ),
                        if (!groups && query.isNotEmpty)
                          ListTile(
                            leading: const CircleAvatar(
                              radius: 28,
                              backgroundColor: Nuit.raised,
                              child: ColombeDove(size: 32),
                            ),
                            title: const Text(
                              'Demander à COLOMBE IA',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              _search.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.north_east_rounded),
                            onTap: () => _push(
                              AiAssistantPage(question: _search.trim()),
                            ),
                          ),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              for (final i
                                  in groups
                                      ? const [0, 1, 2]
                                      : const [0, 4, 1, 3, 2]) ...[
                                ChoiceChip(
                                  label: Text(
                                    translate(
                                      context,
                                      [
                                        'Tous',
                                        'Non lus',
                                        'Favoris',
                                        'Groupes',
                                        'Privés',
                                      ][i],
                                    ),
                                  ),
                                  selected: _filter == i,
                                  backgroundColor: Colors.transparent,
                                  selectedColor: Nuit.main.withValues(
                                    alpha: .34,
                                  ),
                                  side: BorderSide(
                                    color: _filter == i
                                        ? Nuit.aqua.withValues(alpha: .45)
                                        : const Color(0x24FFFFFF),
                                  ),
                                  labelStyle: TextStyle(
                                    fontFamily: 'Figtree',
                                    fontSize: 14.5,
                                    color: _filter == i
                                        ? const Color(0xFFD6E3FF)
                                        : Nuit.soft,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  onSelected: (_) =>
                                      setState(() => _filter = i),
                                ),
                                const SizedBox(width: 8),
                              ],
                              if (!groups)
                                IconButton(
                                  tooltip: 'Nouveau groupe',
                                  style: IconButton.styleFrom(
                                    side: const BorderSide(
                                      color: Color(0x24FFFFFF),
                                    ),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _createGroup,
                                  icon: const Icon(
                                    Icons.add_rounded,
                                    size: 20,
                                    color: Nuit.soft,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_loadError != null)
                          ListTile(
                            leading: const Icon(Icons.cloud_off_outlined),
                            title: Text(_loadError!),
                            trailing: IconButton(
                              tooltip: 'Réessayer',
                              onPressed: () => _loadChats(),
                              icon: const Icon(Icons.refresh),
                            ),
                          ),
                        if (query.isEmpty &&
                            (_filter == 5 ||
                                (_filter == 0 &&
                                    source.any(
                                      (c) => _prefs.isHidden(c.id, c.lastAt),
                                    ))))
                          ListTile(
                            contentPadding: const EdgeInsets.only(
                              left: 30,
                              right: 16,
                            ),
                            horizontalTitleGap: 29,
                            leading: Icon(
                              _filter == 5
                                  ? Icons.arrow_back_rounded
                                  : Icons.archive_outlined,
                              color: Nuit.soft,
                            ),
                            title: Text(
                              _filter == 5
                                  ? 'Retour aux discussions'
                                  : 'Archivées',
                              style: const TextStyle(
                                color: Nuit.soft,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onTap: () =>
                                setState(() => _filter = _filter == 5 ? 0 : 5),
                          ),
                        if (_requestCount > 0)
                          ListTile(
                            leading: const Icon(
                              Icons.person_add_alt_1_outlined,
                            ),
                            title: Text(
                              _requestCount == 1
                                  ? '1 demande de discussion'
                                  : '$_requestCount demandes de discussion',
                            ),
                            subtitle: const Text('Accepter ou refuser'),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: _openRequests,
                          ),
                        if ((groups || _filter == 3) && query.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: GlowRow(
                              icon: Icons.group_add_rounded,
                              color: Nuit.cyan,
                              title: 'Nouveau groupe',
                              subtitle: 'Choisis des personnes, puis un nom',
                              onTap: _createGroup,
                            ),
                          ),
                        if (!groups &&
                            query.isEmpty &&
                            (_filter == 4 ||
                                (_filter == 0 && _directChats.isEmpty)))
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: GlowRow(
                              icon: Icons.person_add_alt_1_rounded,
                              color: Nuit.vert,
                              title: 'Écrire en privé',
                              subtitle:
                                  'Trouver une personne ou inviter un ami',
                              onTap: _createPrivateChat,
                            ),
                          ),
                        if (chats.isEmpty &&
                            _found.isEmpty &&
                            _loadError == null)
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              children: [
                                const GlowIcon(
                                  Icons.chat_bubble_rounded,
                                  color: Nuit.violet,
                                  size: 68,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  query.isNotEmpty || _filter != 0
                                      ? 'Aucune discussion ne correspond.'
                                      : groups
                                      ? 'Aucun groupe pour le moment.'
                                      : 'Démarrez une discussion avec le bouton en bas à droite.',
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        for (final chat in chats)
                          _buildChatTile(chat, isGroup: chat.kind == 'group'),
                        if (!groups && query.isNotEmpty) ...[
                          if (_listing case final listing?
                              when !listing.byName && !listing.pupil)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: GlowRow(
                                icon: Icons.person_search_rounded,
                                color: Nuit.bleu,
                                title: 'Chercher des personnes par leur nom',
                                subtitle: 'Activer la recherche',
                                onTap: _chooseListing,
                              ),
                            ),
                          if (_found.isNotEmpty)
                            const Padding(
                              padding: EdgeInsets.fromLTRB(16, 16, 16, 2),
                              child: Text(
                                'Personnes',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          for (final person in _found) _personTile(person),
                        ],
                        if (!groups &&
                            query.isEmpty &&
                            (_filter == 0 || _filter == 4)) ...[
                          ..._contactSection(),
                          ..._suggestionSection(),
                          ..._peopleSection(),
                        ],
                        if (groups && query.isEmpty && _filter == 0)
                          const SchoolGroups(),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
