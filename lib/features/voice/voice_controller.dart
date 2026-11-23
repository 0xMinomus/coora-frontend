import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../core/api.dart';
import '../../core/session.dart';

enum VoicePhase { idle, connecting, connected, reconnecting }

class VoicePeer {
  VoicePeer(this.id, this.name, {this.muted = false, this.speaking = false});
  final String id, name;
  final bool muted, speaking;
}

/// Sesi voice hidup di luar halaman agar tetap tersambung saat pindah menu.
class VoiceController extends ChangeNotifier {
  VoiceController(this.session);
  final Session session;

  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _events;
  VoicePhase phase = VoicePhase.idle;
  String? workspaceId, workspaceName, error;
  bool micOn = true, micBlocked = false;

  bool get inCall => phase != VoicePhase.idle;

  List<VoicePeer> get peers {
    final room = _room;
    if (room == null) return const [];
    final me = room.localParticipant;
    return [
      if (me != null)
        VoicePeer(
          me.identity,
          session.user?.displayName ?? 'Kamu',
          muted: !micOn,
          speaking: me.isSpeaking,
        ),
      for (final p in room.remoteParticipants.values)
        VoicePeer(
          p.identity,
          p.name.isEmpty ? 'Anggota' : p.name,
          muted: p.isMuted,
          speaking: p.isSpeaking,
        ),
    ];
  }

  Future<void> join(String id, String name) async {
    if (workspaceId == id && inCall) return;
    if (inCall) await leave();
    workspaceId = id;
    workspaceName = name;
    error = null;
    micBlocked = false;
    micOn = true;
    phase = VoicePhase.connecting;
    notifyListeners();

    try {
      final t = await session.api.voiceToken(id);
      final room = lk.Room();
      final events = room.createListener();
      _room = room;
      _events = events;
      events
        ..on<lk.RoomReconnectingEvent>((_) => _set(VoicePhase.reconnecting))
        ..on<lk.RoomReconnectedEvent>((_) => _set(VoicePhase.connected))
        ..on<lk.RoomDisconnectedEvent>((_) => _teardown())
        ..on<lk.ParticipantConnectedEvent>((_) => notifyListeners())
        ..on<lk.ParticipantDisconnectedEvent>((_) => notifyListeners())
        ..on<lk.ActiveSpeakersChangedEvent>((_) => notifyListeners())
        ..on<lk.TrackMutedEvent>((_) => notifyListeners())
        ..on<lk.TrackUnmutedEvent>((_) => notifyListeners())
        ..on<lk.TrackSubscribedEvent>((_) => notifyListeners());
      await room.connect(t.url, t.token);
      // Dipanggil dari klik Gabung agar browser mengizinkan audio diputar.
      await room.startAudio();
      phase = VoicePhase.connected;
      try {
        await room.localParticipant?.setMicrophoneEnabled(true);
      } catch (_) {
        // Tetap bisa mendengar walau izin mikrofon ditolak.
        micBlocked = true;
        micOn = false;
      }
      notifyListeners();
    } catch (e) {
      final message = e is ApiError
          ? (e.code == 'livekit_unconfigured'
                ? 'Voice belum dikonfigurasi di server.'
                : e.message)
          : 'Gagal tersambung ke voice. Coba lagi.';
      await _cleanupServer(id);
      await _dispose();
      phase = VoicePhase.idle;
      workspaceId = null;
      error = message;
      notifyListeners();
    }
  }

  Future<void> toggleMic() async {
    final me = _room?.localParticipant;
    if (me == null) return;
    final next = !micOn;
    try {
      await me.setMicrophoneEnabled(next);
      micOn = next;
      micBlocked = false;
    } catch (_) {
      micOn = false;
      micBlocked = true;
    }
    notifyListeners();
  }

  Future<void> leave() async {
    final id = workspaceId;
    await _dispose();
    phase = VoicePhase.idle;
    workspaceId = null;
    notifyListeners();
    if (id != null) await _cleanupServer(id);
  }

  void _set(VoicePhase p) {
    phase = p;
    notifyListeners();
  }

  Future<void> _teardown() async {
    if (phase == VoicePhase.idle) return;
    await leave();
  }

  Future<void> _cleanupServer(String id) async {
    try {
      await session.api.voiceLeave(id);
    } on ApiError {
      // Server menutup peserta yang hilang saat sesi berikutnya.
    }
  }

  Future<void> _dispose() async {
    final room = _room;
    final events = _events;
    _room = null;
    _events = null;
    await events?.dispose();
    await room?.disconnect();
    await room?.dispose();
  }
}
