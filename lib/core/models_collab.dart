import 'dart:convert';

import 'i18n.dart';

DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.parse(v).toLocal() : null;

class ChatServerAttachment {
  const ChatServerAttachment({
    required this.id,
    required this.kind,
    required this.fileName,
    required this.fileUrl,
    required this.mimeType,
    required this.sizeBytes,
    this.durationSeconds = 0,
    this.isVoiceNote = false,
  });

  final String id;
  final String kind;
  final String fileName;
  final String fileUrl;
  final String mimeType;
  final int sizeBytes;
  final int durationSeconds;
  final bool isVoiceNote;

  ChatServerAttachment copyWith({int? sizeBytes, int? durationSeconds}) =>
      ChatServerAttachment(
        id: id,
        kind: kind,
        fileName: fileName,
        fileUrl: fileUrl,
        mimeType: mimeType,
        sizeBytes: sizeBytes ?? this.sizeBytes,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        isVoiceNote: isVoiceNote,
      );

  static int _parseInt(Object? v) => switch (v) {
    int n => n,
    num n => n.round(),
    String s => int.tryParse(s) ?? 0,
    _ => 0,
  };

  static int _firstPositiveInt(List<Object?> candidates) {
    for (final c in candidates) {
      final parsed = _parseInt(c);
      if (parsed > 0) return parsed;
    }
    return 0;
  }

  static ChatServerAttachment? fromMessageJson(Map<String, dynamic> j) {
    final msgType = (j['message_type'] as String? ?? '').trim().toLowerCase();
    final attMap = j['attachment'] is Map
        ? Map<String, dynamic>.from(j['attachment'] as Map)
        : null;
    final vnMap = j['voice_note'] is Map
        ? Map<String, dynamic>.from(j['voice_note'] as Map)
        : null;

    final voiceId = ((j['voice_note_id'] as String?) ??
            (vnMap?['id'] as String?) ??
            '')
        .trim();
    final attId = ((j['attachment_id'] as String?) ??
            (attMap?['id'] as String?) ??
            '')
        .trim();
    final rawUrl = ((j['attachment_url'] as String?) ??
            (j['voice_note_url'] as String?) ??
            (j['file_url'] as String?) ??
            (attMap?['file_url'] as String?) ??
            (attMap?['url'] as String?) ??
            (vnMap?['file_url'] as String?) ??
            (vnMap?['url'] as String?) ??
            '')
        .trim();

    if (voiceId.isEmpty && attId.isEmpty && rawUrl.isEmpty) {
      return null;
    }

    final isVoice = voiceId.isNotEmpty ||
        msgType == 'voice_note' ||
        vnMap != null ||
        ((j['voice_note_url'] as String? ?? '').trim().isNotEmpty);

    final rawKind = ((j['attachment_kind'] as String?) ??
            (attMap?['kind'] as String?) ??
            msgType)
        .trim()
        .toLowerCase();
    final kind = switch (rawKind) {
      'image' => 'image',
      'audio' || 'voice_note' => 'audio',
      _ => isVoice ? 'audio' : 'document',
    };

    final rawName = ((j['attachment_name'] as String?) ??
            (j['file_name'] as String?) ??
            (attMap?['file_name'] as String?) ??
            (attMap?['name'] as String?) ??
            (vnMap?['file_name'] as String?) ??
            '')
        .trim();
    final fileName = rawName.isNotEmpty
        ? rawName
        : (kind == 'audio' ? 'voice-note.webm' : 'attachment');

    final rawMime = ((j['attachment_mime'] as String?) ??
            (j['attachment_mime_type'] as String?) ??
            (j['mime_type'] as String?) ??
            (attMap?['mime_type'] as String?) ??
            (vnMap?['mime_type'] as String?) ??
            '')
        .trim();
    final mimeType = rawMime.isNotEmpty
        ? rawMime
        : switch (kind) {
            'image' => 'image/jpeg',
            'audio' => 'audio/webm',
            _ => 'application/octet-stream',
          };

    final sizeBytes = _firstPositiveInt([
      j['attachment_size'],
      j['attachment_size_bytes'],
      j['file_size'],
      j['file_size_bytes'],
      j['size_bytes'],
      j['size'],
      attMap?['size_bytes'],
      attMap?['file_size'],
      attMap?['file_size_bytes'],
      attMap?['attachment_size'],
      attMap?['size'],
      vnMap?['size_bytes'],
      vnMap?['file_size'],
      vnMap?['size'],
    ]);
    final durationSeconds = _firstPositiveInt([
      j['voice_note_duration_seconds'],
      j['duration_seconds'],
      j['attachment_duration_seconds'],
      attMap?['duration_seconds'],
      vnMap?['duration_seconds'],
    ]);

    return ChatServerAttachment(
      id: isVoice && voiceId.isNotEmpty ? voiceId : attId,
      kind: kind,
      fileName: fileName,
      fileUrl: rawUrl,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      durationSeconds: durationSeconds,
      isVoiceNote: isVoice,
    );
  }
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.content,
    required this.createdAt,
    this.replyToId,
    this.editedAt,
    this.messageType = 'text',
    this.attachment,
  });
  final String id, senderId, senderName, content, messageType;
  final String? replyToId;
  final DateTime createdAt;
  final DateTime? editedAt;
  final ChatServerAttachment? attachment;

  ChatMessage copyWith({
    String? senderName,
    String? content,
    String? replyToId,
    DateTime? editedAt,
    String? messageType,
    ChatServerAttachment? attachment,
  }) => ChatMessage(
    id: id,
    senderId: senderId,
    senderName: senderName ?? this.senderName,
    content: content ?? this.content,
    replyToId: replyToId ?? this.replyToId,
    createdAt: createdAt,
    editedAt: editedAt ?? this.editedAt,
    messageType: messageType ?? this.messageType,
    attachment: attachment ?? this.attachment,
  );

  factory ChatMessage.fromJson(Map<String, dynamic> j) {
    final replyRaw = j['reply_to_id'] as String?;
    final serverAttachment = ChatServerAttachment.fromMessageJson(j);
    final rawType = (j['message_type'] as String? ?? '').trim().toLowerCase();
    return ChatMessage(
      id: j['id'] as String,
      senderId: j['sender_id'] as String? ?? '',
      senderName: j['sender_name'] as String? ?? tr('Anggota', 'Member'),
      content: j['content'] as String? ?? '',
      replyToId: replyRaw != null && replyRaw.isNotEmpty ? replyRaw : null,
      createdAt: _date(j['created_at']) ?? DateTime.now(),
      editedAt: _date(j['edited_at']),
      messageType: rawType.isNotEmpty
          ? rawType
          : (serverAttachment?.kind ?? 'text'),
      attachment: serverAttachment,
    );
  }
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
  VoiceParticipantInfo(this.userId, this.displayName, {this.avatarUrl = ''});
  final String userId, displayName, avatarUrl;

  factory VoiceParticipantInfo.fromJson(Map<String, dynamic> j) =>
      VoiceParticipantInfo(
        j['user_id'] as String? ?? '',
        j['display_name'] as String? ?? tr('Anggota', 'Member'),
        avatarUrl: j['avatar_url'] as String? ?? '',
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

class CreatedInvite {
  CreatedInvite({required this.token, this.expiresAt});
  final String token;
  final DateTime? expiresAt;
}

class VoicePeer {
  VoicePeer(this.id, this.name, {this.muted = false, this.speaking = false});
  final String id, name;
  final bool muted, speaking;

  factory VoicePeer.fromJson(Map<String, dynamic> j) {
    final rawName = (j['name'] as String? ?? '').trim();
    return VoicePeer(
      j['id'] as String? ?? '',
      rawName.isEmpty ? tr('Anggota', 'Member') : rawName,
      muted: j['muted'] as bool? ?? false,
      speaking: j['speaking'] as bool? ?? false,
    );
  }
}

List<VoicePeer> parseVoicePeersJson(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! List) return const [];
  return decoded
      .whereType<Map>()
      .map((e) => VoicePeer.fromJson(Map<String, dynamic>.from(e)))
      .toList();
}

String voiceLobbySummary(List<VoiceParticipantInfo> participants) {
  if (participants.isEmpty) {
    return tr(
      'Belum ada yang di voice. Mulai ngobrol, anggota lain bisa menyusul.',
      'Nobody is in voice yet. Start talking and others can join.',
    );
  }
  final names = [
    for (final p in participants)
      p.displayName.trim().isEmpty
          ? tr('Anggota', 'Member')
          : p.displayName.trim(),
  ];
  if (names.length == 1) {
    return tr('${names[0]} sedang di voice', '${names[0]} is in voice');
  }
  if (names.length == 2) {
    return tr(
      '${names[0]} dan ${names[1]} sedang di voice',
      '${names[0]} and ${names[1]} are in voice',
    );
  }
  return tr(
    '${names[0]}, ${names[1]}, dan ${names.length - 2} lainnya sedang di voice',
    '${names[0]}, ${names[1]}, and ${names.length - 2} others are in voice',
  );
}
