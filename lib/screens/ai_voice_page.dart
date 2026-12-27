import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../services/colombe_ai_service.dart';
import '../services/voice_player.dart';
import '../utils/ui_helpers.dart';
import '../widgets/guide_card.dart';
import '../widgets/nuit.dart';
import '../widgets/voice_orb.dart';

/// Choisir la voix de l'assistant. Rend la voix gardée, ou null.
Future<AiVoice?> pickAiVoice(BuildContext context) async {
  final current = await AiVoiceService.chosen();
  if (!context.mounted) return null;
  final voice = await showModalBottomSheet<AiVoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const GlowTitle('Voix de l’assistant', size: 20),
            const SizedBox(height: 10),
            for (final (i, voice) in AiVoiceService.voices.indexed) ...[
              if (i == 0 || AiVoiceService.voices[i - 1].group != voice.group)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 0, 6),
                    child: Text(
                      voice.group,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              GlowRow(
                icon: Icons.graphic_eq_rounded,
                color: Nuit.at(i * 2),
                title: voice.name,
                subtitle: voice.about,
                trailing: Icon(
                  voice.id == current.id
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  color: Nuit.aqua,
                ),
                onTap: () => Navigator.pop(context, voice),
              ),
            ],
            const Text(
              'Ce sont des voix d’intelligence artificielle, en français de France. Aucune n’est celle d’une vraie personne ou d’un vrai enfant.',
              style: TextStyle(fontSize: 12, color: Nuit.soft),
            ),
          ],
        ),
      ),
    ),
  );
  if (voice != null) await AiVoiceService.choose(voice);
  return voice;
}

/// Vrai quand COLOMBE a compris qu'on lui dit au revoir.
bool saysGoodbye(Map<String, dynamic> event) {
  final response = event['response'];
  final output = response is Map ? response['output'] : null;
  return output is List &&
      output.any(
        (item) => item is Map && item['name'] == 'terminer_conversation',
      );
}

/// Les guides que COLOMBE veut montrer pendant qu'elle parle.
List<({String call, String guide})> guidesAsked(Map<String, dynamic> event) {
  final response = event['response'];
  final output = response is Map ? response['output'] : null;
  return [
    if (output is List)
      for (final item in output)
        if (item is Map && item['name'] == 'montrer_guide')
          (
            call: item['call_id'].toString(),
            guide:
                RegExp(r'"guide"\s*:\s*"([a-z]+)"')
                    .firstMatch('${item['arguments']}')
                    ?.group(1) ??
                '',
          ),
  ];
}

/// Parler avec COLOMBE à voix haute, en direct. On peut la couper à tout moment,
/// et un « au revoir » ferme la page.
class AiVoicePage extends StatefulWidget {
  const AiVoicePage({super.key});

  @override
  State<AiVoicePage> createState() => _AiVoicePageState();
}

class _AiVoicePageState extends State<AiVoicePage> {
  final _level = ValueNotifier<double>(0);
  final _speaker = RTCVideoRenderer();
  RTCPeerConnection? _peer;
  RTCDataChannel? _events;
  MediaStream? _micro;
  Timer? _meter;
  Timer? _clock;
  Timer? _farewell;
  VoiceMood _mood = VoiceMood.connecting;
  AiVoice _voice = AiVoiceService.voices.first;
  Duration _left = const Duration(minutes: 5);
  String _words = '';
  String? _guide;
  String? _problem;
  bool _muted = false;
  bool _started = false;
  bool _rendererReady = false;
  int _attempt = 0;
  bool _goodbye = false;

  /// La page s'ouvre après un geste ou un appel : la conversation commence aussitôt.
  @override
  void initState() {
    super.initState();
    unawaited(Future.microtask(_start));
  }

  @override
  void dispose() {
    _attempt++;
    unawaited(_close());
    if (_rendererReady) unawaited(_speaker.dispose());
    _level.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    _meter?.cancel();
    _clock?.cancel();
    _farewell?.cancel();
    final events = _events, peer = _peer, micro = _micro;
    _events = null;
    _peer = null;
    _micro = null;
    try {
      if (_rendererReady) _speaker.srcObject = null;
      for (final track in micro?.getTracks() ?? <MediaStreamTrack>[]) {
        await track.stop();
      }
      await micro?.dispose();
      await events?.close();
      await peer?.close();
    } catch (_) {
      // Déjà fermé.
    }
  }

  Future<void> _start() async {
    final attempt = ++_attempt;
    await _close();
    if (!mounted || attempt != _attempt) return;
    setState(() {
      _started = true;
      _problem = null;
      _words = '';
      _guide = null;
      _muted = false;
      _goodbye = false;
      _mood = VoiceMood.connecting;
    });
    bool gone() => !mounted || attempt != _attempt;
    try {
      await VoicePlayer.instance.stop();
      _voice = await AiVoiceService.chosen();
      if (!_rendererReady) {
        await _speaker.initialize();
        _rendererReady = true;
      }
      if (gone()) return;
      final MediaStream micro;
      try {
        micro = await navigator.mediaDevices.getUserMedia({
          'audio': {
            'echoCancellation': true,
            'noiseSuppression': true,
            'autoGainControl': true,
          },
          'video': false,
        });
      } catch (_) {
        throw const _VoiceProblem(
          'Autorise le micro pour parler avec COLOMBE.',
        );
      }
      if (gone()) {
        for (final track in micro.getTracks()) {
          await track.stop();
        }
        return;
      }
      _micro = micro;
      final peer = _peer = await createPeerConnection({
        'sdpSemantics': 'unified-plan',
      });
      for (final track in micro.getAudioTracks()) {
        await peer.addTrack(track, micro);
      }
      peer.onTrack = (event) {
        if (!gone() && event.streams.isNotEmpty) {
          _speaker.srcObject = event.streams.first;
        }
      };
      peer.onConnectionState = (state) {
        if (gone()) return;
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          _stop('La connexion est coupée.');
        }
      };
      final events = _events = await peer.createDataChannel(
        'oai-events',
        RTCDataChannelInit(),
      );
      events.onMessage = (message) {
        if (!gone() && !message.isBinary) _onEvent(message.text);
      };
      events.onDataChannelState = (state) {
        if (gone() || state != RTCDataChannelState.RTCDataChannelOpen) return;
        _setMood(VoiceMood.thinking);
        // COLOMBE dit bonjour la première.
        events.send(
          RTCDataChannelMessage(
            jsonEncode({
              'type': 'response.create',
              'response': {
                'instructions': 'Dis seulement « Oui, je t’écoute » ou une phrase aussi courte et chaleureuse.',
              },
            }),
          ),
        );
      };
      await peer.setLocalDescription(
        await peer.createOffer({'offerToReceiveAudio': 1}),
      );
      final offer = (await peer.getLocalDescription())?.sdp;
      if (offer == null) throw StateError('offre');
      final session = await AiVoiceService.open(offer, _voice);
      if (gone()) return;
      await peer.setRemoteDescription(
        RTCSessionDescription(session.sdp, 'answer'),
      );
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await Helper.setSpeakerphoneOn(true);
      }
      if (gone()) return;
      _left = session.limit;
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (gone()) return;
        setState(() => _left -= const Duration(seconds: 1));
        if (_left <= Duration.zero) {
          _stop('Cette conversation est finie. Tu peux en ouvrir une autre.');
        }
      });
      _meter = Timer.periodic(
        const Duration(milliseconds: 140),
        (_) => unawaited(_measure(peer)),
      );
    } on _VoiceProblem catch (problem) {
      if (!gone()) _stop(problem.text);
    } catch (error) {
      if (!gone()) {
        _stop(
          '$error'.contains('daily_limit_reached')
              ? 'Tu as utilisé ton temps de conversation du jour. Reviens demain, ou écris ta question.'
              : 'COLOMBE ne peut pas parler pour le moment. Vérifie la connexion puis réessaie.',
        );
      }
    }
  }

  void _stop(String message) {
    _attempt++;
    unawaited(_close());
    _level.value = 0;
    setState(() {
      _problem = message;
      _mood = VoiceMood.paused;
    });
  }

  /// On laisse finir le petit mot d'adieu, puis on ferme.
  void _leave(Duration wait) {
    _farewell?.cancel();
    _farewell = Timer(wait, () {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.pop(context, true);
      }
    });
  }

  /// Affiche le guide. Si COLOMBE n'a rien dit, elle commente ce qu'on voit.
  void _show(Map<String, dynamic> event) {
    final asked = guidesAsked(event);
    if (asked.isEmpty) return;
    setState(() => _guide = asked.last.guide);
    void send(Map<String, dynamic> message) =>
        _events?.send(RTCDataChannelMessage(jsonEncode(message)));
    for (final item in asked) {
      send({
        'type': 'conversation.item.create',
        'item': {
          'type': 'function_call_output',
          'call_id': item.call,
          'output': 'Le guide est affiché sous les yeux de la personne.',
        },
      });
    }
    final output = (event['response'] as Map)['output'] as List;
    if (!output.any((item) => item is Map && item['type'] == 'message')) {
      send({'type': 'response.create'});
    }
  }

  void _setMood(VoiceMood mood) {
    if (mounted && _mood != mood) setState(() => _mood = mood);
  }

  void _onEvent(String text) {
    final Map<String, dynamic> event;
    try {
      event = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (event['type']) {
      case 'input_audio_buffer.speech_started':
        _setMood(VoiceMood.listening);
      case 'input_audio_buffer.speech_stopped':
        _setMood(VoiceMood.thinking);
      case 'response.created':
        setState(() => _words = '');
      case 'response.output_audio_transcript.delta':
        setState(() {
          _words += event['delta']?.toString() ?? '';
          _mood = VoiceMood.speaking;
        });
      case 'output_audio_buffer.started':
        _setMood(VoiceMood.speaking);
      case 'output_audio_buffer.stopped' || 'output_audio_buffer.cleared':
        _setMood(_muted ? VoiceMood.paused : VoiceMood.listening);
        if (_goodbye) _leave(const Duration(milliseconds: 500));
      case 'response.done':
        _show(event);
        if (saysGoodbye(event)) {
          _goodbye = true;
          _leave(Duration(seconds: _mood == VoiceMood.speaking ? 7 : 2));
        }
        final response = event['response'];
        if (response is Map && response['status'] == 'failed') {
          _stop('COLOMBE ne peut pas répondre pour le moment. Réessaie.');
        }
    }
  }

  /// Le volume de celui qui parle fait onduler la colombe.
  Future<void> _measure(RTCPeerConnection peer) async {
    try {
      var loud = 0.0;
      for (final report in await peer.getStats()) {
        final wanted = _mood == VoiceMood.speaking
            ? report.type == 'inbound-rtp'
            : report.type == 'media-source';
        final value = report.values['audioLevel'];
        if (wanted && value != null) {
          loud = double.tryParse('$value') ?? loud;
        }
      }
      if (mounted && peer == _peer) {
        _level.value = (loud * 3.2).clamp(
          _mood == VoiceMood.speaking ? .25 : .05,
          1.0,
        );
      }
    } catch (_) {
      // Sans mesure, la colombe garde son mouvement doux.
    }
  }

  void _toggleMicro() {
    setState(() => _muted = !_muted);
    for (final track in _micro?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !_muted;
    }
    _setMood(_muted ? VoiceMood.paused : VoiceMood.listening);
  }

  Future<void> _changeVoice() async {
    final voice = await pickAiVoice(context);
    if (voice == null || !mounted) return;
    final changed = voice.id != _voice.id;
    setState(() => _voice = voice);
    // Une voix ne change pas au milieu d'une conversation : la nouvelle sert à la prochaine.
    if (changed && _peer != null) {
      showMsg(
        context,
        'La voix ${voice.name} parlera à la prochaine conversation.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = _started && _problem == null;
    final status = switch (_mood) {
      _ when _problem != null => _problem!,
      _ when !_started => 'Touche la colombe pour lui parler',
      VoiceMood.connecting => 'Connexion…',
      VoiceMood.listening => 'Je t’écoute',
      VoiceMood.thinking => 'Je réfléchis…',
      VoiceMood.speaking => 'Je parle · tu peux me couper',
      VoiceMood.paused => 'Micro coupé',
    };
    return Scaffold(
      appBar: AppBar(
        title: const GlowTitle('Parler à COLOMBE'),
        actions: [
          IconButton(
            tooltip: 'Choisir la voix',
            onPressed: _changeVoice,
            icon: const Icon(Icons.record_voice_over_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Le son de la réponse a besoin d'un lecteur, même invisible.
            if (_rendererReady && kIsWeb)
              SizedBox(width: 1, height: 1, child: RTCVideoView(_speaker)),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      Semantics(
                        button: !live,
                        label: live ? status : 'Commencer à parler',
                        child: GestureDetector(
                          onTap: live ? null : _start,
                          child: VoiceOrb(
                            mood: _started ? _mood : VoiceMood.listening,
                            level: _level,
                          ),
                        ),
                      ),
                      if (_guide case final guide?)
                        GuideCard(guide, key: ValueKey(guide), height: 260),
                      const SizedBox(height: 10),
                      Text(
                        status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _words.isNotEmpty ? _words : 'Dis « au revoir » pour terminer. Ta voix part chez l’assistant IA. COLOMBE ne l’enregistre pas. Évite les informations personnelles.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: _words.isEmpty ? 12 : 16,
                          color: _words.isEmpty ? Nuit.soft : Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
              child: live
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        RoundAction(
                          tooltip: _muted
                              ? 'Remettre le micro'
                              : 'Couper le micro',
                          icon: _muted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          color: _muted ? Nuit.orange : Nuit.violet,
                          size: 62,
                          onPressed: _mood == VoiceMood.connecting
                              ? null
                              : _toggleMicro,
                        ),
                        SizedBox(
                          width: 90,
                          child: Text(
                            '${_left.inMinutes}:${(_left.inSeconds % 60).toString().padLeft(2, '0')}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Nuit.soft),
                          ),
                        ),
                        RoundAction(
                          tooltip: 'Terminer',
                          icon: Icons.close_rounded,
                          color: Nuit.rouge,
                          size: 62,
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    )
                  : EnvolButton(
                      label: _problem == null
                          ? 'Commencer à parler'
                          : 'Réessayer',
                      onPressed: _start,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VoiceProblem implements Exception {
  const _VoiceProblem(this.text);
  final String text;
}
