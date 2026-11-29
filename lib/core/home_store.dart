import 'dart:async';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'page_cache.dart';
import 'session.dart';

/// Data Beranda dan status ringkas sidebar, dipakai lintas halaman dan sinkron real-time.
class HomeStore extends ChangeNotifier {
  HomeStore(this.session);

  final Session session;
  HomeData? data;

  int _reqSeq = 0;
  int notificationEpoch = 0;
  Future<HomeData>? _inflight;
  Timer? _debounce;
  bool _disposed = false;

  final Map<String, int> _seenTodayCount = <String, int>{};
  String _seenTodayDate = '';

  void notifyNotificationArrived() {
    if (_disposed) return;
    notificationEpoch++;
    notifyListeners();
  }

  Future<HomeData> ensureLoaded() {
    final cached = data;
    if (cached != null) return Future<HomeData>.value(cached);
    return _inflight ?? refresh();
  }

  Future<HomeData> refresh() {
    final seq = ++_reqSeq;
    final future = () async {
      final d = await session.api.home();
      if (seq != _reqSeq || _disposed) return data ?? d;
      final changed = !_sameHomeData(data, d);
      data = d;
      pageCache['home'] = d;
      if (changed) notifyListeners();
      return d;
    }();
    late Future<HomeData> tracked;
    tracked = future.whenComplete(() {
      if (identical(_inflight, tracked)) _inflight = null;
    });
    _inflight = tracked;
    return tracked;
  }

  /// Menjadwalkan refresh ringan agar lonjakan event WebSocket digabung.
  void scheduleRefresh() {
    if (_disposed) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), () {
      if (_disposed) return;
      refresh().then((_) {}, onError: (_) {});
    });
  }

  void markNotificationReadLocal() {
    final d = data;
    if (_disposed || d == null || d.unread <= 0) return;
    final next = d.copyWith(unread: d.unread - 1);
    data = next;
    pageCache['home'] = next;
    notifyListeners();
  }

  void markAllNotificationsReadLocal() {
    final d = data;
    if (_disposed || d == null || d.unread == 0) return;
    final next = d.copyWith(unread: 0);
    data = next;
    pageCache['home'] = next;
    notifyListeners();
  }

  void _resetDayIfNeeded(DateTime now) {
    final key = '${now.year}-${now.month}-${now.day}';
    if (_seenTodayDate != key) {
      _seenTodayDate = key;
      _seenTodayCount.clear();
    }
  }

  String _calendarKey(String? workspaceId) => workspaceId ?? '__all__';

  void markCalendarSeen({
    String? workspaceId,
    required int count,
    DateTime? now,
  }) {
    if (_disposed) return;
    _resetDayIfNeeded(now ?? DateTime.now());
    final k = _calendarKey(workspaceId);
    if (_seenTodayCount[k] == count) return;
    _seenTodayCount[k] = count;
    notifyListeners();
  }

  int unseenTodayCount(
    int currentCount, {
    String? workspaceId,
    DateTime? now,
  }) {
    _resetDayIfNeeded(now ?? DateTime.now());
    if (currentCount <= 0) return 0;
    final seen = _seenTodayCount[_calendarKey(workspaceId)];
    if (seen != null && currentCount <= seen) return 0;
    return currentCount;
  }

  void clear() {
    _debounce?.cancel();
    _debounce = null;
    _inflight = null;
    _reqSeq++;
    data = null;
    notificationEpoch = 0;
    _seenTodayCount.clear();
    _seenTodayDate = '';
    pageCache.remove('home');
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _debounce = null;
    super.dispose();
  }
}

bool _sameHomeData(HomeData? a, HomeData b) {
  if (a == null) return false;
  if (identical(a, b)) return true;
  return a.hasWorkspace == b.hasWorkspace &&
      a.hasInvited == b.hasInvited &&
      a.googleConnected == b.googleConnected &&
      a.hasTask == b.hasTask &&
      a.unread == b.unread &&
      _sameList(a.workspaces, b.workspaces, _sameWorkspaceSummary) &&
      _sameList(a.myTasks, b.myTasks, _sameHomeTask) &&
      _sameList(a.schedules, b.schedules, _sameSchedule) &&
      _sameList(a.voice, b.voice, _sameVoiceNow) &&
      _sameList(a.attention, b.attention, _sameAttentionItem);
}

bool _sameList<T>(List<T> a, List<T> b, bool Function(T, T) eq) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!eq(a[i], b[i])) return false;
  }
  return true;
}

bool _sameWorkspaceSummary(WorkspaceSummary a, WorkspaceSummary b) =>
    a.id == b.id &&
    a.name == b.name &&
    a.avatarUrl == b.avatarUrl &&
    a.memberCount == b.memberCount &&
    a.totalTasks == b.totalTasks &&
    a.completedTasks == b.completedTasks &&
    a.progress == b.progress &&
    a.openBlockers == b.openBlockers &&
    a.activeVoice == b.activeVoice &&
    a.myRole == b.myRole;

bool _sameHomeTask(HomeTask a, HomeTask b) =>
    a.id == b.id &&
    a.workspaceId == b.workspaceId &&
    a.workspaceName == b.workspaceName &&
    a.title == b.title &&
    a.status == b.status &&
    a.dueAt == b.dueAt &&
    a.urgency == b.urgency;

bool _sameSchedule(Schedule a, Schedule b) =>
    a.id == b.id &&
    a.workspaceId == b.workspaceId &&
    a.workspaceName == b.workspaceName &&
    a.title == b.title &&
    a.startsAt == b.startsAt &&
    a.endsAt == b.endsAt &&
    a.location == b.location &&
    a.color == b.color;

bool _sameVoiceNow(VoiceNow a, VoiceNow b) =>
    a.workspaceId == b.workspaceId &&
    a.workspaceName == b.workspaceName &&
    a.count == b.count;

bool _sameAttentionItem(AttentionItem a, AttentionItem b) =>
    a.kind == b.kind &&
    a.workspaceId == b.workspaceId &&
    a.workspaceName == b.workspaceName &&
    a.taskId == b.taskId &&
    a.taskTitle == b.taskTitle &&
    a.detail == b.detail;
