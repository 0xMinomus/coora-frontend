import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/session.dart';
import '../../shared/ui.dart';

/// Mengambil maksimal 2 avatar peserta voice untuk pratinjau di sidebar.
List<VoiceParticipantInfo> visibleVoiceAvatars(
  List<VoiceParticipantInfo> participants,
) => participants.take(2).toList();

/// Sisa jumlah peserta voice di luar 2 avatar yang ditampilkan.
int overflowVoiceCount(List<VoiceParticipantInfo> participants) =>
    participants.length > 2 ? participants.length - 2 : 0;

/// Status peserta voice real-time per workspace untuk sidebar, beranda, dan lobby voice.
class VoicePresenceStore extends ChangeNotifier {
  VoicePresenceStore(
    this.session, {
    this.activeCallWorkspaceId,
    this.activeCallPeers,
  });

  final Session session;
  final String? Function()? activeCallWorkspaceId;
  final List<VoicePeer> Function()? activeCallPeers;

  final Map<String, VoiceStatus> _statuses = <String, VoiceStatus>{};
  final Map<String, int> _reqSeq = <String, int>{};
  final Map<String, DateTime> _lastFetchedAt = <String, DateTime>{};
  final Set<String> _cleaningSelf = <String>{};

  List<String> get trackedWorkspaceIds => _statuses.keys.toList(growable: false);

  VoiceStatus? statusOf(String workspaceId) {
    if (activeCallWorkspaceId?.call() == workspaceId) {
      final livePeers = activeCallPeers?.call() ?? const <VoicePeer>[];
      if (livePeers.isNotEmpty) {
        return VoiceStatus(
          configured: _statuses[workspaceId]?.configured ?? true,
          participants: [
            for (final p in livePeers) VoiceParticipantInfo(p.id, p.name),
          ],
        );
      }
    }
    return _statuses[workspaceId];
  }

  List<VoiceParticipantInfo> participantsOf(String workspaceId) =>
      statusOf(workspaceId)?.participants ?? const [];

  void notifyVoiceChanged() => notifyListeners();

  Future<void> fetchIfStale(
    String workspaceId, {
    Duration maxAge = const Duration(seconds: 2),
    DateTime? now,
  }) async {
    final t = now ?? DateTime.now();
    final last = _lastFetchedAt[workspaceId];
    if (last != null && t.difference(last) < maxAge) return;
    await fetch(workspaceId);
  }

  Future<VoiceStatus> fetch(String workspaceId) async {
    final seq = (_reqSeq[workspaceId] ?? 0) + 1;
    _reqSeq[workspaceId] = seq;
    final s = await session.api.voiceStatus(workspaceId);
    if (seq != _reqSeq[workspaceId]) {
      return _statuses[workspaceId] ?? s;
    }

    final me = session.user?.id.trim() ?? '';
    if (me.isNotEmpty &&
        activeCallWorkspaceId?.call() != workspaceId &&
        s.participants.any((p) => p.userId == me) &&
        _cleaningSelf.add(workspaceId)) {
      final cleaned = VoiceStatus(
        configured: s.configured,
        participants: s.participants.where((p) => p.userId != me).toList(),
      );
      _statuses[workspaceId] = cleaned;
      _lastFetchedAt[workspaceId] = DateTime.now();
      notifyListeners();
      try {
        await session.api.voiceLeave(workspaceId);
      } on ApiError {
        // Sesi mungkin sudah ditutup oleh server atau peserta lain.
      } finally {
        _cleaningSelf.remove(workspaceId);
      }
      return cleaned;
    }

    _statuses[workspaceId] = s;
    _lastFetchedAt[workspaceId] = DateTime.now();
    notifyListeners();
    return s;
  }

  bool applyRealtimePayload(
    String workspaceId,
    String eventType,
    Object? payload,
  ) {
    if (eventType == 'voice.session_ended') {
      _statuses[workspaceId] = VoiceStatus(
        configured: _statuses[workspaceId]?.configured ?? true,
        participants: const [],
      );
      notifyListeners();
      return true;
    }
    if ((eventType == 'voice.participant_joined' ||
            eventType == 'voice.participant_left') &&
        payload is Map &&
        payload['participants'] is List) {
      final raw = payload['participants'] as List;
      final list = raw
          .whereType<Map>()
          .map(
            (e) => VoiceParticipantInfo.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList();
      _statuses[workspaceId] = VoiceStatus(
        configured: _statuses[workspaceId]?.configured ?? true,
        participants: list,
      );
      notifyListeners();
      return true;
    }
    return false;
  }

  void setLocalEmpty(String workspaceId) {
    _statuses[workspaceId] = VoiceStatus(
      configured: _statuses[workspaceId]?.configured ?? true,
      participants: const [],
    );
    notifyListeners();
  }

  void clear() {
    _statuses.clear();
    _reqSeq.clear();
    _lastFetchedAt.clear();
    _cleaningSelf.clear();
    notifyListeners();
  }
}

/// Tumpukan avatar peserta voice di sidebar (maksimal 2 foto/inisial + pill `+N`).
class VoiceAvatarStack extends StatelessWidget {
  const VoiceAvatarStack({
    super.key,
    required this.participants,
    this.avatars = const {},
    this.ringColor,
  });

  final List<VoiceParticipantInfo> participants;
  final Map<String, String> avatars;
  final Color? ringColor;

  @override
  Widget build(BuildContext context) {
    if (participants.isEmpty) return const SizedBox.shrink();
    final visible = visibleVoiceAvatars(participants);
    final overflow = overflowVoiceCount(participants);
    final ring = ringColor ?? C.canvas;
    const step = 13.0;
    const avatarBox = 20.0;
    final overflowWidth = overflow > 0 ? (overflow >= 10 ? 26.0 : 22.0) : 0.0;
    final width =
        (visible.length - 1) * step +
        avatarBox +
        (overflow > 0 ? overflowWidth - (avatarBox - step) + 2 : 0.0);

    return Tooltip(
      message: participants.map((p) => p.displayName).join(', '),
      child: SizedBox(
        width: width,
        height: avatarBox,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.centerLeft,
          children: [
            for (final (i, p) in visible.indexed)
              Positioned(
                left: i * step,
                child: Container(
                  width: avatarBox,
                  height: avatarBox,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: ring, width: 1.5),
                  ),
                  child: Avatar(
                    p.displayName,
                    size: 17,
                    url: p.avatarUrl.isNotEmpty
                        ? p.avatarUrl
                        : (avatars[p.userId] ?? ''),
                  ),
                ),
              ),
            if (overflow > 0)
              Positioned(
                left: visible.length * step,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  height: avatarBox,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: C.accentSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ring, width: 1.5),
                  ),
                  child: Text(
                    '+$overflow',
                    style: T.smallStrong.copyWith(
                      color: C.accentText,
                      fontSize: 10,
                      height: 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
