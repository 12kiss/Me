import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import 'screen_share.dart';

enum LiveState { joining, open, lost, closed }

/// Une salle de cours en direct. Le professeur montre et parle ; la classe
/// regarde, et ne parle que quand il donne le micro.
abstract class LiveClass extends ChangeNotifier {
  LiveState get state;

  /// Le droit de parler, donné par le serveur.
  bool get canTalk;
  bool get mic;
  bool get camera;
  bool get screen;

  /// Le navigateur attend parfois un geste avant de laisser sortir le son.
  bool get silent;

  /// Ce que le professeur montre : son écran d'abord, sinon sa caméra.
  Widget? view();

  Future<void> join(String url, String token);

  /// Passe dans une autre salle : un petit groupe, ou le retour au cours.
  Future<void> move(String url, String token) => join(url, token);
  Future<void> setMic(bool on);
  Future<void> setCamera(bool on);

  /// Faux si la personne a renoncé à partager.
  Future<bool> setScreen(BuildContext context, bool on);
  Future<void> hear();
  Future<void> leave();
}

class LiveKitClass extends LiveClass {
  final _room = lk.Room(
    roomOptions: const lk.RoomOptions(
      // Chacun ne reçoit que la taille qu'il affiche : moins de données.
      adaptiveStream: true,
      dynacast: true,
      defaultCameraCaptureOptions: lk.CameraCaptureOptions(
        params: lk.VideoParametersPresets.h540_169,
      ),
    ),
  );
  lk.EventsListener<lk.RoomEvent>? _events;
  LiveState _state = LiveState.joining;
  bool _gone = false, _moving = false;

  @override
  LiveState get state => _state;
  @override
  bool get canTalk => _me?.permissions.canPublish ?? false;
  @override
  bool get mic => _me?.isMicrophoneEnabled() ?? false;
  @override
  bool get camera => _me?.isCameraEnabled() ?? false;
  @override
  bool get screen => _me?.isScreenShareEnabled() ?? false;
  @override
  bool get silent => _state == LiveState.open && !_room.canPlaybackAudio;

  lk.LocalParticipant? get _me => _room.localParticipant;

  void _tell() {
    if (!_gone) notifyListeners();
  }

  void _become(LiveState state) {
    _state = state;
    _tell();
  }

  @override
  Future<void> join(String url, String token) async {
    _room.addListener(_tell);
    _events = _room.createListener()
      ..on<lk.RoomReconnectingEvent>((_) => _become(LiveState.lost))
      ..on<lk.RoomReconnectedEvent>((_) => _become(LiveState.open))
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (!_moving) _become(LiveState.closed);
      })
      ..on<lk.ParticipantPermissionsUpdatedEvent>((_) => _tell());
    await _room.connect(url, token);
    await ScreenShare.awake(true);
    _become(LiveState.open);
  }

  @override
  Future<void> move(String url, String token) async {
    _moving = true;
    _become(LiveState.joining);
    try {
      if (screen) {
        await _me?.setScreenShareEnabled(false);
        await ScreenShare.finish();
      }
      await _room.disconnect();
      await _room.connect(url, token);
      _become(LiveState.open);
    } catch (_) {
      _become(LiveState.closed);
      rethrow;
    } finally {
      _moving = false;
    }
  }

  @override
  Widget? view() {
    lk.VideoTrack? find(lk.TrackSource source) {
      for (final person in <lk.Participant?>[
        ..._room.remoteParticipants.values,
        _me,
      ]) {
        for (final sent
            in person?.videoTrackPublications ??
                const <lk.TrackPublication>[]) {
          final track = sent.track;
          if (sent.source == source && !sent.muted && track is lk.VideoTrack) {
            return track;
          }
        }
      }
      return null;
    }

    // Son propre écran montré chez soi ferait un miroir sans fin.
    final track =
        (screen ? null : find(lk.TrackSource.screenShareVideo)) ??
        find(lk.TrackSource.camera);
    return track == null
        ? null
        : lk.VideoTrackRenderer(track, key: ValueKey(track.sid));
  }

  @override
  Future<void> setMic(bool on) async {
    await _me?.setMicrophoneEnabled(on);
    _tell();
  }

  @override
  Future<void> setCamera(bool on) async {
    await _me?.setCameraEnabled(on);
    _tell();
  }

  @override
  Future<bool> setScreen(BuildContext context, bool on) async {
    if (!on) {
      await _me?.setScreenShareEnabled(false);
      await ScreenShare.finish();
      _tell();
      return true;
    }
    final source = await ScreenShare.prepare(context);
    if (source == null) return false;
    try {
      await _me?.setScreenShareEnabled(
        true,
        screenShareCaptureOptions: lk.ScreenShareCaptureOptions(
          sourceId: source.isEmpty ? null : source,
          maxFrameRate: 15,
        ),
      );
    } catch (_) {
      await ScreenShare.finish();
      rethrow;
    }
    _tell();
    return true;
  }

  @override
  Future<void> hear() async {
    await _room.startAudio();
    _tell();
  }

  @override
  Future<void> leave() async {
    _gone = true;
    try {
      if (screen) await ScreenShare.finish();
      await ScreenShare.awake(false);
      await _room.disconnect();
    } catch (_) {
      // Déjà fermé.
    }
    _room.removeListener(_tell);
    await _events?.dispose();
    await _room.dispose();
  }
}
