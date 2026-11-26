import 'package:flutter/foundation.dart';

import 'api.dart';
import 'session.dart';

/// Mengekstrak daftar `online_user_ids` dari payload WebSocket `ws.connected` / `presence.updated`.
Set<String> parseOnlineUserIds(Object? payload) {
  if (payload is! Map) return const {};
  final raw = payload['online_user_ids'];
  if (raw is! List) return const {};
  return {
    for (final item in raw)
      if (item is String && item.isNotEmpty) item,
  };
}

/// Menyimpan status online / offline anggota secara real-time per workspace.
class OnlinePresenceStore extends ChangeNotifier {
  OnlinePresenceStore(this.session);

  final Session session;
  final Map<String, Set<String>> _byWorkspace = {};

  bool isOnline(String? workspaceId, String userId) {
    if (userId.isEmpty) return false;
    if (session.isSignedIn && session.user?.id == userId) return true;
    if (workspaceId != null &&
        (_byWorkspace[workspaceId]?.contains(userId) ?? false)) {
      return true;
    }
    return _byWorkspace.values.any((ids) => ids.contains(userId));
  }

  int onlineCount(String workspaceId, Iterable<String> memberIds) {
    var count = 0;
    for (final id in memberIds) {
      if (isOnline(workspaceId, id)) count++;
    }
    return count;
  }

  bool applyRealtimeEvent(String workspaceId, String type, Object? payload) {
    if (type != 'ws.connected' && type != 'presence.updated') return false;
    final ids = parseOnlineUserIds(payload);
    _byWorkspace[workspaceId] = ids;
    notifyListeners();
    return true;
  }

  Future<void> fetch(String workspaceId) async {
    try {
      final list = await session.api.onlineUsers(workspaceId);
      _byWorkspace[workspaceId] = {
        for (final id in list)
          if (id.isNotEmpty) id,
      };
      notifyListeners();
    } on ApiError {
      // Abaikan jika endpoint sementara tidak tersedia.
    }
  }

  void clear() {
    if (_byWorkspace.isEmpty) return;
    _byWorkspace.clear();
    notifyListeners();
  }
}
