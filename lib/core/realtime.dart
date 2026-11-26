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

  void closeAll() {
    for (final ch in _channels.values) {
      ch.forceClose();
    }
    _channels.clear();
  }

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
        sub = ch.events.listen((e) {
          if (!out.isClosed) out.add(e);
        });
      },
      onCancel: () async {
        await sub?.cancel();
        if (ch.release()) _channels.remove(workspaceId);
        if (!out.isClosed) await out.close();
      },
    );
    return out.stream;
  }

  /// Mengirim event ringan (mis. status mengetik) ke anggota lain lewat
  /// koneksi workspace yang sedang terbuka. Diabaikan bila belum tersambung.
  void send(String workspaceId, String type, Map<String, Object?> payload) {
    if (demoMode) return;
    _channels[workspaceId]?.send(type, payload);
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
  int _users = 0, _attempt = 0, _connectSeq = 0;
  bool _everOpen = false, _closed = false;

  void retain() {
    _users++;
    if (_users == 1 && !_closed) _connect();
  }

  bool release() {
    _users--;
    if (_users > 0) return false;
    forceClose();
    return true;
  }

  void forceClose() {
    if (_closed) return;
    _closed = true;
    _connectSeq++;
    _ping?.cancel();
    _retry?.cancel();
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
    if (!_controller.isClosed) {
      _controller.close();
    }
  }

  void send(String type, Map<String, Object?> payload) {
    final ws = _socket;
    if (_closed || ws == null || ws.readyState != web.WebSocket.OPEN) return;
    try {
      ws.send(jsonEncode({'type': type, 'payload': payload}).toJS);
    } catch (_) {}
  }

  Future<void> _connect() async {
    if (_closed || session.accessToken == null) return;
    final seq = ++_connectSeq;
    final String ticket;
    try {
      ticket = await session.api.wsTicket();
    } on ApiError catch (e) {
      if (_closed || seq != _connectSeq || session.accessToken == null) return;
      if (e.status == 401 || e.status == 403) {
        return;
      }
      _scheduleRetry();
      return;
    } on Object {
      if (_closed || seq != _connectSeq || session.accessToken == null) return;
      _scheduleRetry();
      return;
    }

    if (_closed || seq != _connectSeq || session.accessToken == null) return;
    if (ticket.isEmpty) {
      _scheduleRetry();
      return;
    }

    final base = apiBase.replaceFirst(RegExp('^http'), 'ws');
    final q = Uri(queryParameters: {'ticket': ticket}).query;
    final ws = web.WebSocket('$base/api/v1/workspaces/$workspaceId/ws?$q');
    _socket = ws;
    ws.onopen = ((web.Event _) {
      if (_closed || _socket != ws) return;
      _attempt = 0;
      if (_everOpen && !_controller.isClosed) {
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
      if (_closed || _socket != ws || _controller.isClosed) return;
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
      if (_closed || _socket != ws || session.accessToken == null) return;
      _scheduleRetry();
    }).toJS;
  }

  void _scheduleRetry() {
    if (_closed || session.accessToken == null) return;
    _attempt++;
    final seconds = (1 << _attempt.clamp(0, 5)).clamp(2, 30);
    _retry?.cancel();
    _retry = Timer(Duration(seconds: seconds), () async {
      if (_closed || session.accessToken == null) return;
      // Token mungkin kedaluwarsa: panggilan ini memicu refresh otomatis.
      try {
        await session.api.me();
      } on ApiError catch (e) {
        if (e.status == 401 || e.status == 403 || session.accessToken == null) {
          return;
        }
      }
      _connect();
    });
  }
}
