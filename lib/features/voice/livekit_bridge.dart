import 'package:livekit_client/livekit_client.dart' as lk;

import 'voice_controller.dart';

/// Pembungkus LiveKit agar pustaka WebRTC dimuat lazy saat voice dibuka.
class LiveKitSession {
  LiveKitSession._(this._room, this._events);
  final lk.Room _room;
  final lk.EventsListener<lk.RoomEvent> _events;

  static Future<LiveKitSession> connect(
    String url,
    String token, {
    required void Function() onReconnecting,
    required void Function() onReconnected,
    required void Function() onDisconnected,
    required void Function() onChanged,
  }) async {
    final room = lk.Room();
    final events = room.createListener();
    events
      ..on<lk.RoomReconnectingEvent>((_) => onReconnecting())
      ..on<lk.RoomReconnectedEvent>((_) => onReconnected())
      ..on<lk.RoomDisconnectedEvent>((_) => onDisconnected())
      ..on<lk.ParticipantConnectedEvent>((_) => onChanged())
      ..on<lk.ParticipantDisconnectedEvent>((_) => onChanged())
      ..on<lk.ActiveSpeakersChangedEvent>((_) => onChanged())
      ..on<lk.TrackMutedEvent>((_) => onChanged())
      ..on<lk.TrackUnmutedEvent>((_) => onChanged())
      ..on<lk.TrackSubscribedEvent>((_) => onChanged());
    await room.connect(url, token);
    await room.startAudio();
    return LiveKitSession._(room, events);
  }

  List<VoicePeer> peers(String? myName, bool micOn) {
    final me = _room.localParticipant;
    return [
      if (me != null)
        VoicePeer(
          me.identity,
          myName ?? 'Kamu',
          muted: !micOn,
          speaking: me.isSpeaking,
        ),
      for (final p in _room.remoteParticipants.values)
        VoicePeer(
          p.identity,
          p.name.isEmpty ? 'Anggota' : p.name,
          muted: p.isMuted,
          speaking: p.isSpeaking,
        ),
    ];
  }

  bool get hasLocal => _room.localParticipant != null;

  Future<void> setMicEnabled(bool enabled) async {
    await _room.localParticipant?.setMicrophoneEnabled(enabled);
  }

  Future<void> dispose() async {
    await _events.dispose();
    await _room.disconnect();
    await _room.dispose();
  }
}
