import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/chat/chat_attachments.dart';
import '../features/chat/chat_mentions.dart';
import 'i18n.dart';
import 'models.dart';
import 'models_collab.dart';
import 'session.dart';

String _normHandle(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '.')
    .replaceAll(RegExp(r'^\.+|\.+$'), '');

String _normUsername(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9_.]+'), '.')
    .replaceAll(RegExp(r'\.{2,}'), '.')
    .replaceAll(RegExp(r'^\.+|\.+$'), '');

/// Mengumpulkan kemungkinan handle mention untuk pengguna aktif [user].
Set<String> userMentionHandles(User user) {
  final out = <String>{};
  void addDisplay(String raw) {
    final norm = _normHandle(raw);
    if (norm.isNotEmpty) out.add(norm);
  }

  addDisplay(user.displayName);
  final explicitUsername = _normUsername(user.username);
  if (explicitUsername.isNotEmpty) out.add(explicitUsername);
  final emailLocal = user.email.split('@').first;
  if (emailLocal.isNotEmpty) {
    final normEmail = _normUsername(emailLocal);
    if (normEmail.isNotEmpty) out.add(normEmail);
    addDisplay(emailLocal);
  }
  return out;
}

/// Menentukan apakah pesan dari orang lain menyebut `@all` atau akun pengguna.
MentionKind? detectUserMentionInMessage(
  ChatMessage m, {
  required String myUserId,
  required Set<String> myHandles,
}) {
  if (m.senderId.isNotEmpty && m.senderId == myUserId) return null;
  final text = m.attachment != null
      ? m.content.trim()
      : parseChatAttachment(m.content).caption;
  if (text.isEmpty) return null;
  final segments = parseMentionSegments(
    text,
    knownHandles: myHandles,
    myHandle: myHandles.isEmpty ? null : myHandles.first,
  );
  var hasAll = false;
  for (final s in segments) {
    if (s.kind == MentionKind.self || s.kind == MentionKind.user) {
      return MentionKind.self;
    }
    if (s.kind == MentionKind.all) {
      hasAll = true;
    }
  }
  return hasAll ? MentionKind.all : null;
}

/// Menyimpan notifikasi mention `@all` dan `@user` dari chat kelompok beserta status bacanya.
class MentionNotificationStore extends ChangeNotifier {
  MentionNotificationStore(this.session);

  final Session session;
  final Map<String, AppNotification> _items = <String, AppNotification>{};
  final Set<String> _readIds = <String>{};
  int _readAllBeforeMs = 0;
  String? _loadedUserId;
  bool _disposed = false;
  Future<void>? _syncInFlight;
  DateTime? _lastSyncedAt;

  String _readKey(String uid) => 'coora.mentions.read.$uid';
  String _readAllKey(String uid) => 'coora.mentions.read_all_ms.$uid';

  Future<void> ensureLoaded() async {
    final uid = session.user?.id;
    if (uid == null || uid.isEmpty || _loadedUserId == uid) return;
    final p = await SharedPreferences.getInstance();
    if (_disposed || session.user?.id != uid) return;
    _loadedUserId = uid;
    _readIds
      ..clear()
      ..addAll(p.getStringList(_readKey(uid)) ?? const []);
    _readAllBeforeMs = p.getInt(_readAllKey(uid)) ?? 0;
    _recomputeReadStates();
  }

  Future<void> _persist() async {
    final uid = session.user?.id;
    if (uid == null || uid.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_readKey(uid), _readIds.toList());
    await p.setInt(_readAllKey(uid), _readAllBeforeMs);
  }

  void _recomputeReadStates() {
    var changed = false;
    for (final entry in _items.entries.toList()) {
      final n = entry.value;
      final msgId = _messageIdFromNotif(n.id);
      final nextRead = n.isRead || _isRead(msgId, n.createdAt);
      if (nextRead != n.isRead) {
        _items[entry.key] = _copyWithRead(n, true);
        changed = true;
      }
    }
    if (changed && !_disposed) notifyListeners();
  }

  String _messageIdFromNotif(String id) =>
      id.startsWith('mention:') ? id.substring(8) : id;

  AppNotification _copyWithRead(AppNotification n, bool read) => AppNotification(
    id: n.id,
    workspaceId: n.workspaceId,
    taskId: n.taskId,
    kind: n.kind,
    title: n.title,
    body: n.body,
    isRead: read,
    createdAt: n.createdAt,
  );

  bool _isRead(String msgId, DateTime createdAt) =>
      _readIds.contains(msgId) ||
      (_readAllBeforeMs > 0 &&
          createdAt.toUtc().millisecondsSinceEpoch <= _readAllBeforeMs);

  int get unreadCount => _items.values.where((n) => !n.isRead).length;

  List<AppNotification> items({bool unreadOnly = false}) {
    final list = _items.values
        .where((n) => !unreadOnly || !n.isRead)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  /// Memasukkan [message] bila menyebut pengguna. Mengembalikan `true` bila ini mention baru yang belum dibaca.
  bool ingestMessage({
    required String workspaceId,
    required String workspaceName,
    required ChatMessage message,
    bool markAsRead = false,
  }) {
    final user = session.user;
    if (user == null || _disposed) return false;
    final kind = detectUserMentionInMessage(
      message,
      myUserId: user.id,
      myHandles: userMentionHandles(user),
    );
    final notifId = 'mention:${message.id}';
    if (kind == null) {
      if (_items.remove(notifId) != null && !_disposed) {
        notifyListeners();
      }
      return false;
    }

    if (markAsRead) {
      final added = _readIds.add(message.id);
      if (added) _persist().ignore();
    }
    final read = markAsRead || _isRead(message.id, message.createdAt);
    final sender = message.senderName.trim().isEmpty
        ? tr('Anggota', 'Member')
        : message.senderName.trim();
    final title = kind == MentionKind.all
        ? tr(
            '$sender menyebut @all di $workspaceName',
            '$sender mentioned @all in $workspaceName',
          )
        : tr(
            '$sender menyebutmu di $workspaceName',
            '$sender mentioned you in $workspaceName',
          );

    final prev = _items[notifId];
    final preview = chatMessageDisplayPreview(message);
    final wasNewUnread = prev == null && !read;
    if (prev != null &&
        prev.title == title &&
        prev.body == preview &&
        prev.isRead == read) {
      return false;
    }
    _items[notifId] = AppNotification(
      id: notifId,
      workspaceId: workspaceId,
      kind: 'chat_mention',
      title: title,
      body: preview,
      isRead: read,
      createdAt: message.createdAt,
    );
    if (!_disposed) notifyListeners();
    return wasNewUnread;
  }

  void removeMessage(String messageId) {
    if (_items.remove('mention:$messageId') != null && !_disposed) {
      notifyListeners();
    }
  }

  Future<void> syncFromWorkspaces(
    List<WorkspaceSummary> workspaces, {
    bool force = false,
  }) {
    if (!session.isSignedIn || workspaces.isEmpty) return Future.value();
    final now = DateTime.now();
    if (!force &&
        _lastSyncedAt != null &&
        now.difference(_lastSyncedAt!) < const Duration(seconds: 15)) {
      return _syncInFlight ?? Future.value();
    }
    if (_syncInFlight != null) return _syncInFlight!;
    final future = _runSync(workspaces);
    _syncInFlight = future;
    future.whenComplete(() {
      if (identical(_syncInFlight, future)) _syncInFlight = null;
    });
    return future;
  }

  Future<void> _runSync(List<WorkspaceSummary> workspaces) async {
    await ensureLoaded();
    final cutoff = DateTime.now().subtract(const Duration(days: 14));
    await Future.wait(
      workspaces.take(12).map((w) async {
        try {
          final msgs = await session.api.messages(w.id);
          if (_disposed) return;
          for (final m in msgs) {
            if (m.createdAt.isBefore(cutoff)) continue;
            ingestMessage(
              workspaceId: w.id,
              workspaceName: w.name,
              message: m,
            );
          }
        } catch (_) {
          // Kegagalan satu workspace tidak boleh menghentikan sinkronisasi workspace lain.
        }
      }),
    );
    _lastSyncedAt = DateTime.now();
  }

  Future<void> markRead(String notificationId) async {
    final msgId = _messageIdFromNotif(notificationId);
    _readIds.add(msgId);
    final existing = _items[notificationId];
    if (existing != null && !existing.isRead) {
      _items[notificationId] = _copyWithRead(existing, true);
      if (!_disposed) notifyListeners();
    }
    await _persist();
  }

  Future<void> markWorkspaceRead(String workspaceId) async {
    await ensureLoaded();
    var changed = false;
    for (final entry in _items.entries.toList()) {
      final n = entry.value;
      if (n.workspaceId != workspaceId || n.isRead) continue;
      _readIds.add(_messageIdFromNotif(n.id));
      _items[entry.key] = _copyWithRead(n, true);
      changed = true;
    }
    if (changed) {
      if (!_disposed) notifyListeners();
      await _persist();
    }
  }

  Future<void> markAllRead() async {
    _readAllBeforeMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    var changed = false;
    for (final entry in _items.entries.toList()) {
      if (!entry.value.isRead) {
        _items[entry.key] = _copyWithRead(entry.value, true);
        changed = true;
      }
    }
    if (changed && !_disposed) notifyListeners();
    await _persist();
  }

  void clear() {
    _items.clear();
    _readIds.clear();
    _readAllBeforeMs = 0;
    _loadedUserId = null;
    _lastSyncedAt = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
