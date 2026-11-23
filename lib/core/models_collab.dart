DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.parse(v).toLocal() : null;

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.content,
    required this.createdAt,
    this.editedAt,
  });
  final String id, senderId, senderName, content;
  final DateTime createdAt;
  final DateTime? editedAt;

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    id: j['id'] as String,
    senderId: j['sender_id'] as String? ?? '',
    senderName: j['sender_name'] as String? ?? 'Anggota',
    content: j['content'] as String? ?? '',
    createdAt: _date(j['created_at']) ?? DateTime.now(),
    editedAt: _date(j['edited_at']),
  );
}

class AppNotification {
  AppNotification({
    required this.id,
    required this.workspaceId,
    this.taskId,
    required this.kind,
    required this.title,
    required this.body,
    required this.isRead,
    required this.createdAt,
  });
  final String id, workspaceId, kind, title, body;
  final String? taskId;
  final bool isRead;
  final DateTime createdAt;

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String? ?? '',
    taskId: j['task_id'] as String?,
    kind: j['kind'] as String? ?? '',
    title: j['title'] as String? ?? '',
    body: j['body'] as String? ?? '',
    isRead: j['is_read'] as bool? ?? false,
    createdAt: _date(j['created_at']) ?? DateTime.now(),
  );
}

class NotificationPage {
  NotificationPage(this.items, this.unread);
  final List<AppNotification> items;
  final int unread;
}

class Invitation {
  Invitation({
    required this.id,
    required this.expiresAt,
    this.acceptedAt,
    this.revokedAt,
  });
  final String id;
  final DateTime expiresAt;
  final DateTime? acceptedAt, revokedAt;

  bool get isActive =>
      revokedAt == null &&
      acceptedAt == null &&
      expiresAt.isAfter(DateTime.now());

  factory Invitation.fromJson(Map<String, dynamic> j) => Invitation(
    id: j['id'] as String,
    expiresAt: _date(j['expires_at']) ?? DateTime.now(),
    acceptedAt: _date(j['accepted_at']),
    revokedAt: _date(j['revoked_at']),
  );
}

class VoiceParticipantInfo {
  VoiceParticipantInfo(this.userId, this.displayName);
  final String userId, displayName;

  factory VoiceParticipantInfo.fromJson(Map<String, dynamic> j) =>
      VoiceParticipantInfo(
        j['user_id'] as String? ?? '',
        j['display_name'] as String? ?? 'Anggota',
      );
}

class VoiceStatus {
  VoiceStatus({required this.configured, required this.participants});
  final bool configured;
  final List<VoiceParticipantInfo> participants;

  factory VoiceStatus.fromJson(Map<String, dynamic> j) => VoiceStatus(
    configured: j['configured'] as bool? ?? false,
    participants: (j['participants'] as List? ?? const [])
        .map(
          (e) => VoiceParticipantInfo.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
  );
}

class VoiceToken {
  VoiceToken(this.url, this.token);
  final String url, token;
}
