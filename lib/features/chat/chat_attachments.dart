import 'dart:convert';
import 'dart:math' as math;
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

String normalizeChatImageMime(String rawMime, String fileName) {
  final mime = rawMime.trim().toLowerCase().split(';').first.trim();
  if (mime == 'image/jpg' || mime == 'image/pjpeg' || mime == 'image/jfif') {
    return 'image/jpeg';
  }
  if (mime.isNotEmpty && mime != 'application/octet-stream') {
    return mime;
  }
  final cleanName = fileName.trim();
  final dot = cleanName.lastIndexOf('.');
  final ext = (dot >= 0 && dot + 1 < cleanName.length)
      ? cleanName.substring(dot + 1).toLowerCase()
      : '';
  return switch (ext) {
    'jpg' || 'jpeg' || 'jfif' => 'image/jpeg',
    'png' => 'image/png',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    _ => mime.isNotEmpty ? mime : 'application/octet-stream',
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
    this.waveformPeaks,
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
  final List<double>? waveformPeaks;

  factory ChatAttachment.fromServer(
    ChatServerAttachment s, {
    required String workspaceId,
  }) {
    final normalizedMime = normalizeChatImageMime(s.mimeType, s.fileName);
    final isImageMime = normalizedMime == 'image/jpeg' ||
        normalizedMime == 'image/png' ||
        normalizedMime == 'image/gif' ||
        normalizedMime == 'image/webp' ||
        (normalizedMime.startsWith('image/') &&
            !normalizedMime.contains('svg'));
    final kind = switch (s.kind) {
      'image' => ChatAttachmentKind.image,
      'audio' => ChatAttachmentKind.audio,
      _ => (!s.isVoiceNote && isImageMime)
          ? ChatAttachmentKind.image
          : ChatAttachmentKind.file,
    };
    final fallbackUrl = s.isVoiceNote
        ? '/api/v1/workspaces/$workspaceId/voice-notes/${s.id}'
        : '/api/v1/workspaces/$workspaceId/attachments/${s.id}';
    return ChatAttachment(
      kind: kind,
      name: s.fileName,
      mimeType: kind == ChatAttachmentKind.image ? normalizedMime : s.mimeType,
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

String fileCardSubtitle(ChatAttachment att, {int? resolvedSizeBytes}) {
  final byteLen = att.bytes?.length ?? 0;
  final size = (resolvedSizeBytes != null && resolvedSizeBytes > 0)
      ? resolvedSizeBytes
      : (att.sizeBytes > 0 ? att.sizeBytes : byteLen);
  if (size > 0) return formatFileSize(size);
  final dot = att.name.lastIndexOf('.');
  if (dot >= 0 && dot + 1 < att.name.length) {
    final ext = att.name.substring(dot + 1).trim().toUpperCase();
    if (ext.isNotEmpty && ext.length <= 6 && !ext.contains(' ')) {
      return '$ext · ${tr('Dokumen', 'Document')}';
    }
  }
  return tr('Dokumen', 'Document');
}

List<double> resampleWaveformPeaks(List<double> raw, {int targetCount = 36}) {
  if (raw.isEmpty || targetCount <= 0) return const [];
  final out = List<double>.filled(targetCount, 0.14);
  if (raw.length >= targetCount) {
    for (var b = 0; b < targetCount; b++) {
      final start = (b * raw.length) ~/ targetCount;
      final end = math.max(start + 1, ((b + 1) * raw.length) ~/ targetCount);
      var maxPeak = 0.0;
      var sum = 0.0;
      var count = 0;
      for (var i = start; i < end && i < raw.length; i++) {
        final v = raw[i].isFinite ? raw[i].clamp(0.0, 1.0) : 0.0;
        if (v > maxPeak) maxPeak = v;
        sum += v;
        count++;
      }
      final avg = count > 0 ? sum / count : 0.0;
      out[b] = maxPeak * 0.7 + avg * 0.3;
    }
  } else {
    final denom = math.max(1, targetCount - 1);
    for (var b = 0; b < targetCount; b++) {
      final pos = raw.length == 1 ? 0.0 : (b * (raw.length - 1)) / denom;
      final idx = pos.floor().clamp(0, raw.length - 1);
      final next = math.min(idx + 1, raw.length - 1);
      final frac = pos - idx;
      final v0 = raw[idx].isFinite ? raw[idx].clamp(0.0, 1.0) : 0.0;
      final v1 = raw[next].isFinite ? raw[next].clamp(0.0, 1.0) : 0.0;
      out[b] = v0 + (v1 - v0) * frac;
    }
  }
  var maxVal = 0.0;
  for (final v in out) {
    if (v > maxVal) maxVal = v;
  }
  if (maxVal > 0.08) {
    for (var i = 0; i < out.length; i++) {
      out[i] = ((out[i] / maxVal) * 0.96).clamp(0.12, 1.0);
    }
  } else {
    for (var i = 0; i < out.length; i++) {
      out[i] = out[i].clamp(0.12, 1.0);
    }
  }
  return out;
}

List<double> fallbackWaveformBars(String seed, {int count = 36}) {
  if (count <= 0) return const [];
  var h = 0x811c9dc5;
  for (final code in seed.codeUnits) {
    h ^= code;
    h = (h * 0x01000193) & 0x7fffffff;
  }
  if (h == 0) h = 0x45d9f3b;
  var state = h;
  return List<double>.generate(count, (i) {
    state ^= (state << 13) & 0x7fffffff;
    state ^= (state >> 17);
    state ^= (state << 5) & 0x7fffffff;
    final rand = (state & 0xffff) / 65535.0;
    final t = i / math.max(1, count - 1);
    final envelope = 0.72 + 0.28 * math.sin(t * math.pi);
    final phrase = 0.65 + 0.35 * (0.5 + 0.5 * math.sin(t * 9.5 + (h % 7)));
    return (0.16 + 0.80 * rand * envelope * phrase).clamp(0.16, 0.96);
  });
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
