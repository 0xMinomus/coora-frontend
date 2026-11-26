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
      data = d;
      pageCache['home'] = d;
      notifyListeners();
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
