import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/nuit.dart';
import '../utils/ui_helpers.dart';
import '../services/screen_share.dart';
import '../services/call_quality.dart';
import '../services/call_history.dart';
import '../services/call_sounds.dart';
import '../services/ring_service.dart';
import '../widgets/call_stage.dart';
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
    final color = missed ? Nuit.alerte : Nuit.soft;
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
        tooltip: tr('Rappeler'),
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
                  title: Text.user(contact.title),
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
        padding: EdgeInsets.fromLTRB(
          sideRoom(context),
          8,
          sideRoom(context),
          28,
        ),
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
        title: Text.user(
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
                tooltip: tr('Appel audio avec ${contact.title}'),
                icon: Icons.call_rounded,
                color: Nuit.vert,
                size: 42,
                onPressed: () => _call(contact, audio: true),
              ),
            const SizedBox(width: 8),
            RoundAction(
              tooltip: tr('Appel vidéo avec ${contact.title}'),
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
                    title: Text.user(name),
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

  /// L'autre personne, que j'appelle ou qui m'appelle.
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

  /// Une conversation est en cours : un autre appel entend « déjà en ligne ».
  static bool talking = false;

  @override
  State<CallSessionPage> createState() => _CallSessionPageState();
}

class _CallSessionPageState extends State<CallSessionPage> {
  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();
  RTCPeerConnection? _peer;
  RTCRtpSender? _videoSender;
  RealtimeChannel? _signalChannel;
  RealtimeChannel? _inviteChannel;
  MediaStream? _stream;
  MediaStream? _cameraStream;
  MediaStream? _screenStream;
  Completer<void>? _videoAnswer;
  CallPhase _phase = CallPhase.prepare;
  DateTime? _since;
  Timer? _progress, _limit, _late, _lost, _leave;
  bool _microphoneOn = true;
  bool _soundOn = true;
  bool _cameraOn = false;
  bool _remoteVideo = false;
  bool _sharingScreen = false;
  bool _working = false;
  bool _hangupNotified = false;
  bool _allowPop = false;
  bool _leaving = false;
  bool _slow = false;
  bool _rang = false;

  /// Mon image en grand, et l'autre dans le coin.
  bool _swapped = false;

  /// Null : l'image remplit l'écran quand elle a la même forme que lui.
  bool? _fill;
  bool _panelShown = true;
  bool _light = false;
  bool _rear = false;
  bool _remoteMicrophone = true;
  bool _restarting = false;
  int _badTimes = 0;
  Alignment _corner = Alignment.topRight;
  CallNet? _net;
  Timer? _watch, _retry, _hide;
  String? _problem;
  String? _photo;
  int? _design;

  late final bool _audio =
      widget.audioOnly || isAudioOffer(widget.incomingOffer);
  late bool _speaker = !_audio;
  String get _userId => supabase.auth.currentUser!.id;
  String get _topic => 'colombe-call-${widget.conversationId}-${widget.callId}';
  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  MediaStreamTrack? get _camera => _cameraStream?.getVideoTracks().firstOrNull;
  bool get _showsVideo => _remoteVideo && _remoteRenderer.srcObject != null;
  bool get _mineShown => _cameraOn || _sharingScreen;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFace());
    unawaited(_start());
  }

  Future<void> _loadFace() async {
    final person = widget.targetUserId;
    if (person == null) return;
    try {
      final row = await supabase
          .from('profiles')
          .select('avatar_url, avatar_design')
          .eq('id', person)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _photo = row?['avatar_url']?.toString();
        _design = row?['avatar_design'] as int?;
      });
    } catch (_) {
      // Les initiales suffisent.
    }
  }

  /// Un seul endroit décide de l'étape, du son et du temps qui passe.
  void _go(CallPhase next, {String? problem}) {
    if (_phase.done || _phase == next || _leaving) return;
    // Un « ça sonne » en retard ne fait pas reculer l'appel.
    if (next == CallPhase.ringing && _phase != CallPhase.calling) return;
    if (next == CallPhase.connecting && _phase == CallPhase.connected) return;
    final before = _phase;
    _phase = next;
    _problem = problem;
    switch (next) {
      case CallPhase.calling:
        unawaited(CallSounds.play(CallSound.recherche, speaker: _speaker));
        _progress = Timer.periodic(
          const Duration(seconds: 2),
          (_) => unawaited(_askProgress()),
        );
        _late = Timer(const Duration(seconds: 14), () {
          if (mounted) setState(() => _slow = true);
        });
        _limit = Timer(
          const Duration(seconds: 68),
          () => _finish(CallPhase.noAnswer),
        );
      case CallPhase.ringing:
        _rang = true;
        _late?.cancel();
        unawaited(CallSounds.play(CallSound.sonne, speaker: _speaker));
      case CallPhase.connecting:
        _stopWaiting();
        _limit = Timer(
          const Duration(seconds: 30),
          () => _finish(
            CallPhase.failed,
            problem: 'Vous n’avez pas pu être reliés. Le réseau de l’un de vous bloque les appels : essaie le Wi-Fi.',
          ),
        );
      case CallPhase.connected:
        _stopWaiting();
        _lost?.cancel();
        _since ??= DateTime.now();
        CallSessionPage.talking = true;
        _retry?.cancel();
        _watch ??= Timer.periodic(
          const Duration(seconds: 4),
          (_) => unawaited(_listenNetwork()),
        );
        unawaited(limitVideo(_videoSender, light: _light));
        _window();
        _showPanel();
      case CallPhase.weak:
        // Le Wi-Fi devient réseau mobile, ou l'inverse : celui qui a appelé
        // cherche un nouveau chemin, sans couper l'appel.
        _retry = Timer(const Duration(seconds: 2), _reconnect);
        _lost = Timer(
          const Duration(seconds: 45),
          () =>
              _finish(CallPhase.failed, problem: 'La connexion a été coupée.'),
        );
      default:
        _stopWaiting();
        _lost?.cancel();
        _retry?.cancel();
        _watch?.cancel();
        CallSessionPage.talking = false;
        _window();
        if (before != CallPhase.prepare) {
          unawaited(
            CallSounds.play(
              CallSound.fin,
              speaker: _speaker,
            ).then((_) => _soundPath()),
          );
        }
        if (!next.again) {
          _leave = Timer(const Duration(milliseconds: 1800), () {
            if (mounted) unawaited(_endCall());
          });
        }
    }
    if (mounted) setState(() {});
  }

  void _window() => unawaited(
    CallWindow.set(
      awake: !_phase.done && !_leaving,
      video: !_phase.done && !_leaving && _showsVideo,
    ),
  );

  /// Sur un téléphone, les boutons s'effacent pour laisser voir la personne.
  void _showPanel() {
    _hide?.cancel();
    if (!_panelShown && mounted) setState(() => _panelShown = true);
    if (_android) {
      _hide = Timer(const Duration(seconds: 6), () {
        if (mounted && _showsVideo && _phase == CallPhase.connected) {
          setState(() => _panelShown = false);
        }
      });
    }
  }

  Future<void> _listenNetwork() async {
    final peer = _peer;
    if (peer == null || _phase != CallPhase.connected) return;
    try {
      final net = await measureCall(peer);
      if (net == null || !mounted) return;
      _badTimes = net == CallNet.bad ? _badTimes + 1 : 0;
      if (net != _net) setState(() => _net = net);
      if (_badTimes >= 3 && _cameraOn && !_light) {
        await _setLight(true);
        if (mounted) showMsg(context, 'Image réduite pour garder l’appel.');
      }
    } catch (_) {
      // Sans mesure, l'appel continue.
    }
  }

  Future<void> _setLight(bool light) async {
    setState(() => _light = light);
    await limitVideo(_videoSender, light: light);
  }

  Future<void> _reconnect() async {
    final peer = _peer;
    if (peer == null || _phase != CallPhase.weak || _restarting) return;
    _retry = Timer(const Duration(seconds: 12), _reconnect);
    if (!widget.outgoing || _videoAnswer != null) return;
    _restarting = true;
    final answer = _videoAnswer = Completer<void>();
    try {
      await peer.setLocalDescription(
        await peer.createOffer({'iceRestart': true}),
      );
      await _freshPaths(peer);
      await _sendSignal({
        'type': 'renego',
        'restart': true,
        'sdp': (await peer.getLocalDescription())?.sdp,
      });
      await answer.future.timeout(const Duration(seconds: 9));
    } catch (_) {
      if (identical(_videoAnswer, answer)) {
        _videoAnswer = null;
        try {
          await peer.setLocalDescription(RTCSessionDescription('', 'rollback'));
        } catch (_) {
          // L'appel vient de finir.
        }
      }
    } finally {
      _restarting = false;
    }
  }

  /// Les nouveaux chemins arrivent un peu après la demande.
  Future<void> _freshPaths(RTCPeerConnection peer) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    for (var i = 0; i < 12; i++) {
      if (peer.iceGatheringState ==
          RTCIceGatheringState.RTCIceGatheringStateComplete) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }

  void _stopWaiting() {
    _progress?.cancel();
    _late?.cancel();
    _limit?.cancel();
    unawaited(CallSounds.stop().then((_) => _soundPath()));
  }

  /// La voix à l'oreille ou sur le haut-parleur, sans que la sonnerie y touche.
  Future<void> _soundPath() async {
    if (!_android || _phase.done || !mounted) return;
    try {
      await Helper.setSpeakerphoneOn(_speaker);
    } catch (_) {
      // Le téléphone garde son choix.
    }
  }

  Future<void> _askProgress() async {
    final state = await RingService.progress(widget.callId);
    if (state == null || !mounted) return;
    if (state.refused > 0) return _finish(CallPhase.refused);
    if (state.rang > 0) _go(CallPhase.ringing);
  }

  Future<void> _start() async {
    try {
      await Future.wait([
        _localRenderer.initialize(),
        _remoteRenderer.initialize(),
      ]);
      try {
        _stream = await navigator.mediaDevices.getUserMedia({
          'audio': true,
          'video': _audio
              ? false
              : {'facingMode': 'user', 'width': 1280, 'height': 720},
        });
      } catch (_) {
        return _go(
          CallPhase.failed,
          problem: _audio
              ? 'COLOMBE n’a pas accès au micro. Autorise-le dans les réglages de l’appareil.'
              : 'COLOMBE n’a pas accès au micro ou à la caméra. Autorise-les dans les réglages de l’appareil.',
        );
      }
      if (!mounted || _phase.done || _leaving) {
        await _closeMedia();
        return;
      }
      if (!_audio) {
        _cameraStream = _stream;
        _cameraOn = true;
        _localRenderer.srcObject = _stream;
      }
      unawaited(_soundPath());
      if (mounted) setState(() {});

      final channel = _signalChannel = supabase.channel(
        _topic,
        opts: const RealtimeChannelConfig(private: true),
      )..onBroadcast(event: 'signal', callback: _onSignal);
      final subscribed = Completer<void>();
      channel.subscribe((status, error) {
        if (subscribed.isCompleted) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          subscribed.complete();
        } else if (error != null) {
          subscribed.completeError(error);
        }
      });
      await subscribed.future.timeout(const Duration(seconds: 15));

      final peer = await createPeerConnection({
        'iceServers': await _loadIceServers(),
        'sdpSemantics': 'unified-plan',
      });
      if (!mounted || _phase.done || _leaving) {
        await peer.close();
        await _closeMedia();
        return;
      }
      _peer = peer;
      for (final track in _stream!.getTracks()) {
        final sender = await peer.addTrack(track, _stream!);
        if (track.kind == 'video') _videoSender = sender;
      }
      peer.onTrack = (event) {
        if (event.streams.isEmpty || !mounted) return;
        setState(() {
          _remoteRenderer.srcObject = event.streams.first;
          if (event.track.kind == 'video') _remoteVideo = true;
        });
        _window();
      };
      peer.onConnectionState = (state) {
        if (!mounted) return;
        switch (state) {
          case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
            _go(CallPhase.connected);
          case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
            if (_phase == CallPhase.connected) _go(CallPhase.weak);
          case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
            // Déjà ensemble : on essaie encore de se retrouver.
            if (_since != null) {
              if (_phase == CallPhase.connected) _go(CallPhase.weak);
              break;
            }
            _finish(
              CallPhase.failed,
              problem: 'Vous n’avez pas pu être reliés. Le réseau de l’un de vous bloque les appels : essaie le Wi-Fi.',
            );
          default:
        }
      };

      widget.outgoing ? await _call(peer) : await _answer(peer);
      if (widget.startWithScreenShare && widget.outgoing && mounted) {
        await _toggleScreenShare();
      }
    } catch (_) {
      _finish(
        CallPhase.failed,
        problem: 'Vérifie ta connexion Internet, puis rappelle.',
      );
    }
  }

  Future<List<Map<String, dynamic>>> _loadIceServers() async {
    try {
      final response = await supabase.functions
          .invoke('colombe-turn-credentials')
          .timeout(const Duration(seconds: 6));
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

  Future<void> _call(RTCPeerConnection peer) async {
    await peer.setLocalDescription(
      await peer.createOffer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': _audio ? 0 : 1,
      }),
    );
    await _waitForIceGathering(peer);
    final local = await peer.getLocalDescription();
    final target = widget.targetUserId;
    if (local?.sdp == null || target == null) throw StateError('appel');
    if (_phase.done || _leaving || !mounted) return;
    final offer = {'type': local!.type, 'sdp': local.sdp};
    final problem = await RingService.ring(
      conversation: widget.conversationId,
      callId: widget.callId,
      target: target,
      offer: offer,
    );
    if (_phase.done || _leaving || !mounted) return;
    if (problem == RingProblem.unavailable || problem == RingProblem.tooMany) {
      return _go(
        CallPhase.failed,
        problem: problem == RingProblem.tooMany
            ? 'Trop d’appels d’un coup. Attends quelques minutes.'
            : 'Cette personne ne peut pas recevoir ton appel pour le moment.',
      );
    }
    if (problem == null) _go(CallPhase.calling);
    // L'application déjà ouverte est prévenue tout de suite.
    try {
      await _sendInvite(target, {
        'call_id': widget.callId,
        'conversation_id': widget.conversationId,
        'conversation_title': widget.conversationTitle,
        'from_user_id': _userId,
        'offer': offer,
      });
    } catch (_) {
      if (problem != null) rethrow;
    }
    _go(CallPhase.calling);
  }

  Future<void> _sendInvite(String target, Map<String, dynamic> invite) async {
    final channel = _inviteChannel = supabase.channel(
      'colombe-invite-${widget.conversationId}-$target',
      opts: const RealtimeChannelConfig(private: true),
    );
    final ready = Completer<void>();
    channel.subscribe((status, error) {
      if (ready.isCompleted) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        ready.complete();
      } else if (error != null) {
        ready.completeError(error);
      }
    });
    await ready.future.timeout(const Duration(seconds: 15));
    await channel.sendBroadcastMessage(event: 'call-invite', payload: invite);
  }

  Future<void> _answer(RTCPeerConnection peer) async {
    _go(CallPhase.connecting);
    final offer = widget.incomingOffer;
    // Selon le chemin, l'offre arrive seule ou dans l'invitation.
    final description = offer?['offer'] is Map ? offer!['offer'] as Map : offer;
    if (description == null || description['sdp'] is! String) {
      throw StateError('Offre d’appel invalide.');
    }
    await peer.setRemoteDescription(
      RTCSessionDescription(description['sdp'] as String, 'offer'),
    );
    await peer.setLocalDescription(await peer.createAnswer({}));
    await _waitForIceGathering(peer);
    final local = await peer.getLocalDescription();
    if (local?.sdp == null) throw StateError('Réponse WebRTC manquante.');
    await _sendSignal({
      'type': 'answer',
      'sdp': local!.sdp,
      'description_type': local.type,
    });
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
      await gathered.future.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      // Keep the candidates gathered so far. A TURN service improves reachability.
    }
  }

  void _onSignal(Map<String, dynamic> raw) {
    final signal = callSignal(raw);
    if (signal['call_id']?.toString() != widget.callId ||
        signal['from_user_id']?.toString() == _userId) {
      return;
    }
    unawaited(_handle(signal).then((_) {}, onError: (Object _) {}));
  }

  Future<void> _handle(Map<String, dynamic> signal) async {
    final peer = _peer;
    final sdp = signal['sdp'];
    switch (signal['type']) {
      case 'ringing':
        if (widget.outgoing) _go(CallPhase.ringing);
      case 'answer':
        if (!widget.outgoing || peer == null || sdp is! String) return;
        if (await peer.getRemoteDescription() != null) return;
        _go(CallPhase.connecting);
        await peer.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
      case 'renego':
        if (peer == null || sdp is! String) return;
        if (_videoAnswer != null) {
          // Nous avons ouvert l'image en même temps : une seule demande reste.
          if (keepsOwnOffer(_userId, signal['from_user_id'].toString())) return;
          await peer.setLocalDescription(RTCSessionDescription('', 'rollback'));
        }
        await peer.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
        await peer.setLocalDescription(await peer.createAnswer({}));
        if (signal['restart'] == true) await _freshPaths(peer);
        final local = await peer.getLocalDescription();
        await _sendSignal({'type': 'renego_answer', 'sdp': local?.sdp});
      case 'renego_answer':
        if (peer == null || sdp is! String || _videoAnswer == null) return;
        await peer.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        _videoAnswer?.complete();
        _videoAnswer = null;
      case 'video':
        if (mounted) setState(() => _remoteVideo = signal['on'] == true);
        _window();
        _showPanel();
      case 'mic':
        if (mounted) setState(() => _remoteMicrophone = signal['on'] != false);
      case 'hangup':
        _finish(
          _since == null && widget.outgoing
              ? CallPhase.refused
              : CallPhase.over,
        );
      case 'decline':
        _finish(CallPhase.refused);
      case 'busy':
        _finish(CallPhase.busy);
    }
  }

  Future<void> _sendSignal(Map<String, dynamic> signal) async {
    final channel = _signalChannel;
    if (channel == null) throw StateError('Salon d’appel déconnecté.');
    await sendCallSignal(channel, {...signal, 'call_id': widget.callId});
  }

  /// Fin venue de l'autre côté, du réseau ou du temps.
  void _finish(CallPhase end, {String? problem}) {
    if (_phase.done || _leaving) return;
    if (widget.outgoing) unawaited(RingService.done(widget.callId));
    if (end == CallPhase.noAnswer || end == CallPhase.failed) {
      unawaited(_notifyHangup());
    }
    _go(end, problem: problem);
    unawaited(_closeMedia());
  }

  void _toggleMicrophone() {
    final track = _stream?.getAudioTracks().firstOrNull;
    if (track == null) return;
    track.enabled = !track.enabled;
    setState(() => _microphoneOn = track.enabled);
    unawaited(
      _sendSignal({'type': 'mic', 'on': _microphoneOn})
          .then((_) {}, onError: (Object _) {}),
    );
  }

  /// Sur un téléphone Android, l'oreille ou le haut-parleur. Ailleurs, on coupe
  /// ou on remet le son de l'autre personne.
  Future<void> _toggleSound() async {
    if (_android) {
      setState(() => _speaker = !_speaker);
      await CallSounds.speaker(_speaker);
      return _soundPath();
    }
    setState(() => _soundOn = !_soundOn);
    for (final track
        in _remoteRenderer.srcObject?.getAudioTracks() ??
            const <MediaStreamTrack>[]) {
      track.enabled = _soundOn;
    }
  }

  /// Envoie une image à l'autre personne, même si l'appel a commencé sans.
  Future<void> _showTrack(MediaStreamTrack track, MediaStream stream) async {
    final sender = _videoSender;
    if (sender != null) {
      await sender.replaceTrack(track);
    } else {
      final peer = _peer;
      if (peer == null) throw StateError('Appel terminé.');
      final added = await peer.addTrack(track, _stream!);
      final answer = _videoAnswer = Completer<void>();
      try {
        final offer = await peer.createOffer({});
        await peer.setLocalDescription(offer);
        await _sendSignal({
          'type': 'renego',
          'sdp': (await peer.getLocalDescription())?.sdp ?? offer.sdp,
        });
        await answer.future.timeout(const Duration(seconds: 10));
      } catch (_) {
        if (identical(_videoAnswer, answer)) {
          _videoAnswer = null;
          await peer.setLocalDescription(RTCSessionDescription('', 'rollback'));
        }
        await peer.removeTrack(added);
        rethrow;
      }
      _videoSender = added;
    }
    // Un écran partagé doit rester lisible ; un visage peut être allégé.
    unawaited(limitVideo(_videoSender, light: _light));
    await _tellVideo(true);
  }

  Future<void> _tellVideo(bool on) =>
      _sendSignal({'type': 'video', 'on': on}).then((_) {}, onError: (_) {});

  /// Une seule manœuvre d'image à la fois.
  Future<void> _once(Future<void> Function() action) async {
    if (_working) return;
    _working = true;
    try {
      await action();
    } finally {
      _working = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _toggleCamera() => _once(() async {
    final camera = _camera;
    if (camera != null) {
      camera.enabled = _cameraOn = !_cameraOn;
      if (!_sharingScreen) await _tellVideo(_cameraOn);
      return;
    }
    MediaStream? stream;
    try {
      stream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {'facingMode': 'user', 'width': 1280, 'height': 720},
      });
      await _showTrack(stream.getVideoTracks().first, stream);
      if (_phase.done || !mounted) {
        await stream.dispose();
        return;
      }
      _cameraStream = stream;
      _cameraOn = true;
      _localRenderer.srcObject = stream;
      if (_android && !_speaker) {
        _speaker = true;
        await _soundPath();
      }
    } catch (error) {
      try {
        await stream?.dispose();
      } catch (_) {
        // La caméra est déjà fermée.
      }
      if (mounted) {
        showMsg(
          context,
          error is TimeoutException
              ? 'L’autre appareil doit d’abord mettre COLOMBE à jour pour la vidéo.'
              : 'La caméra ne s’ouvre pas. Vérifie son autorisation.',
          isError: true,
        );
      }
    }
  });

  Future<void> _turnCamera() => _once(() async {
    final camera = _camera;
    if (camera == null) return;
    try {
      await Helper.switchCamera(camera);
      // Seule la caméra de devant se regarde comme dans un miroir.
      _rear = !_rear;
    } catch (_) {
      if (mounted) showMsg(context, 'Il n’y a pas d’autre caméra.');
    }
  });

  Future<void> _toggleScreenShare() => _once(() async {
    if (_sharingScreen) return _stopScreen();
    MediaStream? stream;
    try {
      stream = await ScreenShare.open(context);
      if (stream == null) return;
      final track = stream.getVideoTracks().firstOrNull;
      if (track == null || !mounted || _phase.done) {
        return await ScreenShare.close(stream);
      }
      await _showTrack(track, stream);
      _screenStream = stream;
      _sharingScreen = true;
      _localRenderer.srcObject = stream;
      track.onEnded = () => unawaited(_once(_stopScreen));
    } catch (error) {
      await ScreenShare.close(stream);
      if (mounted) {
        showMsg(
          context,
          error is TimeoutException
              ? 'L’autre appareil doit d’abord mettre COLOMBE à jour.'
              : screenProblem(error),
          isError: true,
        );
      }
    }
  });

  Future<void> _stopScreen() async {
    if (!_sharingScreen) return;
    _sharingScreen = false;
    try {
      await _videoSender?.replaceTrack(_camera);
    } catch (_) {
      // L'appel vient de finir.
    }
    await ScreenShare.close(_screenStream);
    _screenStream = null;
    _localRenderer.srcObject = _cameraStream;
    await _tellVideo(_cameraOn);
  }

  Future<void> _endCall() async {
    if (_leaving) return;
    if (widget.outgoing && !_phase.done) {
      unawaited(RingService.done(widget.callId));
    }
    if (!_phase.done) unawaited(_notifyHangup());
    _leaving = true;
    _stopWaiting();
    if (mounted) {
      setState(() => _allowPop = true);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop();
    }
  }

  void _callAgain() {
    if (_leaving) return;
    _leaving = true;
    final callId = _newCallId();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => CallSessionPage(
          conversationId: widget.conversationId,
          conversationTitle: widget.conversationTitle,
          callId: callId,
          outgoing: true,
          targetUserId: widget.targetUserId,
          audioOnly: _audio,
        ),
      ),
    );
  }

  Future<void> _notifyHangup() async {
    if (_hangupNotified) return;
    _hangupNotified = true;
    try {
      await _sendSignal({'type': 'hangup'});
    } catch (_) {
      // La fin d’appel reste locale si le réseau est déjà tombé.
    }
  }

  Future<void> _closeMedia() async {
    final peer = _peer;
    final streams = {?_stream, ?_cameraStream};
    final screen = _screenStream;
    _peer = null;
    _videoSender = null;
    _stream = null;
    _cameraStream = null;
    _screenStream = null;
    _cameraOn = false;
    _sharingScreen = false;
    _remoteVideo = false;
    try {
      _localRenderer.srcObject = null;
      _remoteRenderer.srcObject = null;
    } catch (_) {
      // Un lecteur déjà fermé.
    }
    try {
      await peer?.close();
    } catch (_) {}
    try {
      await ScreenShare.close(screen);
    } catch (_) {}
    for (final stream in streams) {
      try {
        for (final track in stream.getTracks()) {
          await track.stop();
        }
        await stream.dispose();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    unawaited(CallWindow.set(awake: false, video: false));
    for (final timer in [
      _progress,
      _limit,
      _late,
      _lost,
      _leave,
      _watch,
      _retry,
      _hide,
    ]) {
      timer?.cancel();
    }
    if (_since != null) CallSessionPage.talking = false;
    if (!_phase.done && !_leaving) unawaited(_notifyHangup());
    unawaited(_disposeCall());
    super.dispose();
  }

  Future<void> _disposeCall() async {
    await _closeMedia();
    // Le raccrochage part avant que le salon se ferme.
    if (_hangupNotified) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    for (final channel in [_signalChannel, _inviteChannel]) {
      if (channel != null) await supabase.removeChannel(channel);
    }
    await _localRenderer.dispose();
    await _remoteRenderer.dispose();
  }

  String? get _hint {
    if (_phase.done) return _problem ?? _endHint;
    if (_phase == CallPhase.calling && _slow) {
      return 'Son téléphone n’a pas encore sonné. Il est peut-être éteint ou sans Internet.';
    }
    return null;
  }

  String? get _endHint => switch (_phase) {
    CallPhase.noAnswer =>
      _rang ? 'Son téléphone a sonné, mais personne n’a décroché.' : 'Son téléphone n’a pas sonné. Il est peut-être éteint ou sans Internet.',
    _ => null,
  };

  CallPanel _panel() {
    if (_phase.again && widget.outgoing) {
      return CallPanel([
        CallButton(Icons.close_rounded, 'Fermer', () => unawaited(_endCall())),
        CallButton(
          _audio ? Icons.call_rounded : Icons.videocam_rounded,
          'Rappeler',
          _callAgain,
          color: CallButton.green,
        ),
      ]);
    }
    if (_phase.done) {
      return CallPanel([
        CallButton(Icons.close_rounded, 'Fermer', () => unawaited(_endCall())),
      ]);
    }
    final live = _phase == CallPhase.connected;
    final image = live || !_audio;
    return CallPanel(compact: _showsVideo, [
      _android
          ? CallButton(
              Icons.volume_up_rounded,
              'Haut-parleur',
              () => unawaited(_toggleSound()),
              on: _speaker,
            )
          : CallButton(
              _soundOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              _soundOn ? 'Couper le son' : 'Remettre le son',
              live ? () => unawaited(_toggleSound()) : null,
              on: !_soundOn,
            ),
      CallButton(
        _cameraOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
        _cameraOn ? 'Couper la vidéo' : 'Activer la vidéo',
        image && _peer != null && !_working
            ? () => unawaited(_toggleCamera())
            : null,
        on: _cameraOn,
      ),
      CallButton(
        _microphoneOn ? Icons.mic_rounded : Icons.mic_off_rounded,
        _microphoneOn ? 'Couper le micro' : 'Remettre le micro',
        _stream == null ? null : _toggleMicrophone,
        on: !_microphoneOn,
      ),
      if (_android)
        CallButton(
          Icons.cameraswitch_rounded,
          'Retourner',
          _cameraOn && !_working ? () => unawaited(_turnCamera()) : null,
        ),
      CallButton(
        _sharingScreen
            ? Icons.stop_screen_share_rounded
            : Icons.screen_share_rounded,
        _sharingScreen ? 'Arrêter l’écran' : 'Partager l’écran',
        image && _peer != null && !_working
            ? () => unawaited(_toggleScreenShare())
            : null,
        on: _sharingScreen,
      ),
      if (_mineShown)
        CallButton(
          Icons.data_saver_on_rounded,
          _light ? 'Image normale' : 'Image plus légère',
          () => unawaited(_setLight(!_light)),
          on: _light,
        ),
      CallButton(
        Icons.call_end_rounded,
        'Raccrocher',
        () => unawaited(_endCall()),
        color: CallButton.red,
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_endCall());
    },
    child: LayoutBuilder(
      builder: (context, box) {
        // La petite fenêtre d'Android : seulement la personne.
        if (_showsVideo && box.maxWidth < 260 && box.maxHeight < 420) {
          return ColoredBox(
            color: Colors.black,
            child: _view(_remoteRenderer, mirror: false, fill: true),
          );
        }
        final both = _showsVideo && _mineShown;
        final big = both && _swapped ? _localRenderer : _remoteRenderer;
        final shown = _panelShown || !_showsVideo;
        return CallStage(
          // Le lecteur reste présent en audio : c'est lui qui joue le son.
          behind: _remoteRenderer.srcObject == null
              ? null
              : Opacity(
                  opacity: _showsVideo ? 1 : 0,
                  child: _view(
                    big,
                    mirror: big == _localRenderer && !_sharingScreen && !_rear,
                    fill: _fill ?? _sameShape(big, box.biggest),
                  ),
                ),
          top: _showsVideo && shown ? _videoTop() : null,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (_showsVideo)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _panelShown && _android
                      ? setState(() => _panelShown = false)
                      : _showPanel(),
                  onDoubleTap: () => setState(
                    () => _fill = !(_fill ?? _sameShape(big, box.biggest)),
                  ),
                )
              else
                CallPerson(
                  name: widget.conversationTitle,
                  phase: _phase,
                  hint: _hint ?? _remoteNote,
                  since: _since,
                  photoUrl: _photo,
                  design: _design,
                  steps: widget.outgoing,
                ),
              if (_mineShown && _localRenderer.srcObject != null)
                _cornerView(both, box),
            ],
          ),
          panel: shown ? _panel() : const SizedBox.shrink(),
        );
      },
    ),
  );

  static bool _sameShape(RTCVideoRenderer view, Size screen) =>
      view.videoWidth == 0 ||
      (view.videoWidth > view.videoHeight) == (screen.width > screen.height);

  Widget _view(
    RTCVideoRenderer renderer, {
    required bool mirror,
    required bool fill,
  }) => RTCVideoView(
    renderer,
    mirror: mirror,
    objectFit: fill
        ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
        : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
  );

  /// La petite image : on la glisse dans un coin, on la touche pour échanger.
  Widget _cornerView(bool both, BoxConstraints box) {
    final small = both && _swapped ? _remoteRenderer : _localRenderer;
    final mine = small == _localRenderer;
    return AnimatedAlign(
      duration: const Duration(milliseconds: 180),
      alignment: _corner,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Semantics(
          button: both,
          label: tr('Échanger les images'),
          child: GestureDetector(
            onTap: both ? () => setState(() => _swapped = !_swapped) : null,
            onPanEnd: (drag) {
              final speed = drag.velocity.pixelsPerSecond;
              final at = drag.globalPosition;
              setState(
                () => _corner = Alignment(
                  (speed.dx.abs() > 300
                          ? speed.dx > 0
                          : at.dx > box.maxWidth / 2)
                      ? 1
                      : -1,
                  (speed.dy.abs() > 300
                          ? speed.dy > 0
                          : at.dy > box.maxHeight / 2)
                      ? 1
                      : -1,
                ),
              );
            },
            child: Container(
              width: 104,
              height: 146,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF0B1230),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white70, width: 2),
              ),
              child: _view(
                small,
                mirror: mine && !_sharingScreen && !_rear,
                fill: !(mine && _sharingScreen),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String? get _remoteNote => _phase == CallPhase.connected && !_remoteMicrophone
      ? 'Son micro est coupé'
      : null;

  Widget _videoTop() => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x990B1230),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.user(
            widget.conversationTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          if (_phase == CallPhase.connected && _since != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_net case final net? when net != CallNet.good) ...[
                  Icon(
                    net == CallNet.bad
                        ? Icons.signal_cellular_alt_1_bar_rounded
                        : Icons.signal_cellular_alt_2_bar_rounded,
                    size: 17,
                    semanticLabel: tr(net.label),
                    color: net == CallNet.bad
                        ? const Color(0xFFFF8A93)
                        : const Color(0xFFFFD48A),
                  ),
                  const SizedBox(width: 6),
                ],
                CallTimer(_since!),
              ],
            )
          else
            Text(_phase.words),
          if (_remoteNote case final note?)
            Text(note, style: const TextStyle(fontSize: 13)),
        ],
      ),
    ),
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
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}${random.nextInt(0xFFFFFFFF).toRadixString(16).padLeft(8, '0')}';
}
