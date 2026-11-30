import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/api.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import 'livekit_bridge.dart';
import 'voice_music.dart';

export '../../core/models_collab.dart' show VoicePeer;
export 'voice_music.dart' show VoiceJamState, VoiceTrack;

enum VoicePhase { idle, connecting, connected, reconnecting }

/// Sesi voice hidup di luar halaman agar tetap tersambung saat pindah menu.
class VoiceController extends ChangeNotifier {
  VoiceController(this.session);
  final Session session;

  LiveKitSession? _session;
  VoicePhase phase = VoicePhase.idle;
  String? workspaceId, workspaceName, error;
  bool micOn = true, micBlocked = false, audioBlocked = false;
  VoiceJamState? jam;
  bool jamMuted = false;
  int jamSyncNonce = 0;
  int jamSeekNonce = 0;
  Timer? _jamRequestRetry;
  Timer? _jamRequestRetry2;
  Timer? _jamHeartbeat;
  Timer? _jamFollowUpSync;
  ({double? positionSec, int? playerState}) Function()? localJamPlayerReader;
  void Function(String workspaceId)? onPresenceDirty;
  VoidCallback? onPeersChanged;

  bool get inCall => phase != VoicePhase.idle;
  bool get isJamming => inCall && jam?.isActive == true;
  bool get isJamHost =>
      inCall && jam != null && jam!.isActive && _isJamController(jam!);

  List<VoicePeer> get peers {
    if (demoMode && inCall) {
      return [
        VoicePeer(
          session.user?.id ?? 'dewi',
          _localHostName(),
          muted: !micOn,
          speaking: micOn,
        ),
        VoicePeer('raka', 'Raka', muted: false, speaking: false),
      ];
    }
    final s = _session;
    if (s == null) return const [];
    return s.peers(session.user?.displayName, micOn);
  }

  Future<void> join(String id, String name) async {
    if (workspaceId == id && inCall) return;
    if (inCall) await leave();
    workspaceId = id;
    workspaceName = name;
    error = null;
    micBlocked = false;
    audioBlocked = false;
    micOn = true;
    _clearJamLocal();
    if (demoMode) {
      phase = VoicePhase.connected;
      notifyListeners();
      onPresenceDirty?.call(id);
      onPeersChanged?.call();
      return;
    }
    phase = VoicePhase.connecting;
    notifyListeners();

    try {
      final t = await session.api.voiceToken(
        id,
        displayName: session.user?.displayName,
      );
      final live = await LiveKitSession.connect(
        t.url,
        t.token,
        onReconnecting: () => _set(VoicePhase.reconnecting),
        onReconnected: () {
          _set(VoicePhase.connected);
          unawaited(ensureMicAlive());
          unawaited(_requestRoomJam());
        },
        onDisconnected: _teardown,
        onChanged: () {
          _syncJamHeartbeat();
          notifyListeners();
          onPeersChanged?.call();
        },
        onAudioPlaybackChanged: () {
          audioBlocked = _session?.canPlaybackAudio != true;
          notifyListeners();
        },
        onDataReceived: _onVoiceData,
        leaveUrl: demoMode ? '' : '$apiBase/api/v1/workspaces/$id/voice/leave',
        authToken: session.accessToken ?? '',
      );
      _session = live;
      audioBlocked = !live.canPlaybackAudio;
      phase = VoicePhase.connected;
      try {
        await live.setMicEnabled(true);
      } catch (_) {
        // Tetap bisa mendengar walau izin mikrofon ditolak.
        micBlocked = true;
        micOn = false;
      }
      notifyListeners();
      onPresenceDirty?.call(id);
      unawaited(_requestRoomJam());
      _jamRequestRetry?.cancel();
      _jamRequestRetry = Timer(const Duration(milliseconds: 800), () {
        if (inCall && jam == null && _session != null) {
          unawaited(_requestRoomJam());
        }
      });
      _jamRequestRetry2?.cancel();
      _jamRequestRetry2 = Timer(const Duration(milliseconds: 2200), () {
        if (inCall && jam == null && _session != null) {
          unawaited(_requestRoomJam());
        }
      });
    } catch (e) {
      debugPrint('Voice connect failed: $e');
      final message = e is ApiError
          ? (e.code == 'livekit_unconfigured'
                ? tr(
                    'Server voice (LiveKit) belum dikonfigurasi di backend.',
                    'Voice server (LiveKit) is not configured on the backend.',
                  )
                : e.message)
          : tr(
              'Gagal tersambung ke voice: ${_shortError(e)}',
              'Failed to connect to voice: ${_shortError(e)}',
            );
      await _cleanupServer(id);
      await _dispose();
      phase = VoicePhase.idle;
      workspaceId = null;
      audioBlocked = false;
      _clearJamLocal();
      error = message;
      notifyListeners();
    }
  }

  String _shortError(Object e) {
    final raw = e.toString().replaceFirst(RegExp(r'^Error:\s*'), '').trim();
    if (raw.isEmpty) return tr('Coba lagi.', 'Please try again.');
    return raw.length > 140 ? '${raw.substring(0, 140)}...' : raw;
  }

  Future<void> enableAudio() async {
    final s = _session;
    if (s == null) return;
    try {
      await s.startAudio();
    } catch (_) {}
    audioBlocked = !s.canPlaybackAudio;
    notifyListeners();
  }

  Future<void> ensureMicAlive() async {
    final s = _session;
    if (!inCall || s == null) return;
    try {
      await s.startAudio();
    } catch (_) {}
    if (micOn) {
      await s.ensureMicAlive();
    }
    if (!inCall || _session != s) return;
    audioBlocked = !s.canPlaybackAudio;
    notifyListeners();
  }

  Future<void> toggleMic() async {
    if (demoMode && inCall) {
      micOn = !micOn;
      micBlocked = false;
      notifyListeners();
      onPeersChanged?.call();
      return;
    }
    final s = _session;
    if (s == null || !s.hasLocal) return;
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
    final wasAlone = _session != null && peers.length <= 1;
    await _dispose();
    phase = VoicePhase.idle;
    workspaceId = null;
    audioBlocked = false;
    _clearJamLocal();
    notifyListeners();
    if (id != null) {
      await _cleanupServer(id, endIfAlone: wasAlone);
      onPresenceDirty?.call(id);
    }
  }

  String _localHostName() {
    final raw = session.user?.displayName.trim() ?? '';
    return raw.isNotEmpty ? raw : tr('Anggota', 'Member');
  }

  void _clearJamLocal() {
    _jamRequestRetry?.cancel();
    _jamRequestRetry = null;
    _jamRequestRetry2?.cancel();
    _jamRequestRetry2 = null;
    _jamHeartbeat?.cancel();
    _jamHeartbeat = null;
    _jamFollowUpSync?.cancel();
    _jamFollowUpSync = null;
    jam = null;
    jamMuted = false;
    jamSyncNonce = 0;
    jamSeekNonce = 0;
  }

  @override
  void dispose() {
    _jamRequestRetry?.cancel();
    _jamRequestRetry2?.cancel();
    _jamHeartbeat?.cancel();
    _jamFollowUpSync?.cancel();
    localJamPlayerReader = null;
    super.dispose();
  }

  double? _readLocalJamPosition() {
    final pos = localJamPlayerReader?.call().positionSec;
    if (pos == null || !pos.isFinite || pos < 0) return null;
    return pos;
  }

  VoiceJamState _snapshotJamWithLocalPlayer(
    VoiceJamState cur, {
    bool? playingOverride,
  }) {
    final livePos = _isJamController(cur) ? _readLocalJamPosition() : null;
    return cur.snapshotNow(
      exactPosOverride: livePos,
      playingOverride: playingOverride,
    );
  }

  void _syncJamHeartbeat() {
    if (!isJamHost) {
      _jamHeartbeat?.cancel();
      _jamHeartbeat = null;
      _jamFollowUpSync?.cancel();
      _jamFollowUpSync = null;
      return;
    }
    _jamHeartbeat ??= Timer.periodic(
      const Duration(milliseconds: 2500),
      (_) => _broadcastHostHeartbeat(),
    );
  }

  void _scheduleFollowUpSync(Duration delay) {
    _jamFollowUpSync?.cancel();
    _jamFollowUpSync = Timer(delay, _broadcastHostHeartbeat);
  }

  void _broadcastHostHeartbeat() {
    final cur = jam;
    if (!inCall || _session == null || cur == null || !cur.isActive) {
      _syncJamHeartbeat();
      return;
    }
    if (!_isJamController(cur)) {
      _syncJamHeartbeat();
      return;
    }
    final snap = localJamPlayerReader?.call();
    final ytState = snap?.playerState;
    final rawPos = snap?.positionSec;
    final exactPos =
        (ytState == 1 || ytState == 2) &&
            rawPos != null &&
            rawPos.isFinite &&
            rawPos >= 0
        ? rawPos
        : cur.currentPositionExactSec();
    final updated = cur.snapshotNow(exactPosOverride: exactPos);
    jam = updated;
    unawaited(
      _publishJamPacket(
        encodeJamPacket(
          'jam.sync',
          sync: VoiceJamSync(
            trackId: updated.track?.id ?? '',
            playing: updated.playing,
            exactPositionSec: updated.currentPositionExactSec(),
            revision: updated.revision,
            hostId: updated.hostId,
            updatedAtMs: updated.updatedAtMs,
          ),
        ),
      ),
    );
  }

  /// Menyelaraskan state room saat host mengubah playback atau menggeser posisi di dalam player YouTube.
  void jamReportHostPlayback({
    required double positionSec,
    required bool isPlaying,
  }) {
    final cur = jam;
    if (!inCall || _session == null || cur == null || !cur.isActive) return;
    if (!_isJamController(cur)) return;
    final safePos = positionSec.isFinite && positionSec >= 0
        ? positionSec
        : cur.currentPositionExactSec();
    final playChanged = isPlaying != cur.playing;
    final nextState = cur
        .snapshotNow(exactPosOverride: safePos, playingOverride: isPlaying)
        .copyWith(revision: playChanged ? cur.revision + 1 : cur.revision);
    jam = nextState;
    _syncJamHeartbeat();
    if (playChanged) {
      notifyListeners();
      unawaited(
        _publishJamPacket(encodeJamPacket('jam.state', state: nextState)),
      );
    } else {
      unawaited(
        _publishJamPacket(
          encodeJamPacket(
            'jam.sync',
            sync: VoiceJamSync(
              trackId: nextState.track?.id ?? '',
              playing: nextState.playing,
              exactPositionSec: nextState.currentPositionExactSec(),
              revision: nextState.revision,
              hostId: nextState.hostId,
              updatedAtMs: nextState.updatedAtMs,
            ),
          ),
        ),
      );
    }
  }

  Future<void> _requestRoomJam() async {
    final s = _session;
    if (!inCall || s == null) return;
    await _publishJamPacket(encodeJamPacket('jam.request'));
  }

  Future<void> _publishJamPacket(String encoded) async {
    final s = _session;
    if (!inCall || s == null) return;
    try {
      await s.publishData(kVoiceJamTopic, encoded);
    } catch (_) {}
  }

  void _onVoiceData(
    String topic,
    String payload,
    String senderId,
    String senderName,
  ) {
    if (topic != kVoiceJamTopic) return;
    final myId = session.user?.id ?? '';
    if (senderId.isNotEmpty && myId.isNotEmpty && senderId == myId) return;
    final pkt = parseJamPacket(payload);
    if (pkt == null) return;
    if (pkt.type == 'jam.request') {
      final cur = jam;
      if (cur != null && cur.isActive && _isJamController(cur)) {
        final snapped = _snapshotJamWithLocalPlayer(cur);
        jam = snapped;
        unawaited(
          _publishJamPacket(encodeJamPacket('jam.state', state: snapped)),
        );
        _scheduleFollowUpSync(const Duration(milliseconds: 1400));
      }
      return;
    }
    if (pkt.type == 'jam.stop') {
      if (jam != null) {
        jam = null;
        jamSyncNonce++;
        _syncJamHeartbeat();
        notifyListeners();
      }
      return;
    }
    if (pkt.type == 'jam.sync' && pkt.sync != null) {
      final s = pkt.sync!;
      final cur = jam;
      if (cur == null || !cur.isActive) {
        unawaited(_requestRoomJam());
        return;
      }
      if (s.trackId.isNotEmpty &&
          cur.track != null &&
          cur.track!.id != s.trackId) {
        if (s.revision >= cur.revision) {
          unawaited(_requestRoomJam());
        }
        return;
      }
      if (s.revision < cur.revision) return;
      final curExact = cur.currentPositionExactSec();
      final anchorMs =
          DateTime.now().millisecondsSinceEpoch - (s.playing ? 120 : 0);
      final playChanged = cur.playing != s.playing;
      final drifted = shouldSeekForJamDrift(
        localSec: curExact,
        targetSec: s.exactPositionSec,
        thresholdSec: 2.2,
      );
      jam = cur.copyWith(
        playing: s.playing,
        positionSec: s.exactPositionSec.floor(),
        exactPositionSec: s.exactPositionSec,
        updatedAtMs: s.updatedAtMs > 0 ? s.updatedAtMs : cur.updatedAtMs,
        localAnchorMs: anchorMs,
        hostId: s.hostId.isNotEmpty ? s.hostId : cur.hostId,
        revision: math.max(cur.revision, s.revision),
      );
      _syncJamHeartbeat();
      if (playChanged || drifted) {
        if (drifted) jamSeekNonce++;
        notifyListeners();
      }
      return;
    }
    if (pkt.type == 'jam.state' && pkt.state != null) {
      var incoming = pkt.state!;
      if (incoming.hostName.isEmpty && senderName.isNotEmpty) {
        incoming = incoming.copyWith(hostName: senderName);
      }
      final cur = jam;
      if (cur != null && incoming.revision < cur.revision) {
        return;
      }
      final anchorMs =
          DateTime.now().millisecondsSinceEpoch - (incoming.playing ? 120 : 0);
      incoming = incoming.copyWith(localAnchorMs: anchorMs);

      final curTrack = cur?.track;
      final inTrack = incoming.track;
      final sameTrack =
          curTrack != null &&
          inTrack != null &&
          sameVoiceTrack(curTrack, inTrack);
      final expandedSamePlaylist =
          curTrack != null &&
          inTrack != null &&
          curTrack.hasPlaylist &&
          incoming.queue.any((t) => sameVoiceTrack(t, inTrack));
      if (!sameTrack && !expandedSamePlaylist) {
        jamSyncNonce++;
      } else if (cur != null &&
          (cur.playing != incoming.playing ||
              shouldSeekForJamDrift(
                localSec: cur.currentPositionExactSec(),
                targetSec: incoming.currentPositionExactSec(),
                thresholdSec: 1.8,
              ))) {
        jamSeekNonce++;
      }
      jam = incoming;
      _syncJamHeartbeat();
      notifyListeners();
    }
  }

  bool _isJamController(VoiceJamState cur) {
    final myId = session.user?.id ?? '';
    if (cur.hostId.isEmpty || cur.hostId == myId) return true;
    return !peers.any((p) => p.id == cur.hostId);
  }

  /// Memulai atau mengganti lagu Jam untuk semua peserta di Voice room.
  void jamPlayTrack(
    VoiceTrack track, {
    List<VoiceTrack>? seedQueue,
    List<VoiceTrack>? replaceQueue,
    int startSec = 0,
  }) {
    if (!inCall || _session == null) return;
    final baseQueue = replaceQueue ??
        (jam?.queue.isNotEmpty == true ? jam!.queue : (seedQueue ?? const []));
    final nextQueue = List<VoiceTrack>.from(baseQueue);
    if (!nextQueue.any((t) => sameVoiceTrack(t, track))) {
      nextQueue.add(track);
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final nextState = VoiceJamState(
      track: track,
      queue: nextQueue,
      playing: true,
      positionSec: startSec,
      exactPositionSec: startSec.toDouble(),
      updatedAtMs: nowMs,
      localAnchorMs: nowMs,
      hostId: session.user?.id ?? '',
      hostName: _localHostName(),
      revision: (jam?.revision ?? 0) + 1,
    );
    jam = nextState;
    jamSyncNonce++;
    _syncJamHeartbeat();
    _scheduleFollowUpSync(const Duration(milliseconds: 1800));
    notifyListeners();
    unawaited(_publishJamPacket(encodeJamPacket('jam.state', state: nextState)));
  }

  /// Jeda atau lanjutkan pemutaran Jam secara kolaboratif untuk semua peserta.
  void jamTogglePlayPause() {
    final cur = jam;
    if (!inCall || _session == null || cur == null || !cur.isActive) return;
    final nextState = _snapshotJamWithLocalPlayer(
      cur,
      playingOverride: !cur.playing,
    ).copyWith(
      hostId: session.user?.id ?? '',
      hostName: _localHostName(),
      revision: cur.revision + 1,
    );
    jam = nextState;
    jamSeekNonce++;
    _syncJamHeartbeat();
    notifyListeners();
    unawaited(_publishJamPacket(encodeJamPacket('jam.state', state: nextState)));
  }

  /// Pindah ke lagu berikutnya atau sebelumnya di antrean Jam room.
  void jamStep(int delta) {
    final cur = jam;
    if (!inCall || _session == null || cur == null || cur.queue.isEmpty) return;
    final idx = cur.track == null
        ? -1
        : cur.queue.indexWhere((t) => sameVoiceTrack(t, cur.track!));
    final nextIdx =
        idx < 0 ? 0 : (idx + delta + cur.queue.length) % cur.queue.length;
    jamPlayTrack(cur.queue[nextIdx]);
  }

  /// Menambahkan lagu ke antrean Jam room; mulai memutar jika belum ada lagu aktif.
  void jamAddToQueue(VoiceTrack track) {
    if (!inCall || _session == null) return;
    final cur = jam;
    if (cur == null || !cur.isActive) {
      jamPlayTrack(track);
      return;
    }
    if (cur.queue.any((t) => sameVoiceTrack(t, track))) return;
    final nextState = _snapshotJamWithLocalPlayer(cur).copyWith(
      queue: [...cur.queue, track],
      revision: cur.revision + 1,
    );
    jam = nextState;
    notifyListeners();
    unawaited(_publishJamPacket(encodeJamPacket('jam.state', state: nextState)));
  }

  /// Menghapus lagu dari antrean Jam room; pindah ke lagu berikut atau stop jika kosong.
  void jamRemoveFromQueue(VoiceTrack track) {
    final cur = jam;
    if (!inCall || _session == null || cur == null) return;
    final nextQueue =
        cur.queue.where((t) => !sameVoiceTrack(t, track)).toList();
    if (cur.track != null && sameVoiceTrack(cur.track!, track)) {
      if (nextQueue.isEmpty) {
        jamStop();
      } else {
        jamPlayTrack(nextQueue.first, replaceQueue: nextQueue);
      }
      return;
    }
    final nextState = _snapshotJamWithLocalPlayer(cur).copyWith(
      queue: nextQueue,
      revision: cur.revision + 1,
    );
    jam = nextState;
    notifyListeners();
    unawaited(_publishJamPacket(encodeJamPacket('jam.state', state: nextState)));
  }

  /// Memecah entri playlist menjadi daftar lagu terpisah di antrean Jam tanpa mereload player.
  void jamExpandPlaylist(
    VoiceTrack playlistTrack,
    List<String> videoIds, {
    String? activeVideoId,
    String? activeTitle,
  }) {
    final cur = jam;
    if (!inCall || _session == null || cur == null || videoIds.isEmpty) return;
    final hasUnexpanded = cur.queue.any(
      (t) =>
          t.embedUrl == playlistTrack.embedUrl ||
          (playlistTrack.hasPlaylist && t.playlistId == playlistTrack.playlistId),
    );
    if (!hasUnexpanded) return;
    final expanded = expandPlaylistInQueue(
      cur.queue,
      playlistTrack,
      videoIds,
      activeVideoId: activeVideoId,
      activeTitle: activeTitle,
    );
    if (expanded.expandedTracks.isEmpty) return;
    final curIsPlaylist = cur.track != null &&
        (cur.track!.embedUrl == playlistTrack.embedUrl ||
            (playlistTrack.hasPlaylist &&
                cur.track!.playlistId == playlistTrack.playlistId));
    final nextState = _snapshotJamWithLocalPlayer(cur).copyWith(
      track: curIsPlaylist ? expanded.activeTrack : cur.track,
      queue: expanded.queue,
      revision: cur.revision + 1,
    );
    jam = nextState;
    notifyListeners();
    unawaited(_publishJamPacket(encodeJamPacket('jam.state', state: nextState)));
  }

  /// Memperbarui judul otomatis pada lagu yang masih memakai judul fallback.
  void jamUpdateTrackTitles(Map<String, String> titlesById) {
    final cur = jam;
    if (!inCall || _session == null || cur == null || titlesById.isEmpty) {
      return;
    }
    var changed = false;
    VoiceTrack? nextTrack = cur.track;
    if (nextTrack != null && isFallbackTrackTitle(nextTrack.title)) {
      final resolved = titlesById[nextTrack.id];
      if (resolved != null && resolved.trim().isNotEmpty && resolved != nextTrack.title) {
        nextTrack = nextTrack.copyWith(title: resolved.trim());
        changed = true;
      }
    }
    final nextQueue = <VoiceTrack>[];
    for (final item in cur.queue) {
      final resolved = titlesById[item.id];
      if (isFallbackTrackTitle(item.title) &&
          resolved != null &&
          resolved.trim().isNotEmpty &&
          resolved != item.title) {
        nextQueue.add(item.copyWith(title: resolved.trim()));
        changed = true;
      } else {
        nextQueue.add(item);
      }
    }
    if (!changed) return;
    final nextState = _snapshotJamWithLocalPlayer(cur).copyWith(
      track: nextTrack,
      queue: nextQueue,
      revision: cur.revision + 1,
    );
    jam = nextState;
    notifyListeners();
    unawaited(_publishJamPacket(encodeJamPacket('jam.state', state: nextState)));
  }

  /// Otomatis lanjut ke lagu berikutnya saat track Jam selesai diputar.
  void jamOnTrackEnded(String endedVideoId) {
    final cur = jam;
    if (!inCall ||
        _session == null ||
        cur == null ||
        !cur.isActive ||
        !cur.playing) {
      return;
    }
    if (!_isJamController(cur)) return;
    final track = cur.track!;
    final idx = cur.queue.indexWhere((t) => sameVoiceTrack(t, track));
    if (idx >= 0 && idx + 1 < cur.queue.length) {
      jamPlayTrack(cur.queue[idx + 1]);
    } else {
      final nextState = _snapshotJamWithLocalPlayer(
        cur,
        playingOverride: false,
      ).copyWith(revision: cur.revision + 1);
      jam = nextState;
      _syncJamHeartbeat();
      notifyListeners();
      unawaited(_publishJamPacket(encodeJamPacket('jam.state', state: nextState)));
    }
  }

  /// Menyelaraskan lagu aktif bila pemutar YouTube pindah track di dalam playlist.
  void jamSyncPlayerTrack(String videoId, {String? title}) {
    final cur = jam;
    if (!inCall ||
        _session == null ||
        cur == null ||
        !cur.isActive ||
        videoId.isEmpty) {
      return;
    }
    if (!_isJamController(cur)) return;
    if (cur.track?.id == videoId && cur.track?.isPurePlaylist != true) return;
    final idx = cur.queue.indexWhere((t) => t.id == videoId);
    if (idx < 0) return;
    var matched = cur.queue[idx];
    final nextQueue = List<VoiceTrack>.from(cur.queue);
    final cleanTitle = title?.trim() ?? '';
    if (cleanTitle.isNotEmpty && isFallbackTrackTitle(matched.title)) {
      matched = matched.copyWith(title: cleanTitle);
      nextQueue[idx] = matched;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final nextState = VoiceJamState(
      track: matched,
      queue: nextQueue,
      playing: cur.playing,
      positionSec: 0,
      exactPositionSec: 0,
      updatedAtMs: nowMs,
      localAnchorMs: nowMs,
      hostId: session.user?.id ?? '',
      hostName: _localHostName(),
      revision: cur.revision + 1,
    );
    jam = nextState;
    _syncJamHeartbeat();
    notifyListeners();
    unawaited(_publishJamPacket(encodeJamPacket('jam.state', state: nextState)));
  }

  void jamClearQueue() => jamStop();

  /// Menghentikan sesi Jam untuk seluruh peserta di Voice room.
  void jamStop() {
    if (jam == null) return;
    jam = null;
    jamSyncNonce++;
    _syncJamHeartbeat();
    notifyListeners();
    unawaited(_publishJamPacket(encodeJamPacket('jam.stop')));
  }

  /// Mute / unmute musik Jam hanya untuk perangkat lokal tanpa menghentikan peserta lain.
  void toggleJamMuted() {
    jamMuted = !jamMuted;
    notifyListeners();
  }

  /// Menyelaraskan ulang posisi dan status pemutar lokal ke Jam room saat ini.
  void resyncJam() {
    if (jam == null || !jam!.isActive) return;
    jamSeekNonce++;
    notifyListeners();
    if (!isJamHost) {
      unawaited(_requestRoomJam());
    }
  }

  void _set(VoicePhase p) {
    phase = p;
    notifyListeners();
  }

  Future<void> _teardown() async {
    if (phase == VoicePhase.idle) return;
    await leave();
  }

  Future<void> _cleanupServer(String id, {bool endIfAlone = false}) async {
    try {
      if (endIfAlone) {
        await session.api.voiceEnd(id);
      } else {
        await session.api.voiceLeave(id);
      }
    } on ApiError {
      if (endIfAlone) {
        try {
          await session.api.voiceLeave(id);
        } on ApiError {
          // Server menutup peserta yang hilang saat sesi berikutnya.
        }
      }
    }
  }

  Future<void> _dispose() async {
    final s = _session;
    _session = null;
    await s?.dispose();
  }
}
