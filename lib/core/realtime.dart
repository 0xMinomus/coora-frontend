import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'api.dart';
import 'session.dart';

class RealtimeEvent {
  RealtimeEvent(this.type, this.actorId, this.payload);
  final String type;
  final String actorId;
  final Object? payload;

  /// Event yang terlewat saat putus tidak dikirim ulang oleh server.
  static const reconnected = 'ws.reconnected';
}

/// Satu koneksi WebSocket per workspace yang sedang dibuka.
class Realtime {
  Realtime(this.session);
  final Session session;

  final _channels = <String, _Channel>{};

  Stream<RealtimeEvent> watch(String workspaceId) {
    if (demoMode) return const Stream.empty();
    final ch = _channels.putIfAbsent(
      workspaceId,
      () => _Channel(session, workspaceId),
    );
    late StreamController<RealtimeEvent> out;
    StreamSubscription<RealtimeEvent>? sub;
    out = StreamController<RealtimeEvent>(
      onListen: () {
        ch.retain();
        sub = ch.events.listen(out.add);
      },
      onCancel: () async {
        await sub?.cancel();
        if (ch.release()) _channels.remove(workspaceId);
      },
    );
    return out.stream;
  }
}

class _Channel {
  _Channel(this.session, this.workspaceId);
  final Session session;
  final String workspaceId;

  final _controller = StreamController<RealtimeEvent>.broadcast();
  Stream<RealtimeEvent> get events => _controller.stream;

  web.WebSocket? _socket;
  Timer? _ping, _retry;
  int _users = 0, _attempt = 0;
  bool _everOpen = false, _closed = false;

  void retain() {
    _users++;
    if (_users == 1) _connect();
  }

  bool release() {
    _users--;
    if (_users > 0) return false;
    _closed = true;
    _ping?.cancel();
    _retry?.cancel();
    _socket?.close();
    _controller.close();
    return true;
  }

  void _connect() {
    final token = session.accessToken;
    if (_closed || token == null) return;
    final base = apiBase.replaceFirst(RegExp('^http'), 'ws');
    final q = Uri(queryParameters: {'token': token}).query;
    final ws = web.WebSocket('$base/api/v1/workspaces/$workspaceId/ws?$q');
    _socket = ws;
    ws.onopen = ((web.Event _) {
      _attempt = 0;
      if (_everOpen) {
        _controller.add(RealtimeEvent(RealtimeEvent.reconnected, '', null));
      }
      _everOpen = true;
      _ping?.cancel();
      _ping = Timer.periodic(
        const Duration(seconds: 25),
        (_) => ws.send('ping'.toJS),
      );
    }).toJS;
    ws.onmessage = ((web.MessageEvent e) {
      final raw = e.data.dartify();
      if (raw is! String) return;
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        final type = j['type'] as String? ?? '';
        if (type == 'pong') return;
        _controller.add(
          RealtimeEvent(type, j['actor_id'] as String? ?? '', j['payload']),
        );
      } on FormatException {
        // Bukan event JSON, abaikan.
      }
    }).toJS;
    ws.onclose = ((web.Event _) {
      _ping?.cancel();
      if (_closed) return;
      _scheduleRetry();
    }).toJS;
  }

  void _scheduleRetry() {
    _attempt++;
    final seconds = (1 << _attempt.clamp(0, 5)).clamp(2, 30);
    _retry?.cancel();
    _retry = Timer(Duration(seconds: seconds), () async {
      // Token mungkin kedaluwarsa: panggilan ini memicu refresh otomatis.
      try {
        await session.api.me();
      } on ApiError {
        // Tetap dicoba lagi; sesi berakhir ditangani Session.
      }
      _connect();
    });
  }
}
