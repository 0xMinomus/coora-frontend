import 'package:flutter/foundation.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import 'livekit_bridge.dart' deferred as bridge show LiveKitSession;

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

  dynamic _session;
  VoicePhase phase = VoicePhase.idle;
  String? workspaceId, workspaceName, error;
  bool micOn = true, micBlocked = false;

  bool get inCall => phase != VoicePhase.idle;

  List<VoicePeer> get peers {
    final s = _session;
    if (s == null) return const [];
    return s.peers(session.user?.displayName, micOn) as List<VoicePeer>;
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
      await bridge.loadLibrary();
      final t = await session.api.voiceToken(id);
      final live = await bridge.LiveKitSession.connect(
        t.url,
        t.token,
        onReconnecting: () => _set(VoicePhase.reconnecting),
        onReconnected: () => _set(VoicePhase.connected),
        onDisconnected: _teardown,
        onChanged: notifyListeners,
      );
      _session = live;
      phase = VoicePhase.connected;
      try {
        await live.setMicEnabled(true);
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
    final s = _session;
    if (s == null || s.hasLocal != true) return;
    final next = !micOn;
    try {
      await s.setMicEnabled(next);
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
    final s = _session;
    _session = null;
    await s?.dispose();
  }
}
