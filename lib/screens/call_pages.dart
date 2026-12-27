import 'dart:async';
import 'dart:math';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/nuit.dart';
import '../utils/ui_helpers.dart';
import '../services/screen_share.dart';
import '../services/call_history.dart';
import '../services/ring_service.dart';
import 'group_call_page.dart';

class CallContact {
  final String conversationId;
  final String userId;
  final String title;
  final bool isGroup;
  final List<String> memberIds;
  final Map<String, String> memberNames;

  const CallContact({
    required this.conversationId,
    required this.userId,
    required this.title,
    this.isGroup = false,
    this.memberIds = const [],
    this.memberNames = const {},
  });
}

/// Une ligne du journal : qui, quand, et si l'appel a été pris.
class CallRow extends StatelessWidget {
  const CallRow(this.call, {super.key, this.times = 1, required this.onCall});
  final CallEntry call;
  final int times;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final missed = !call.mine && call.status == 'missed';
    final color = missed ? const Color(0xFFFF8A8A) : Nuit.soft;
    final word = call.mine
        ? (call.status == 'answered' ? 'Appel passé' : 'Sans réponse')
        : switch (call.status) {
            'missed' => 'Appel manqué',
            'refused' => 'Appel refusé',
            _ => 'Appel reçu',
          };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: ColombeAvatar(name: call.title, radius: 24, group: call.group),
      title: Text(
        times > 1 ? '${call.title} ($times)' : call.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: missed ? color : Nuit.text,
        ),
      ),
      subtitle: Row(
        children: [
          Icon(
            missed
                ? Icons.call_missed_rounded
                : call.mine
                ? Icons.call_made_rounded
                : Icons.call_received_rounded,
            size: 16,
            color: missed ? color : Nuit.vert,
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              '$word · ${formatChatListTime(call.at)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Nuit.soft, fontSize: 13),
            ),
          ),
        ],
      ),
      trailing: IconButton(
        tooltip: 'Rappeler',
        onPressed: onCall,
        icon: Icon(
          call.video ? Icons.videocam_rounded : Icons.call_rounded,
          color: Nuit.aqua,
        ),
      ),
      onTap: onCall,
    );
  }
}

class CallLauncherPage extends StatefulWidget {
  final bool startWithScreenShare;

  const CallLauncherPage({super.key, this.startWithScreenShare = false});

  @override
  State<CallLauncherPage> createState() => _CallLauncherPageState();
}

class _CallLauncherPageState extends State<CallLauncherPage> {
  late Future<List<CallContact>> _contacts;

  @override
  void initState() {
    super.initState();
    _contacts = _loadContacts();
    if (!widget.startWithScreenShare) {
      unawaited(CallHistory.load().then((_) => CallHistory.seen()));
    }
  }

  Future<List<CallContact>> _loadContacts() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return const [];
    final directMemberships = await supabase
        .from('conversation_members')
        .select('conversation_id, conversations!inner(id, kind, title)')
        .eq('user_id', userId)
        .eq('conversations.kind', 'direct');
    final groupMemberships = await supabase
        .from('conversation_members')
        .select('conversation_id, conversations!inner(id, kind, title)')
        .eq('user_id', userId)
        .eq('conversations.kind', 'group');

    final conversationIds = directMemberships
        .map((row) => row['conversation_id'].toString())
        .toList(growable: false);
    final otherMembers = conversationIds.isEmpty
        ? <dynamic>[]
        : await supabase
              .from('conversation_members')
              .select('conversation_id, user_id')
              .inFilter('conversation_id', conversationIds)
              .neq('user_id', userId);
    final profiles = await supabase.from('profiles').select('id, display_name');
    final names = <String, String>{
      for (final row in profiles)
        row['id'].toString():
            row['display_name']?.toString().trim() ?? 'Membre',
    };
    final contacts = <CallContact>[];
    for (final row in otherMembers) {
      final otherId = row['user_id']?.toString();
      final conversationId = row['conversation_id']?.toString();
      if (otherId == null || conversationId == null) continue;
      final membership = directMemberships
          .where((row) => row['conversation_id'].toString() == conversationId)
          .firstOrNull;
      if (membership == null) continue;
      final conv = membership['conversations'];
      final rawTitle = conv is Map ? conv['title']?.toString().trim() : null;
      contacts.add(
        CallContact(
          conversationId: conversationId,
          userId: otherId,
          title: names[otherId]?.isNotEmpty == true
              ? names[otherId]!
              : (rawTitle?.isNotEmpty == true ? rawTitle! : 'Membre COLOMBE'),
        ),
      );
    }
    final groupIds = groupMemberships
        .map((row) => row['conversation_id'].toString())
        .toList(growable: false);
    final groupMembers = groupIds.isEmpty
        ? <dynamic>[]
        : await supabase
              .from('conversation_members')
              .select('conversation_id, user_id')
              .inFilter('conversation_id', groupIds)
              .neq('user_id', userId);
    for (final group in groupMemberships) {
      final conversationId = group['conversation_id'].toString();
      final rawConversation = group['conversations'];
      final rawTitle = rawConversation is Map
          ? rawConversation['title']?.toString().trim()
          : null;
      final memberIds = groupMembers
          .where((row) => row['conversation_id'].toString() == conversationId)
          .map((row) => row['user_id'].toString())
          .toList(growable: false);
      contacts.add(
        CallContact(
          conversationId: conversationId,
          userId: '',
          title: rawTitle?.isNotEmpty == true ? rawTitle! : 'Groupe COLOMBE',
          isGroup: true,
          memberIds: memberIds,
          memberNames: {
            for (final memberId in memberIds)
              memberId: names[memberId] ?? 'Membre',
          },
        ),
      );
    }
    contacts.sort((a, b) => a.title.compareTo(b.title));
    return contacts;
  }

  Future<void> _call(CallContact contact, {bool audio = false}) async {
    if (contact.isGroup) {
      return startGroupCall(
        context,
        conversationId: contact.conversationId,
        title: contact.title,
        members: {
          for (final id in contact.memberIds)
            id: contact.memberNames[id] ?? 'Membre',
        },
        audio: audio,
        screenShare: widget.startWithScreenShare,
      );
    }
    final callId = _newCallId();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CallSessionPage(
          conversationId: contact.conversationId,
          conversationTitle: contact.title,
          callId: callId,
          outgoing: true,
          targetUserId: contact.userId,
          audioOnly: audio,
          startWithScreenShare: widget.startWithScreenShare,
        ),
      ),
    );
  }

  /// Comme une salle de réunion : on choisit les personnes, tout le monde sonne.
  Future<void> _meeting() async {
    final contacts = await _contacts.catchError((_) => const <CallContact>[]);
    if (!mounted) return;
    final people = {
      for (final contact in contacts)
        if (!contact.isGroup) contact.userId: contact.title,
    };
    if (people.isEmpty) {
      return showMsg(
        context,
        'Commence d’abord une discussion avec quelqu’un.',
      );
    }
    final chosen = await showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => GroupCallPicker(
        members: people,
        audio: false,
        title: 'Nouvelle réunion',
        action: 'Commencer la réunion',
        everyone: false,
      ),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    if (chosen.length == 1) {
      return _call(contacts.firstWhere((c) => c.userId == chosen.single));
    }
    var room = contacts
        .where(
          (c) =>
              c.isGroup &&
              c.memberIds.length == chosen.length &&
              c.memberIds.toSet().containsAll(chosen),
        )
        .map((c) => (id: c.conversationId, title: c.title))
        .firstOrNull;
    if (room == null) {
      final names = [for (final id in chosen) people[id]!.split(' ').first];
      var title = 'Réunion · ${names.join(', ')}';
      if (title.length > 60) title = title.substring(0, 60).trim();
      try {
        final id = await supabase.rpc(
          'colombe_create_group',
          params: {'p_title': title, 'p_members': chosen},
        );
        room = (id: id.toString(), title: title);
      } catch (_) {
        if (mounted) {
          showMsg(context, 'La réunion n’a pas pu commencer.', isError: true);
        }
        return;
      }
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => GroupCallSessionPage(
          conversationId: room!.id,
          conversationTitle: room.title,
          callId: _newCallId(),
          outgoing: true,
          targetUserIds: chosen,
        ),
      ),
    );
    _refresh();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _contacts = _loadContacts());
    unawaited(CallHistory.load());
  }

  /// Choisir une personne ou un groupe, puis appeler.
  Future<void> _pick({required bool audio}) async {
    final contacts = await _contacts.catchError((_) => const <CallContact>[]);
    if (!mounted) return;
    if (contacts.isEmpty) {
      return showMsg(
        context,
        'Commence d’abord une discussion avec quelqu’un.',
      );
    }
    final contact = await showModalBottomSheet<CallContact>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: GlowTitle(audio ? 'Appel audio' : 'Appel vidéo'),
              ),
              for (final contact in contacts)
                ListTile(
                  leading: ColombeAvatar(
                    name: contact.title,
                    radius: 21,
                    group: contact.isGroup,
                  ),
                  title: Text(contact.title),
                  onTap: () => Navigator.pop(context, contact),
                ),
            ],
          ),
        ),
      ),
    );
    if (contact == null || !mounted) return;
    await _call(contact, audio: audio);
    _refresh();
  }

  /// Rappeler depuis le journal.
  Future<void> _again(CallEntry entry) async {
    final contacts = await _contacts.catchError((_) => const <CallContact>[]);
    final contact = contacts
        .where((c) => c.conversationId == entry.conversation)
        .firstOrNull;
    if (!mounted) return;
    if (contact == null) {
      return showMsg(context, 'Cette discussion n’existe plus.');
    }
    await _call(contact, audio: !entry.video);
    _refresh();
  }

  bool _missedOnly = false;

  Widget _actions() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (icon, label, gradient, action) in [
        (Icons.videocam_rounded, 'Nouvelle réunion', true, _meeting),
        (Icons.call_rounded, 'Appel audio', false, () => _pick(audio: true)),
        (
          Icons.video_call_rounded,
          'Appel vidéo',
          false,
          () => _pick(audio: false),
        ),
        (
          Icons.screen_share_rounded,
          'Partager l’écran',
          false,
          () => Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  const CallLauncherPage(startWithScreenShare: true),
            ),
          ),
        ),
      ])
        Expanded(
          child: Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: action,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(21),
                        gradient: gradient ? Nuit.bulle : null,
                        color: gradient ? null : Nuit.raised,
                        border: gradient ? null : Border.all(color: Nuit.line),
                      ),
                      child: Icon(
                        icon,
                        size: 29,
                        color: gradient ? Colors.white : Nuit.aqua,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _journal() => ValueListenableBuilder<List<CallEntry>?>(
    valueListenable: CallHistory.entries,
    builder: (context, all, _) {
      final calls = [
        for (final call in all ?? const <CallEntry>[])
          if (!_missedOnly || (!call.mine && call.status == 'missed')) call,
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: GlowTitle('Récents', size: 19)),
              for (final (label, missed) in const [
                ('Tous', false),
                ('Manqués', true),
              ])
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _missedOnly == missed,
                    onSelected: (_) => setState(() => _missedOnly = missed),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (all == null)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (calls.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                _missedOnly
                    ? 'Aucun appel manqué.'
                    : 'Tes appels reçus, passés et manqués seront ici.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Nuit.soft),
              ),
            )
          else
            for (final row in CallHistory.grouped(calls).take(30))
              CallRow(
                row.call,
                times: row.times,
                onCall: () => unawaited(_again(row.call)),
              ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: GlowTitle(
        widget.startWithScreenShare ? 'Partager mon écran' : 'Appels',
        size: 26,
      ),
    ),
    body: RefreshIndicator(
      onRefresh: () async {
        _refresh();
        await CallHistory.seen();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          if (widget.startWithScreenShare)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Choisis une personne ou un groupe. Le partage d’écran sera proposé une fois l’appel lancé.',
              ),
            )
          else ...[
            _actions(),
            const Padding(
              padding: EdgeInsets.only(top: 6, bottom: 18),
              child: Text(
                'Une réunion réunit jusqu’à 4 personnes, toi compris.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Nuit.soft),
              ),
            ),
            _journal(),
            const SizedBox(height: 22),
          ],
          FutureBuilder<List<CallContact>>(
            future: _contacts,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const _CallMessage(
                  'Impossible de charger vos discussions.',
                );
              }
              final contacts = snapshot.data ?? const <CallContact>[];
              final groups = contacts.where((c) => c.isGroup).toList();
              final people = contacts.where((c) => !c.isGroup).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (groups.isNotEmpty) ...[
                    const GlowTitle('Mes groupes', size: 19),
                    const SizedBox(height: 6),
                    for (final group in groups) _row(group),
                    const SizedBox(height: 18),
                  ],
                  const GlowTitle('Appels privés', size: 19),
                  const SizedBox(height: 6),
                  for (final person in people) _row(person),
                  if (people.isEmpty)
                    const GlowRow(
                      icon: Icons.chat_bubble_rounded,
                      color: Nuit.violet,
                      title: 'Personne à appeler pour le moment',
                      subtitle: 'Commence d’abord une discussion',
                    ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );

  Widget _row(CallContact contact) {
    final color = contact.isGroup ? Nuit.orange : Nuit.of(contact.title);
    return GlowCard(
      color: color,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: ColombeAvatar(
          name: contact.title,
          radius: 22,
          group: contact.isGroup,
        ),
        title: Text(
          contact.title,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: contact.isGroup
            ? Text(
                '${contact.memberIds.length + 1} membre${contact.memberIds.isEmpty ? '' : 's'}',
              )
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!widget.startWithScreenShare)
              RoundAction(
                tooltip: 'Appel audio avec ${contact.title}',
                icon: Icons.call_rounded,
                color: Nuit.vert,
                size: 42,
                onPressed: () => _call(contact, audio: true),
              ),
            const SizedBox(width: 8),
            RoundAction(
              tooltip: 'Appel vidéo avec ${contact.title}',
              icon: widget.startWithScreenShare
                  ? Icons.screen_share_rounded
                  : Icons.videocam_rounded,
              color: Nuit.violet,
              size: 42,
              onPressed: () => _call(contact),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lance un appel de groupe. À 4 personnes ou moins, tout le monde est invité
/// d'un coup ; au-delà, on choisit trois personnes.
Future<void> startGroupCall(
  BuildContext context, {
  required String conversationId,
  required String title,
  required Map<String, String> members,
  bool audio = false,
  bool screenShare = false,
}) async {
  if (members.isEmpty) {
    showMsg(context, 'Ajoute d’abord des personnes à ce groupe.');
    return;
  }
  final chosen = await showModalBottomSheet<List<String>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => GroupCallPicker(members: members, audio: audio),
  );
  if (chosen == null || chosen.isEmpty || !context.mounted) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => GroupCallSessionPage(
        conversationId: conversationId,
        conversationTitle: title,
        callId: _newCallId(),
        outgoing: true,
        targetUserIds: chosen,
        startWithScreenShare: screenShare,
        audioOnly: audio,
      ),
    ),
  );
}

class GroupCallPicker extends StatefulWidget {
  const GroupCallPicker({
    super.key,
    required this.members,
    required this.audio,
    this.title,
    this.action = 'Appeler',
    this.everyone = true,
  });
  final Map<String, String> members;
  final bool audio;
  final String? title;
  final String action;

  /// Tout le monde est choisi d'avance dans un petit groupe.
  final bool everyone;

  @override
  State<GroupCallPicker> createState() => _GroupCallPickerState();
}

class _GroupCallPickerState extends State<GroupCallPicker> {
  late final _chosen = <String>{
    if (widget.everyone && widget.members.length <= 3) ...widget.members.keys,
  };

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlowTitle(
            widget.title ??
                (widget.audio ? 'Appel de groupe' : 'Appel vidéo de groupe'),
          ),
          const SizedBox(height: 4),
          Text(
            '${_chosen.length} sur 3 invités au maximum',
            style: const TextStyle(color: Nuit.soft),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .5,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final MapEntry(key: id, value: name)
                    in widget.members.entries)
                  CheckboxListTile(
                    value: _chosen.contains(id),
                    secondary: ColombeAvatar(name: name, radius: 19),
                    title: Text(name),
                    onChanged: !_chosen.contains(id) && _chosen.length >= 3
                        ? null
                        : (on) => setState(
                            () => on == true
                                ? _chosen.add(id)
                                : _chosen.remove(id),
                          ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          EnvolButton(
            label: widget.action,
            onPressed: _chosen.isEmpty
                ? null
                : () => Navigator.pop(context, _chosen.toList()),
          ),
        ],
      ),
    ),
  );
}

/// Un appel sans image ne contient pas de ligne vidéo dans son offre.
bool isAudioOffer(Map<String, dynamic>? offer) =>
    offer?['sdp'] is String && !(offer!['sdp'] as String).contains('m=video');

class CallSessionPage extends StatefulWidget {
  final String conversationId;
  final String conversationTitle;
  final String callId;
  final bool outgoing;
  final String? targetUserId;
  final Map<String, dynamic>? incomingOffer;
  final bool startWithScreenShare;
  final bool audioOnly;

  const CallSessionPage({
    super.key,
    required this.conversationId,
    required this.conversationTitle,
    required this.callId,
    required this.outgoing,
    this.targetUserId,
    this.incomingOffer,
    this.startWithScreenShare = false,
    this.audioOnly = false,
  });

  @override
  State<CallSessionPage> createState() => _CallSessionPageState();
}

class _CallSessionPageState extends State<CallSessionPage> {
  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();
  RTCPeerConnection? _peer;
  RealtimeChannel? _signalChannel;
  RealtimeChannel? _inviteChannel;
  MediaStream? _cameraStream;
  MediaStream? _screenStream;
  bool _initialized = false;
  bool _microphoneOn = true;
  bool _cameraOn = true;
  bool _sharingScreen = false;
  bool _connected = false;
  bool _ended = false;
  bool _hangupNotified = false;
  bool _allowPop = false;
  bool _leaving = false;
  String? _error;
  String _status = 'Connexion au salon privé…';

  bool get _audio => widget.audioOnly || isAudioOffer(widget.incomingOffer);
  String get _userId => supabase.auth.currentUser!.id;
  String get _topic => 'colombe-call-${widget.conversationId}-${widget.callId}';

  @override
  void initState() {
    super.initState();
    unawaited(_initializeCall());
  }

  Future<void> _initializeCall() async {
    try {
      await Future.wait([
        _localRenderer.initialize(),
        _remoteRenderer.initialize(),
      ]);
      _signalChannel = supabase.channel(
        _topic,
        opts: const RealtimeChannelConfig(private: true),
      )..onBroadcast(event: 'signal', callback: _onSignal);
      final subscribed = Completer<void>();
      _signalChannel!.subscribe((status, error) {
        if (status == RealtimeSubscribeStatus.subscribed &&
            !subscribed.isCompleted) {
          subscribed.complete();
        } else if (error != null && !subscribed.isCompleted) {
          subscribed.completeError(error);
        }
      });
      await subscribed.future.timeout(const Duration(seconds: 15));

      _cameraStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': _audio
            ? false
            : {'facingMode': 'user', 'width': 1280, 'height': 720},
      });
      _localRenderer.srcObject = _cameraStream;
      final iceServers = await _loadIceServers();
      _peer = await createPeerConnection({
        'iceServers': iceServers,
        'sdpSemantics': 'unified-plan',
      });
      for (final track in _cameraStream!.getTracks()) {
        await _peer!.addTrack(track, _cameraStream!);
      }
      _peer!.onTrack = (event) {
        if (event.streams.isNotEmpty) {
          _remoteRenderer.srcObject = event.streams.first;
          if (mounted) setState(() => _status = 'Appel connecté');
        }
      };
      _peer!.onConnectionState = (state) {
        if (!mounted) return;
        setState(() {
          _connected =
              state == RTCPeerConnectionState.RTCPeerConnectionStateConnected;
          if (_connected) _status = 'Appel connecté';
          if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
            _status =
                'Connexion impossible. Vérifiez le réseau ou le relais TURN.';
          }
        });
      };
      if (mounted) setState(() => _initialized = true);

      if (widget.outgoing) {
        await _startOutgoing();
      } else {
        await _answerIncoming();
      }
      if (widget.startWithScreenShare && widget.outgoing && mounted) {
        await _toggleScreenShare();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Impossible de démarrer l’appel. Vérifiez les autorisations caméra/micro et la configuration Realtime.';
          _status = error.toString();
        });
      }
    }
  }

  Future<List<Map<String, dynamic>>> _loadIceServers() async {
    try {
      final response = await supabase.functions.invoke(
        'colombe-turn-credentials',
      );
      final data = response.data;
      final rawServers = data is Map ? data['iceServers'] : null;
      if (rawServers is List && rawServers.isNotEmpty) {
        return rawServers
            .whereType<Map>()
            .map((server) => Map<String, dynamic>.from(server))
            .toList(growable: false);
      }
    } catch (_) {
      // Jusqu’à la configuration TURN, le STUN suffit sur les réseaux compatibles.
    }
    return const [
      {'urls': 'stun:stun.l.google.com:19302'},
    ];
  }

  Future<void> _startOutgoing() async {
    final peer = _peer!;
    final offer = await peer.createOffer({
      'offerToReceiveAudio': 1,
      'offerToReceiveVideo': _audio ? 0 : 1,
    });
    await peer.setLocalDescription(offer);
    await _waitForIceGathering(peer);
    final localOffer = await peer.getLocalDescription();
    if (localOffer?.sdp == null) throw StateError('Offer WebRTC manquante.');
    if (mounted) {
      setState(() => _status = 'Invitation envoyée; en attente de réponse…');
    }
    await _sendInvite({
      'call_id': widget.callId,
      'conversation_id': widget.conversationId,
      'conversation_title': widget.conversationTitle,
      'from_user_id': _userId,
      'offer': {'type': localOffer!.type, 'sdp': localOffer.sdp},
    });
    unawaited(
      Future<void>.delayed(const Duration(seconds: 70), () {
        if (mounted && !_connected && !_ended) {
          unawaited(RingService.done(widget.callId));
          setState(
            () => _status = 'Aucune réponse. Vous pouvez terminer l’appel.',
          );
        }
      }),
    );
  }

  Future<void> _sendInvite(Map<String, dynamic> invite) async {
    final target = widget.targetUserId;
    if (target == null) throw StateError('Destinataire de l’appel manquant.');
    await RingService.ring(
      conversation: widget.conversationId,
      callId: widget.callId,
      target: target,
      offer: Map<String, dynamic>.from(invite['offer'] as Map),
    );
    final channel = supabase.channel(
      'colombe-invite-${widget.conversationId}-$target',
      opts: const RealtimeChannelConfig(private: true),
    );
    final ready = Completer<void>();
    channel.subscribe((status, error) {
      if (status == RealtimeSubscribeStatus.subscribed && !ready.isCompleted) {
        ready.complete();
      } else if (error != null && !ready.isCompleted) {
        ready.completeError(error);
      }
    });
    _inviteChannel = channel;
    await ready.future.timeout(const Duration(seconds: 15));
    await channel.sendBroadcastMessage(event: 'call-invite', payload: invite);
  }

  Future<void> _answerIncoming() async {
    final offer = widget.incomingOffer;
    final description = offer?['offer'];
    if (description is! Map || description['sdp'] is! String) {
      throw StateError('Offre d’appel invalide.');
    }
    await _peer!.setRemoteDescription(
      RTCSessionDescription(
        description['sdp'] as String,
        description['type']?.toString() ?? 'offer',
      ),
    );
    final answer = await _peer!.createAnswer({
      'offerToReceiveAudio': 1,
      'offerToReceiveVideo': 1,
    });
    await _peer!.setLocalDescription(answer);
    await _waitForIceGathering(_peer!);
    final localAnswer = await _peer!.getLocalDescription();
    if (localAnswer?.sdp == null) throw StateError('Réponse WebRTC manquante.');
    await _sendSignal({
      'type': 'answer',
      'call_id': widget.callId,
      'sdp': localAnswer!.sdp,
      'description_type': localAnswer.type,
    });
    if (mounted) setState(() => _status = 'Appel accepté; connexion en cours…');
  }

  Future<void> _waitForIceGathering(RTCPeerConnection peer) async {
    if (peer.iceGatheringState?.toString().toLowerCase().contains('complete') ==
        true) {
      return;
    }
    final gathered = Completer<void>();
    peer.onIceGatheringState = (state) {
      if (state.toString().toLowerCase().contains('complete') &&
          !gathered.isCompleted) {
        gathered.complete();
      }
    };
    try {
      await gathered.future.timeout(const Duration(seconds: 12));
    } on TimeoutException {
      // Keep the candidates gathered so far. A TURN service improves reachability.
    }
  }

  Map<String, dynamic> _messageData(Map<String, dynamic> message) {
    final nested = message['payload'];
    return nested is Map ? Map<String, dynamic>.from(nested) : message;
  }

  void _onSignal(Map<String, dynamic> rawMessage) {
    final message = _messageData(rawMessage);
    if (message['call_id']?.toString() != widget.callId ||
        message['from_user_id']?.toString() == _userId) {
      return;
    }
    unawaited(_handleSignal(message));
  }

  Future<void> _handleSignal(Map<String, dynamic> message) async {
    switch (message['type']) {
      case 'answer':
        final sdp = message['sdp'];
        final peer = _peer;
        if (!widget.outgoing || peer == null || sdp is! String) break;
        final remoteDescription = await peer.getRemoteDescription();
        if (remoteDescription == null) {
          await peer.setRemoteDescription(
            RTCSessionDescription(
              sdp,
              message['description_type']?.toString() ?? 'answer',
            ),
          );
          if (mounted) {
            setState(() => _status = 'Réponse reçue; connexion en cours…');
          }
        }
        break;
      case 'hangup':
      case 'decline':
        if (mounted) {
          setState(() {
            _ended = true;
            _status = message['type'] == 'decline'
                ? 'Appel refusé.'
                : 'L’autre personne a terminé l’appel.';
          });
        }
        await _closeMedia();
        break;
    }
  }

  Future<void> _sendSignal(Map<String, dynamic> signal) async {
    final channel = _signalChannel;
    if (channel == null) throw StateError('Salon d’appel déconnecté.');
    await channel.sendBroadcastMessage(
      event: 'signal',
      payload: {...signal, 'from_user_id': _userId},
    );
  }

  Future<void> _toggleMicrophone() async {
    final tracks =
        _cameraStream?.getAudioTracks() ?? const <MediaStreamTrack>[];
    final track = tracks.isEmpty ? null : tracks.first;
    if (track == null) return;
    track.enabled = !track.enabled;
    if (mounted) setState(() => _microphoneOn = track.enabled);
  }

  Future<void> _toggleCamera() async {
    final tracks =
        _cameraStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    final track = tracks.isEmpty ? null : tracks.first;
    if (track == null) return;
    track.enabled = !track.enabled;
    if (mounted) setState(() => _cameraOn = track.enabled);
  }

  Future<void> _toggleScreenShare() async {
    try {
      if (_sharingScreen) {
        await _restoreCamera();
        return;
      }
      final stream = await ScreenShare.open(context);
      if (stream == null) return;
      if (!mounted) {
        await ScreenShare.close(stream);
        return;
      }
      final screenTracks = stream.getVideoTracks();
      final screenTrack = screenTracks.isEmpty ? null : screenTracks.first;
      if (screenTrack == null) {
        await ScreenShare.close(stream);
        return;
      }
      RTCRtpSender? videoSender;
      final peer = _peer;
      if (peer == null) throw StateError('Appel terminé.');
      for (final sender in await peer.getSenders()) {
        if (sender.track?.kind == 'video') {
          videoSender = sender;
          break;
        }
      }
      if (videoSender == null) {
        await ScreenShare.close(stream);
        throw StateError('Piste vidéo WebRTC introuvable.');
      }
      await videoSender.replaceTrack(screenTrack);
      _screenStream = stream;
      _localRenderer.srcObject = stream;
      if (mounted) setState(() => _sharingScreen = true);
    } catch (error) {
      if (mounted) {
        showMsg(context, screenProblem(error), isError: true);
      }
    }
  }

  Future<void> _restoreCamera() async {
    final cameraTracks =
        _cameraStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    final cameraTrack = cameraTracks.isEmpty ? null : cameraTracks.first;
    final peer = _peer;
    if (cameraTrack != null && peer != null) {
      RTCRtpSender? videoSender;
      for (final sender in await peer.getSenders()) {
        if (sender.track?.kind == 'video') {
          videoSender = sender;
          break;
        }
      }
      await videoSender?.replaceTrack(cameraTrack);
    }
    await ScreenShare.close(_screenStream);
    _screenStream = null;
    _localRenderer.srcObject = _cameraStream;
    if (mounted) {
      setState(() {
        _sharingScreen = false;
      });
    }
  }

  Future<void> _endCall() async {
    if (_leaving) return;
    _leaving = true;
    await _notifyHangup();
    if (mounted) {
      setState(() => _allowPop = true);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _notifyHangup() async {
    if (widget.outgoing) unawaited(RingService.done(widget.callId));
    if (!_ended && !_hangupNotified) {
      _hangupNotified = true;
      try {
        await _sendSignal({'type': 'hangup', 'call_id': widget.callId});
      } catch (_) {
        // La fin d’appel reste locale si le réseau est déjà tombé.
      }
    }
  }

  Future<void> _closeMedia() async {
    try {
      await _peer?.close();
    } catch (_) {}
    try {
      await ScreenShare.close(_screenStream);
    } catch (_) {}
    try {
      await _cameraStream?.dispose();
    } catch (_) {}
    _peer = null;
    _screenStream = null;
    _cameraStream = null;
    _localRenderer.srcObject = null;
    _remoteRenderer.srcObject = null;
  }

  @override
  void dispose() {
    unawaited(_disposeCall());
    super.dispose();
  }

  Future<void> _disposeCall() async {
    await _closeMedia();
    final signal = _signalChannel;
    final invite = _inviteChannel;
    if (signal != null) await supabase.removeChannel(signal);
    if (invite != null) await supabase.removeChannel(invite);
    await _localRenderer.dispose();
    await _remoteRenderer.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_endCall());
    },
    child: Scaffold(
      appBar: AppBar(title: GlowTitle(_audio ? 'Appel audio' : 'Appel vidéo')),
      body: !_initialized
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error == null)
                      const CircularProgressIndicator(color: Colors.white),
                    const SizedBox(height: 16),
                    Text(
                      _error ?? _status,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: _endCall,
                        child: const Text('Fermer'),
                      ),
                    ],
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 14),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(32),
                          gradient: _audio
                              ? const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xFF3D78EE),
                                    Color(0xFF0E8AA0),
                                  ],
                                )
                              : const RadialGradient(
                                  colors: [
                                    Color(0xFF4B5FA8),
                                    Color(0xFF111936),
                                  ],
                                ),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // Le lecteur reste présent en audio : c'est lui qui joue le son.
                            if (_remoteRenderer.srcObject != null)
                              Opacity(
                                opacity: _audio ? 0 : 1,
                                child: RTCVideoView(_remoteRenderer),
                              ),
                            if (_audio || _remoteRenderer.srcObject == null)
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(18),
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(0x26FFFFFF),
                                    ),
                                    child: ColombeAvatar(
                                      name: widget.conversationTitle,
                                      radius: 66,
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  Text(
                                    widget.conversationTitle,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      if (!_audio)
                        Positioned(
                          right: 28,
                          bottom: 14,
                          width: 100,
                          height: 138,
                          child: Container(
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white70,
                                width: 2,
                              ),
                            ),
                            child: RTCVideoView(
                              _localRenderer,
                              mirror: !_sharingScreen,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
                  child: Column(
                    children: [
                      Text(
                        _status,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 14,
                        alignment: WrapAlignment.center,
                        children: [
                          _CallControl(
                            icon: _microphoneOn ? Icons.mic : Icons.mic_off,
                            label: _microphoneOn ? 'Micro' : 'Micro coupé',
                            onPressed: _toggleMicrophone,
                          ),
                          if (!_audio)
                            _CallControl(
                              icon: _cameraOn
                                  ? Icons.videocam
                                  : Icons.videocam_off,
                              label: _cameraOn ? 'Caméra' : 'Caméra coupée',
                              onPressed: _toggleCamera,
                            ),
                          if (!_audio)
                            _CallControl(
                              icon: _sharingScreen
                                  ? Icons.stop_screen_share
                                  : Icons.screen_share,
                              label: _sharingScreen
                                  ? 'Arrêter écran'
                                  : 'Partager écran',
                              onPressed: _toggleScreenShare,
                            ),
                          _CallControl(
                            icon: Icons.call_end,
                            label: 'Terminer',
                            background: Colors.red,
                            onPressed: _endCall,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    ),
  );
}

class _CallControl extends StatelessWidget {
  final IconData icon;
  final String label;
  final Future<void> Function() onPressed;
  final Color background;

  const _CallControl({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.background = const Color(0xFF28476E),
  });

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.filled(
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: background,
          foregroundColor: Colors.white,
        ),
        icon: Icon(icon),
      ),
      Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
    ],
  );
}

class _CallMessage extends StatelessWidget {
  final String text;
  const _CallMessage(this.text);

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

String _newCallId() {
  final random = Random.secure();
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}${random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0')}';
}
