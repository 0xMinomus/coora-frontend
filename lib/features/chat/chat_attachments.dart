import 'dart:convert';
import 'dart:typed_data';

import '../../core/i18n.dart';
import '../../core/models_collab.dart';

enum ChatAttachmentKind {
  image('image'),
  audio('audio'),
  file('file');

  const ChatAttachmentKind(this.wire);
  final String wire;

  static ChatAttachmentKind parse(String? raw) => switch (raw) {
    'image' => ChatAttachmentKind.image,
    'audio' => ChatAttachmentKind.audio,
    _ => ChatAttachmentKind.file,
  };
}

class ChatAttachment {
  const ChatAttachment({
    required this.kind,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    this.durationSeconds = 0,
    this.dataUrl = '',
    this.bytes,
    this.remoteUrl = '',
    this.isVoiceNote = false,
  });

  final ChatAttachmentKind kind;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final int durationSeconds;
  final String dataUrl;
  final Uint8List? bytes;
  final String remoteUrl;
  final bool isVoiceNote;

  factory ChatAttachment.fromServer(
    ChatServerAttachment s, {
    required String workspaceId,
  }) {
    final kind = switch (s.kind) {
      'image' => ChatAttachmentKind.image,
      'audio' => ChatAttachmentKind.audio,
      _ => ChatAttachmentKind.file,
    };
    final fallbackUrl = s.isVoiceNote
        ? '/api/v1/workspaces/$workspaceId/voice-notes/${s.id}'
        : '/api/v1/workspaces/$workspaceId/attachments/${s.id}';
    return ChatAttachment(
      kind: kind,
      name: s.fileName,
      mimeType: s.mimeType,
      sizeBytes: s.sizeBytes,
      durationSeconds: s.durationSeconds,
      remoteUrl: s.fileUrl.isNotEmpty ? s.fileUrl : (s.id.isNotEmpty ? fallbackUrl : ''),
      isVoiceNote: s.isVoiceNote,
    );
  }

  Map<String, dynamic> toJson() => {
    'k': kind.wire,
    'n': name,
    'm': mimeType,
    's': sizeBytes,
    if (durationSeconds > 0) 'du': durationSeconds,
    'd': dataUrl,
  };

  factory ChatAttachment.fromJson(Map<String, dynamic> j) => ChatAttachment(
    kind: ChatAttachmentKind.parse(j['k'] as String?),
    name: (j['n'] as String? ?? 'file').trim(),
    mimeType: (j['m'] as String? ?? 'application/octet-stream').trim(),
    sizeBytes: j['s'] as int? ?? 0,
    durationSeconds: j['du'] as int? ?? 0,
    dataUrl: j['d'] as String? ?? '',
  );
}

const _attPrefix = '[[coora-att:';
const _attSuffix = ']]';

String encodeChatAttachment(ChatAttachment att, {String caption = ''}) {
  final header = '$_attPrefix${jsonEncode(att.toJson())}$_attSuffix';
  final cleanCaption = caption.trim();
  if (cleanCaption.isEmpty) return header;
  return '$header\n$cleanCaption';
}

int? _findJsonObjectEnd(String s, int start) {
  if (start >= s.length || s[start] != '{') return null;
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < s.length; i++) {
    final ch = s[i];
    if (escaped) {
      escaped = false;
      continue;
    }
    if (inString) {
      if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
    } else if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return null;
}

({ChatAttachment? attachment, String caption}) parseChatAttachment(
  String content,
) {
  if (!content.startsWith(_attPrefix)) {
    return (attachment: null, caption: content);
  }
  final jsonStart = _attPrefix.length;
  final jsonEnd = _findJsonObjectEnd(content, jsonStart);
  if (jsonEnd == null) {
    return (attachment: null, caption: content);
  }
  final afterJson = jsonEnd + 1;
  if (!content.startsWith(_attSuffix, afterJson)) {
    return (attachment: null, caption: content);
  }
  try {
    final rawJson = content.substring(jsonStart, afterJson);
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      return (attachment: null, caption: content);
    }
    final att = ChatAttachment.fromJson(Map<String, dynamic>.from(decoded));
    if (att.dataUrl.isEmpty) {
      return (attachment: null, caption: content);
    }
    final caption = content.substring(afterJson + _attSuffix.length).trim();
    return (attachment: att, caption: caption);
  } catch (_) {
    return (attachment: null, caption: content);
  }
}

({ChatAttachment? attachment, String caption}) resolveChatMessageAttachment(
  ChatMessage m, {
  required String workspaceId,
}) {
  final server = m.attachment;
  if (server != null) {
    return (
      attachment: ChatAttachment.fromServer(server, workspaceId: workspaceId),
      caption: m.content.trim(),
    );
  }
  return parseChatAttachment(m.content);
}

String formatAttachmentPreviewLabel(ChatAttachment att, {String caption = ''}) {
  final prefix = switch (att.kind) {
    ChatAttachmentKind.image => tr('Foto', 'Photo'),
    ChatAttachmentKind.audio => tr(
      'Voice note (${formatDurationSeconds(att.durationSeconds)})',
      'Voice note (${formatDurationSeconds(att.durationSeconds)})',
    ),
    ChatAttachmentKind.file => att.name,
  };
  final cleanCaption = caption.trim();
  if (cleanCaption.isEmpty) return prefix;
  return '$prefix: $cleanCaption';
}

String chatMessageDisplayPreview(ChatMessage m) {
  final server = m.attachment;
  if (server != null) {
    final att = ChatAttachment.fromServer(server, workspaceId: '');
    return formatAttachmentPreviewLabel(att, caption: m.content);
  }
  return chatMessagePreviewText(m.content);
}

String chatMessagePreviewText(String content) {
  final parsed = parseChatAttachment(content);
  final att = parsed.attachment;
  if (att == null) return content;
  return formatAttachmentPreviewLabel(att, caption: parsed.caption);
}

String formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String formatDurationSeconds(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final m = s ~/ 60;
  final rem = s % 60;
  return '$m:${rem.toString().padLeft(2, '0')}';
}

class EmojiCategory {
  const EmojiCategory({
    this.iconKey = 'smileys',
    required this.idLabel,
    required this.enLabel,
    required this.emojis,
  });

  final String iconKey;
  final String idLabel;
  final String enLabel;
  final List<String> emojis;

  String get label => tr(idLabel, enLabel);
}

const kChatEmojiCategories = <EmojiCategory>[
  EmojiCategory(
    iconKey: 'smileys',
    idLabel: 'Ekspresi & Orang',
    enLabel: 'Smileys & People',
    emojis: [
      '😀', '😃', '😄', '😁', '😆', '😅', '🤣', '😂',
      '🙂', '🙃', '😉', '😊', '😇', '🥰', '😍', '🤩',
      '😘', '😗', '😋', '😛', '😜', '🤪', '😝', '🤑',
      '🤗', '🤭', '🤫', '🤔', '🫡', '🤐', '🤨', '😐',
      '😑', '😶', '😏', '😒', '🙄', '😬', '😮‍💨', '😌',
      '😔', '😪', '😴', '😷', '🤒', '🤕', '🥳', '😎',
      '🤓', '🧐', '😕', '😟', '😮', '😯', '😲', '😳',
      '🥺', '🥹', '😢', '😭', '😤', '😠', '😡', '🤯',
    ],
  ),
  EmojiCategory(
    iconKey: 'gestures',
    idLabel: 'Gestur & Hati',
    enLabel: 'Gestures & Hearts',
    emojis: [
      '👍', '👎', '👌', '🤌', '🤏', '✌️', '🤞', '🫰',
      '🤟', '🤘', '🤙', '👈', '👉', '👆', '👇', '☝️',
      '👋', '🤚', '🖐️', '✋', '🖖', '👏', '🙌', '🫶',
      '👐', '🤲', '🤝', '🙏', '✍️', '💪', '👀', '🧠',
      '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍',
    ],
  ),
  EmojiCategory(
    iconKey: 'animals',
    idLabel: 'Hewan & Alam',
    enLabel: 'Animals & Nature',
    emojis: [
      '🐶', '🐱', '🐭', '🐹', '🐰', '🦊', '🐻', '🐼',
      '🐨', '🐯', '🦁', '🐮', '🐷', '🐸', '🐵', '🐔',
      '🐧', '🐦', '🦉', '🦋', '🐝', '🐢', '🐙', '🐬',
      '🌸', '🌺', '🌻', '🌷', '🌱', '🌿', '🍀', '🌳',
      '🌞', '🌙', '⭐', '🌟', '⚡', '🔥', '🌈', '☁️',
    ],
  ),
  EmojiCategory(
    iconKey: 'food',
    idLabel: 'Makanan & Minuman',
    enLabel: 'Food & Drink',
    emojis: [
      '🍎', '🍊', '🍋', '🍌', '🍉', '🍇', '🍓', '🍒',
      '🍑', '🥭', '🍍', '🥑', '🍅', '🌽', '🥕', '🍞',
      '🥐', '🧀', '🍳', '🍔', '🍟', '🍕', '🌮', '🍜',
      '🍝', '🍣', '🍤', '🍙', '🍰', '🧁', '🍩', '🍪',
      '☕', '🍵', '🧋', '🥤', '🧃', '🍺', '🍻', '🥂',
    ],
  ),
  EmojiCategory(
    iconKey: 'activity',
    idLabel: 'Aktivitas & Olahraga',
    enLabel: 'Activities & Sports',
    emojis: [
      '⚽', '🏀', '🏈', '⚾', '🎾', '🏐', '🏓', '🏸',
      '🥊', '⛳', '🎯', '🎳', '🎮', '🕹️', '🎲', '🧩',
      '♟️', '🎭', '🎨', '🎤', '🎧', '🎼', '🎹', '🎸',
      '🎬', '📷', '🏆', '🥇', '🥈', '🥉', '🎖️', '🎉',
      '🎊', '🎈', '🎁', '🎂', '✨', '🎇', '🎆', '🪩',
    ],
  ),
  EmojiCategory(
    iconKey: 'travel',
    idLabel: 'Perjalanan & Tempat',
    enLabel: 'Travel & Places',
    emojis: [
      '🚗', '🚕', '🚌', '🚑', '🚒', '🚲', '🛵', '🏍️',
      '🚆', '🚇', '✈️', '🚀', '🛸', '⛵', '🚢', '🗺️',
      '🧭', '⛰️', '🏔️', '🏕️', '🏖️', '🏝️', '🏙️', '🏠',
      '🏫', '🏢', '🏥', '🏦', '🏛️', '🗽', '🌅', '🌃',
    ],
  ),
  EmojiCategory(
    iconKey: 'objects',
    idLabel: 'Objek & Simbol',
    enLabel: 'Objects & Symbols',
    emojis: [
      '💻', '🖥️', '⌨️', '📱', '☎️', '🔋', '🔌', '💡',
      '🔦', '🕯️', '💸', '💳', '💎', '⚖️', '🔧', '🔨',
      '🛠️', '⚙️', '🔗', '📎', '📌', '📍', '✂️', '📝',
      '📖', '📚', '📅', '📊', '📈', '📁', '🔔', '🔒',
      '🔑', '✅', '❌', '❗', '❓', '💯', '🚀', '💬',
    ],
  ),
];
