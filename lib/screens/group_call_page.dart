import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../widgets/call_stage.dart';
import '../widgets/colombe_avatar.dart';
import '../services/screen_share.dart';
import '../services/call_sounds.dart';
import '../services/ring_service.dart';
import 'call_pages.dart' show isAudioOffer;

/// Deux invités qui s'appellent en même temps : une seule des deux offres reste.
bool keepsOwnOffer(String me, String other) => me.compareTo(other) < 0;

class GroupCallSessionPage extends StatefulWidget {
  final String conversationId;
  final String conversationTitle;
  final String callId;
  final bool outgoing;
  final List<String> targetUserIds;
  final Map<String, dynamic>? incomingInvite;
  final bool startWithScreenShare;

  /// Appel sans caméra. Un invité le reconnaît à l'offre reçue.
  final bool audioOnly;

  const GroupCallSessionPage({
    super.key,
    required this.conversationId,
    required this.conversationTitle,
    required this.callId,
    required this.outgoing,
    this.targetUserIds = const [],
    this.incomingInvite,
    this.startWithScreenShare = false,
    this.audioOnly = false,
  });

  @override
  State<GroupCallSessionPage> createState() => _GroupCallSessionPageState();
}

class _GroupCallSessionPageState extends State<GroupCallSessionPage> {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, RTCVideoRenderer> _remoteRenderers = {};
  final Map<String, Future<void>> _rendererInitializations = {};
  final List<RealtimeChannel> _inviteChannels = [];
  RealtimeChannel? _signalChannel;
  MediaStream? _cameraStream;
  MediaStream? _screenStream;
  bool _initialized = false;
  bool _microphoneOn = true;
  bool _cameraOn = true;
  bool _sharingScreen = false;
  bool _ended = false;
  bool _exitNotified = false;
  bool _allowPop = false;
  bool _leaving = false;
  CallPhase _phase = CallPhase.prepare;
  DateTime? _since;
  Timer? _progress, _limit, _leave;
  bool _soundOn = true;
  late bool _speaker = !_audio;
  String _status = 'Connexion à la réunion…';
  String? _error;

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final Map<String, String> _names = {};

  late final bool _audio = widget.outgoing
      ? widget.audioOnly
      : isAudioOffer(
          widget.incomingInvite?['offer'] is Map
              ? Map<String, dynamic>.from(
                  widget.incomingInvite!['offer'] as Map,
                )
              : null,
        );

  Map<String, dynamic> get _wants => {
    'offerToReceiveAudio': 1,
    'offerToReceiveVideo': _audio ? 0 : 1,
  };

  String get _userId => supabase.auth.currentUser!.id;
  String get _topic => 'colombe-call-${widget.conversationId}-${widget.callId}';

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
    unawaited(_loadNames());
  }

  /// Un seul endroit décide de l'étape et du son.
  void _go(CallPhase next) {
    if (_phase.done || _phase == next || _leaving) return;
    if (next == CallPhase.ringing && _phase != CallPhase.calling) return;
    if (next == CallPhase.calling && _phase != CallPhase.prepare) return;
    _phase = next;
    switch (next) {
      case CallPhase.calling:
        unawaited(CallSounds.play(CallSound.recherche, speaker: _speaker));
        _progress = Timer.periodic(
          const Duration(seconds: 2),
          (_) => unawaited(_askProgress()),
        );
        _limit = Timer(const Duration(seconds: 68), () {
          unawaited(RingService.done(widget.callId));
          _stopWaiting();
          if (mounted) {
            setState(() => _status = 'Personne n’a encore répondu.');
          }
        });
      case CallPhase.ringing:
        unawaited(CallSounds.play(CallSound.sonne, speaker: _speaker));
      case CallPhase.connected:
        _since ??= DateTime.now();
        _stopWaiting(keepAsking: true);
      default:
        if (next.done) {
          _stopWaiting();
          unawaited(CallSounds.play(CallSound.fin, speaker: _speaker));
          _leave = Timer(const Duration(milliseconds: 1800), () {
            if (mounted) unawaited(_endCall());
          });
        }
    }
    if (mounted) setState(() {});
  }

  void _stopWaiting({bool keepAsking = false}) {
    _progress?.cancel();
    if (!keepAsking) _limit?.cancel();
    unawaited(CallSounds.stop().then((_) => _soundPath()));
  }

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
    if (state == null || !mounted || _phase.index > CallPhase.ringing.index) {
      return;
    }
    if (state.rang == 0) return;
    _go(CallPhase.ringing);
    setState(
      () => _status = state.total == 1
          ? 'Ça sonne…'
          : 'Ça sonne chez ${state.rang} personne${state.rang > 1 ? 's' : ''} sur ${state.total}…',
    );
  }

  Future<void> _toggleSound() async {
    if (_android) {
      setState(() => _speaker = !_speaker);
      await CallSounds.speaker(_speaker);
      return _soundPath();
    }
    setState(() => _soundOn = !_soundOn);
    for (final renderer in _remoteRenderers.values) {
      for (final track
          in renderer.srcObject?.getAudioTracks() ??
              const <MediaStreamTrack>[]) {
        track.enabled = _soundOn;
      }
    }
  }

  Future<void> _loadNames() async {
    try {
      final members = await supabase
          .from('conversation_members')
          .select('user_id')
          .eq('conversation_id', widget.conversationId);
      final rows = await supabase
          .from('profiles')
          .select('id, display_name')
          .inFilter('id', [for (final m in members) m['user_id'].toString()]);
      if (!mounted) return;
      setState(() {
        for (final r in rows) {
          final name = r['display_name']?.toString().trim() ?? '';
          if (name.isNotEmpty) _names[r['id'].toString()] = name;
        }
      });
    } catch (_) {
      // Sans les noms, l'appel marche quand même.
    }
  }

  Future<void> _initialize() async {
    try {
      await _localRenderer.initialize();
      _cameraStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': _audio
            ? false
            : {'facingMode': 'user', 'width': 1280, 'height': 720},
      });
      _localRenderer.srcObject = _cameraStream;
      unawaited(_soundPath());
      await _registerCallParticipant();

      _signalChannel = supabase.channel(
        _topic,
        opts: const RealtimeChannelConfig(private: true),
      )..onBroadcast(event: 'signal', callback: _onSignal);
      final ready = Completer<void>();
      _signalChannel!.subscribe((status, error) {
        if (status == RealtimeSubscribeStatus.subscribed &&
            !ready.isCompleted) {
          ready.complete();
        } else if (error != null && !ready.isCompleted) {
          ready.completeError(error);
        }
      });
      await ready.future.timeout(const Duration(seconds: 15));

      if (mounted) setState(() => _initialized = true);

      if (widget.outgoing) {
        await _startGroupCall();
      } else {
        await _joinGroupCall();
      }
      if (widget.startWithScreenShare && widget.outgoing && mounted) {
        await _toggleScreenShare();
      }
    } catch (_) {
      _stopWaiting();
      if (mounted) {
        setState(
          () => _error = 'La réunion ne passe pas. Vérifie ta connexion, puis l’accès au micro et à la caméra.',
        );
      }
    }
  }

  Future<void> _registerCallParticipant() async {
    final operation = widget.outgoing ? 'start_group_call' : 'join_group_call';
    await supabase.rpc(
      operation,
      params: widget.outgoing
          ? {
              'p_conversation_id': widget.conversationId,
              'p_call_id': widget.callId,
              'p_invitee_ids': widget.targetUserIds,
            }
          : {
              'p_conversation_id': widget.conversationId,
              'p_call_id': widget.callId,
            },
    );
  }

  Future<RTCPeerConnection> _createPeer(String remoteUserId) async {
    final current = _peers[remoteUserId];
    if (current != null) return current;
    final peer = await createPeerConnection({
      'iceServers': await _loadIceServers(),
      'sdpSemantics': 'unified-plan',
    });
    _peers[remoteUserId] = peer;
    for (final track in _cameraStream!.getTracks()) {
      await peer.addTrack(track, _cameraStream!);
    }
    peer.onTrack = (event) => _onRemoteTrack(remoteUserId, event);
    peer.onConnectionState = (state) {
      if (!mounted) return;
      setState(() {
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          _go(CallPhase.connected);
          _status = '${_audio ? 'Appel' : 'Réunion'} en cours';
        } else if (state ==
            RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          _status = 'Une personne n’a pas pu être reliée : son réseau bloque l’appel.';
        }
      });
    };
    return peer;
  }

  void _onRemoteTrack(String userId, RTCTrackEvent event) {
    if (event.streams.isEmpty) return;
    unawaited(() async {
      final renderer = _remoteRenderers[userId] ?? RTCVideoRenderer();
      _remoteRenderers[userId] = renderer;
      final initialized = _rendererInitializations.putIfAbsent(
        userId,
        renderer.initialize,
      );
      await initialized;
      renderer.srcObject = event.streams.first;
      if (mounted) setState(() {});
    }());
  }

  Future<List<Map<String, dynamic>>> _loadIceServers() async {
    try {
      final response = await supabase.functions.invoke(
        'colombe-turn-credentials',
      );
      final data = response.data;
      final servers = data is Map ? data['iceServers'] : null;
      if (servers is List && servers.isNotEmpty) {
        return servers
            .whereType<Map>()
            .map((server) => Map<String, dynamic>.from(server))
            .toList(growable: false);
      }
    } catch (_) {
      // STUN provides connectivity on compatible networks until TURN is configured.
    }
    return const [
      {'urls': 'stun:stun.l.google.com:19302'},
    ];
  }

  Future<void> _startGroupCall() async {
    if (widget.targetUserIds.isEmpty || widget.targetUserIds.length > 3) {
      throw ArgumentError('Une réunion COLOMBE accepte 1 à 3 invités.');
    }
    if (mounted) setState(() => _status = 'Envoi des invitations…');
    var sent = 0;
    for (final targetId in widget.targetUserIds) {
      final peer = await _createPeer(targetId);
      final offer = await peer.createOffer(_wants);
      await peer.setLocalDescription(offer);
      await _waitForIceGathering(peer);
      final localOffer = await peer.getLocalDescription();
      if (localOffer?.sdp == null) throw StateError('Offre WebRTC manquante.');
      await _sendInvite(targetId, {
        'call_id': widget.callId,
        'conversation_id': widget.conversationId,
        'conversation_title': widget.conversationTitle,
        'from_user_id': _userId,
        'host_user_id': _userId,
        'group_call': true,
        'offer': {'type': localOffer!.type, 'sdp': localOffer.sdp},
      });
      sent++;
      if (mounted && !_ended && _phase.index < CallPhase.ringing.index) {
        _go(CallPhase.calling);
        setState(
          () => _status = sent == 1
              ? 'On cherche son téléphone…'
              : 'On cherche $sent téléphones…',
        );
      }
    }
  }

  Future<void> _sendInvite(String targetId, Map<String, dynamic> invite) async {
    final problem = await RingService.ring(
      conversation: widget.conversationId,
      callId: widget.callId,
      target: targetId,
      offer: Map<String, dynamic>.from(invite['offer'] as Map),
      group: true,
    );
    final channel = supabase.channel(
      'colombe-invite-${widget.conversationId}-$targetId',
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
    _inviteChannels.add(channel);
    try {
      await ready.future.timeout(const Duration(seconds: 15));
      await channel.sendBroadcastMessage(event: 'call-invite', payload: invite);
    } catch (_) {
      // Le serveur a déjà fait sonner le téléphone.
      if (problem != null) rethrow;
    }
    await supabase.removeChannel(channel);
    _inviteChannels.remove(channel);
  }

  Future<void> _joinGroupCall() async {
    final invite = widget.incomingInvite;
    final hostId =
        invite?['host_user_id']?.toString() ??
        invite?['from_user_id']?.toString();
    final description = invite?['offer'];
    if (hostId == null ||
        description is! Map ||
        description['sdp'] is! String) {
      throw StateError('Invitation de réunion invalide.');
    }
    final peer = await _createPeer(hostId);
    await peer.setRemoteDescription(
      RTCSessionDescription(
        description['sdp'] as String,
        description['type']?.toString() ?? 'offer',
      ),
    );
    final answer = await peer.createAnswer(_wants);
    await peer.setLocalDescription(answer);
    await _waitForIceGathering(peer);
    final localAnswer = await peer.getLocalDescription();
    if (localAnswer?.sdp == null) throw StateError('Réponse WebRTC manquante.');
    await _sendSignal({
      'type': 'answer',
      'call_id': widget.callId,
      'to_user_id': hostId,
      'sdp': localAnswer!.sdp,
      'description_type': localAnswer.type,
    });
    if (mounted) setState(() => _status = 'Connexion à l’hôte de la réunion…');
    // Les invités déjà là répondent par une offre : chacun entend tout le monde.
    await _sendSignal({'type': 'hello', 'call_id': widget.callId});
  }

  Future<void> _offerTo(String userId) async {
    if (_peers.containsKey(userId) || _peers.length >= 3) return;
    final peer = await _createPeer(userId);
    await peer.setLocalDescription(await peer.createOffer(_wants));
    await _waitForIceGathering(peer);
    if (!identical(_peers[userId], peer)) return;
    final local = await peer.getLocalDescription();
    if (local?.sdp == null) return;
    await _sendSignal({
      'type': 'offer',
      'call_id': widget.callId,
      'to_user_id': userId,
      'sdp': local!.sdp,
      'description_type': local.type,
    });
  }

  Future<void> _acceptOffer(String userId, Map<String, dynamic> signal) async {
    if (signal['sdp'] is! String) return;
    if (_peers.containsKey(userId)) {
      if (keepsOwnOffer(_userId, userId)) return;
      await _removePeer(userId);
    }
    if (_peers.length >= 3) return;
    final peer = await _createPeer(userId);
    await peer.setRemoteDescription(
      RTCSessionDescription(signal['sdp'] as String, 'offer'),
    );
    await peer.setLocalDescription(await peer.createAnswer(_wants));
    await _waitForIceGathering(peer);
    final local = await peer.getLocalDescription();
    if (local?.sdp == null) return;
    await _sendSignal({
      'type': 'answer',
      'call_id': widget.callId,
      'to_user_id': userId,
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
      await gathered.future.timeout(const Duration(seconds: 12));
    } on TimeoutException {
      // Use the candidates gathered so far; TURN improves coverage behind NATs.
    }
  }

  void _onSignal(Map<String, dynamic> raw) {
    final signal = callSignal(raw);
    if (signal['call_id']?.toString() != widget.callId ||
        signal['from_user_id']?.toString() == _userId ||
        (signal['to_user_id'] != null &&
            signal['to_user_id'].toString() != _userId)) {
      return;
    }
    unawaited(
      _handleSignal(signal).catchError((Object _) {
        if (mounted) {
          setState(() => _status = 'Connexion à un participant impossible.');
        }
      }),
    );
  }

  Future<void> _handleSignal(Map<String, dynamic> signal) async {
    final senderId = signal['from_user_id']?.toString();
    if (senderId == null) return;
    switch (signal['type']) {
      case 'hello':
        // L'hôte est déjà relié à chaque invité.
        if (!widget.outgoing) await _offerTo(senderId);
        break;
      case 'offer':
        if (!widget.outgoing) await _acceptOffer(senderId, signal);
        break;
      case 'answer':
        if (signal['sdp'] is! String) return;
        final peer = _peers[senderId];
        if (peer == null || await peer.getRemoteDescription() != null) return;
        await peer.setRemoteDescription(
          RTCSessionDescription(
            signal['sdp'] as String,
            signal['description_type']?.toString() ?? 'answer',
          ),
        );
        if (mounted) {
          setState(() => _status = 'Un participant a rejoint la réunion.');
        }
        break;
      case 'decline':
      case 'leave':
        if (senderId ==
            (widget.incomingInvite?['host_user_id'] ??
                widget.incomingInvite?['from_user_id'])) {
          _ended = true;
          _status = 'L’hôte a terminé la réunion.';
          _go(CallPhase.over);
          await _closeMedia();
        } else {
          await _removePeer(senderId);
          if (mounted) {
            setState(() => _status = 'Un participant a quitté la réunion.');
          }
        }
        break;
      case 'hand':
        if (mounted) {
          setState(
            () => signal['up'] == true
                ? _hands.add(senderId)
                : _hands.remove(senderId),
          );
        }
        break;
      case 'end':
        _ended = true;
        _status = 'La réunion est terminée.';
        _go(CallPhase.over);
        await _closeMedia();
        await _leaveBackendSession();
        break;
    }
  }

  final Set<String> _hands = {};

  Future<void> _toggleHand() async {
    final up = !_hands.contains(_userId);
    setState(() => up ? _hands.add(_userId) : _hands.remove(_userId));
    try {
      await _sendSignal({'type': 'hand', 'call_id': widget.callId, 'up': up});
    } catch (_) {
      if (mounted) setState(() => _hands.remove(_userId));
    }
  }

  Future<void> _sendSignal(Map<String, dynamic> signal) async {
    final channel = _signalChannel;
    if (channel == null) throw StateError('Salon de réunion déconnecté.');
    await sendCallSignal(channel, signal);
  }

  Future<void> _removePeer(String userId) async {
    final peer = _peers.remove(userId);
    try {
      await peer?.close();
    } catch (_) {}
    final renderer = _remoteRenderers.remove(userId);
    _rendererInitializations.remove(userId);
    if (renderer != null) await renderer.dispose();
    if (mounted) setState(() {});
  }

  Future<void> _toggleMicrophone() async {
    final tracks =
        _cameraStream?.getAudioTracks() ?? const <MediaStreamTrack>[];
    if (tracks.isEmpty) return;
    tracks.first.enabled = !tracks.first.enabled;
    if (mounted) setState(() => _microphoneOn = tracks.first.enabled);
  }

  Future<void> _toggleCamera() async {
    final tracks =
        _cameraStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (tracks.isEmpty) return;
    tracks.first.enabled = !tracks.first.enabled;
    if (mounted) setState(() => _cameraOn = tracks.first.enabled);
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
      final tracks = stream.getVideoTracks();
      if (tracks.isEmpty) {
        await ScreenShare.close(stream);
        return;
      }
      final screenTrack = tracks.first;
      for (final peer in _peers.values) {
        for (final sender in await peer.getSenders()) {
          if (sender.track?.kind == 'video') {
            await sender.replaceTrack(screenTrack);
          }
        }
      }
      _screenStream = stream;
      _localRenderer.srcObject = stream;
      if (mounted) setState(() => _sharingScreen = true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(screenProblem(error))));
      }
    }
  }

  Future<void> _restoreCamera() async {
    final tracks =
        _cameraStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (tracks.isEmpty) return;
    for (final peer in _peers.values) {
      for (final sender in await peer.getSenders()) {
        if (sender.track?.kind == 'video') {
          await sender.replaceTrack(tracks.first);
        }
      }
    }
    await ScreenShare.close(_screenStream);
    _screenStream = null;
    _localRenderer.srcObject = _cameraStream;
    if (mounted) setState(() => _sharingScreen = false);
  }

  Future<void> _notifyExit() async {
    if (_exitNotified) return;
    _exitNotified = true;
    try {
      if (widget.outgoing) {
        unawaited(RingService.done(widget.callId));
        await _sendSignal({'type': 'end', 'call_id': widget.callId});
      } else {
        // Tout le monde doit savoir que je pars, pas seulement l'hôte.
        await _sendSignal({'type': 'leave', 'call_id': widget.callId});
      }
    } catch (_) {
      // Local call teardown remains available if signaling is offline.
    }
    await _leaveBackendSession();
  }

  Future<void> _leaveBackendSession() async {
    try {
      await supabase.rpc(
        'leave_group_call',
        params: {
          'p_conversation_id': widget.conversationId,
          'p_call_id': widget.callId,
        },
      );
    } catch (_) {
      // Expired sessions are ignored by Realtime and can be cleaned later.
    }
  }

  Future<void> _endCall() async {
    if (_leaving) return;
    _leaving = true;
    _stopWaiting();
    await _notifyExit();
    if (mounted) {
      setState(() => _allowPop = true);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _closeMedia() async {
    for (final peer in _peers.values) {
      try {
        await peer.close();
      } catch (_) {}
    }
    _peers.clear();
    for (final renderer in _remoteRenderers.values) {
      try {
        await renderer.dispose();
      } catch (_) {}
    }
    _remoteRenderers.clear();
    _rendererInitializations.clear();
    try {
      await ScreenShare.close(_screenStream);
      await _cameraStream?.dispose();
    } catch (_) {}
    _screenStream = null;
    _cameraStream = null;
    _localRenderer.srcObject = null;
  }

  @override
  void dispose() {
    for (final timer in [_progress, _limit, _leave]) {
      timer?.cancel();
    }
    if (!_phase.done) unawaited(CallSounds.stop());
    if (!_ended) unawaited(_notifyExit());
    unawaited(_disposeResources());
    super.dispose();
  }

  Future<void> _disposeResources() async {
    await _closeMedia();
    final channel = _signalChannel;
    if (channel != null) await supabase.removeChannel(channel);
    for (final inviteChannel in _inviteChannels) {
      await supabase.removeChannel(inviteChannel);
    }
    await _localRenderer.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_endCall());
    },
    child: CallStage(
      top: _remoteRenderers.isEmpty ? null : _top(),
      body: _error != null || _remoteRenderers.isEmpty
          ? CallPerson(
              name: widget.conversationTitle,
              phase: _error == null ? _phase : CallPhase.failed,
              words: _error == null ? _status : null,
              hint: _error,
              group: true,
            )
          : LayoutBuilder(
              builder: (context, box) {
                final tiles = [
                  for (final MapEntry(key: id, value: renderer)
                      in _remoteRenderers.entries)
                    _videoTile(
                      renderer,
                      _hands.contains(id)
                          ? '✋ ${_names[id] ?? 'Participant'}'
                          : _names[id] ?? 'Participant',
                    ),
                  _videoTile(
                    _localRenderer,
                    _hands.contains(_userId) ? '✋ Vous' : 'Vous',
                    mirror: !_sharingScreen,
                  ),
                ];
                // Tout le monde tient à l'écran, sans défiler.
                final columns = box.maxWidth > box.maxHeight
                    ? (tiles.length > 3 ? 2 : tiles.length)
                    : (tiles.length > 2 ? 2 : 1);
                final rows = (tiles.length / columns).ceil();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Column(
                    children: [
                      for (var row = 0; row < rows; row++)
                        Expanded(
                          child: Row(
                            children: [
                              for (final tile
                                  in tiles.skip(row * columns).take(columns))
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.all(5),
                                    child: tile,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
      panel: _error != null
          ? CallPanel([
              CallButton(
                Icons.close_rounded,
                'Fermer',
                () => unawaited(_endCall()),
              ),
            ])
          : CallPanel(compact: _remoteRenderers.isNotEmpty, [
              CallButton(
                _android || _soundOn
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                _android
                    ? 'Haut-parleur'
                    : _soundOn
                    ? 'Couper le son'
                    : 'Remettre le son',
                () => unawaited(_toggleSound()),
                on: _android ? _speaker : !_soundOn,
              ),
              if (!_audio)
                CallButton(
                  _cameraOn
                      ? Icons.videocam_rounded
                      : Icons.videocam_off_rounded,
                  _cameraOn ? 'Couper la vidéo' : 'Activer la vidéo',
                  _initialized ? () => unawaited(_toggleCamera()) : null,
                  on: _cameraOn,
                ),
              CallButton(
                _microphoneOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                _microphoneOn ? 'Couper le micro' : 'Remettre le micro',
                _initialized ? () => unawaited(_toggleMicrophone()) : null,
                on: !_microphoneOn,
              ),
              CallButton(
                Icons.back_hand_rounded,
                _hands.contains(_userId) ? 'Baisser la main' : 'Lever la main',
                _initialized ? () => unawaited(_toggleHand()) : null,
                on: _hands.contains(_userId),
              ),
              if (!_audio)
                CallButton(
                  _sharingScreen
                      ? Icons.stop_screen_share_rounded
                      : Icons.screen_share_rounded,
                  _sharingScreen ? 'Arrêter l’écran' : 'Partager l’écran',
                  _initialized ? () => unawaited(_toggleScreenShare()) : null,
                  on: _sharingScreen,
                ),
              CallButton(
                Icons.call_end_rounded,
                'Raccrocher',
                () => unawaited(_endCall()),
                color: CallButton.red,
              ),
            ]),
    ),
  );

  Widget _top() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
    child: Column(
      children: [
        Text(
          widget.conversationTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                _status,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_since != null) ...[
              const SizedBox(width: 10),
              CallTimer(
                _since!,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ],
        ),
      ],
    ),
  );

  Widget _videoTile(
    RTCVideoRenderer renderer,
    String title, {
    bool mirror = false,
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(26),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Container(
          color: const Color(0x8F0B1230),
          alignment: Alignment.center,
          child: renderer.srcObject == null
              ? const Icon(Icons.person, color: Colors.white70, size: 64)
              : RTCVideoView(renderer, mirror: mirror),
        ),
        // La vue reste dessous : elle porte aussi le son.
        if (_audio)
          Container(
            color: const Color(0x8F0B1230),
            alignment: Alignment.center,
            child: ColombeAvatar(
              name: title.replaceFirst('✋ ', ''),
              radius: 40,
            ),
          ),
        Positioned(
          left: 10,
          bottom: 10,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xB3080B22),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                title,
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
