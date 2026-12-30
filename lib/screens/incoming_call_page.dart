import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/call_sounds.dart';
import '../services/notice_service.dart';
import '../services/ring_service.dart';
import '../widgets/call_stage.dart';

/// Quelqu'un m'appelle. Rend vrai si je réponds, faux si je refuse, et null si
/// l'appelant a raccroché ou si personne n'a répondu à temps.
class IncomingCallPage extends StatefulWidget {
  const IncomingCallPage({
    super.key,
    required this.callId,
    required this.conversationId,
    required this.title,
    required this.audio,
    this.group = false,
    this.photoUrl,
    this.design,
  });
  final String callId, conversationId, title;
  final bool audio, group;
  final String? photoUrl;
  final int? design;

  @override
  State<IncomingCallPage> createState() => _IncomingCallPageState();
}

class _IncomingCallPageState extends State<IncomingCallPage> {
  RealtimeChannel? _channel;
  Timer? _limit, _check;
  bool _known = false, _closing = false;

  @override
  void initState() {
    super.initState();
    NoticeService.answer.addListener(_answered);
    if (NoticeService.answer.value == widget.callId) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _answered());
    } else {
      unawaited(_sound());
    }
    unawaited(RingService.rang(widget.callId));
    // Le salon d'un groupe s'ouvre seulement à ceux qui ont répondu.
    if (!widget.group) _listen();
    _check = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_stillThere()),
    );
    _limit = Timer(const Duration(seconds: 72), () => _close(null));
  }

  /// Déjà accepté sur l'écran verrouillé.
  void _answered() {
    if (NoticeService.answer.value != widget.callId) return;
    NoticeService.answer.value = null;
    unawaited(_close(true));
  }

  Future<void> _sound() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      // La notification d'Android sonne et vibre selon le réglage du téléphone.
      try {
        if ((await NoticeService.permissions()).allowed) {
          await NoticeService.sync();
          return;
        }
      } catch (_) {
        // Alors COLOMBE sonne elle-même.
      }
    }
    if (mounted && !_closing) await CallSounds.play(CallSound.entrant);
  }

  void _listen() {
    final channel = _channel = supabase.channel(
      'colombe-call-${widget.conversationId}-${widget.callId}',
      opts: const RealtimeChannelConfig(private: true),
    );
    channel.onBroadcast(
      event: 'signal',
      callback: (raw) {
        final signal = callSignal(raw);
        if (signal['call_id']?.toString() == widget.callId &&
            signal['type'] == 'hangup') {
          _close(null);
        }
      },
    );
    channel.subscribe((status, _) {
      if (status != RealtimeSubscribeStatus.subscribed || _closing) return;
      unawaited(
        sendCallSignal(channel, {
          'type': 'ringing',
          'call_id': widget.callId,
        }).then((_) {}, onError: (Object _) {}),
      );
    });
  }

  /// L'invitation a disparu du serveur : l'appelant a raccroché, ou j'ai
  /// répondu sur un autre appareil.
  Future<void> _stillThere() async {
    try {
      final here = (await RingService.incoming()).any(
        (call) => call['call_id']?.toString() == widget.callId,
      );
      if (here) {
        _known = true;
      } else if (_known) {
        _close(null);
      }
    } catch (_) {
      // Une coupure de réseau n'arrête pas la sonnerie.
    }
  }

  Future<void> _close(bool? answer) async {
    if (_closing) return;
    _closing = true;
    _check?.cancel();
    _limit?.cancel();
    unawaited(CallSounds.stop());
    NoticeService.silence(widget.callId);
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      // L'écran d'appel ouvre le même salon juste après.
      try {
        await supabase
            .removeChannel(channel)
            .timeout(const Duration(seconds: 2));
      } catch (_) {
        // Le salon se ferme seul.
      }
    }
    if (mounted) Navigator.of(context).pop(answer);
  }

  @override
  void dispose() {
    NoticeService.answer.removeListener(_answered);
    _check?.cancel();
    _limit?.cancel();
    if (!_closing) unawaited(CallSounds.stop());
    final channel = _channel;
    if (channel != null) unawaited(supabase.removeChannel(channel));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_close(false));
    },
    child: CallStage(
      body: CallPerson(
        name: widget.title,
        phase: CallPhase.ringing,
        words: widget.group
            ? 'Réunion entrante'
            : widget.audio
            ? 'Appel audio entrant'
            : 'Appel vidéo entrant',
        photoUrl: widget.photoUrl,
        design: widget.design,
        group: widget.group,
      ),
      panel: CallPanel([
        CallButton(
          Icons.call_end_rounded,
          'Refuser',
          () => unawaited(_close(false)),
          color: CallButton.red,
        ),
        CallButton(
          widget.audio ? Icons.call_rounded : Icons.videocam_rounded,
          'Répondre',
          () => unawaited(_close(true)),
          color: CallButton.green,
        ),
      ]),
    ),
  );
}
