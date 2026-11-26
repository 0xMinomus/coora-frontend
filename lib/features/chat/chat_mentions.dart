import '../../core/models.dart';

String _normalizeTag(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '.')
    .replaceAll(RegExp(r'^\.+|\.+$'), '');

String _normalizeUsername(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9_.]+'), '.')
    .replaceAll(RegExp(r'\.{2,}'), '.')
    .replaceAll(RegExp(r'^\.+|\.+$'), '');

/// Menghasilkan handle mention utama (memprioritaskan `@username`, lalu fallback display name).
String memberMentionHandle(Member m) {
  final explicit = _normalizeUsername(m.username);
  if (explicit.isNotEmpty) return explicit;
  if (m.email.toLowerCase().endsWith('@$usernameDomain')) {
    final local = m.email.substring(0, m.email.length - usernameDomain.length - 1);
    final byAccount = _normalizeUsername(local);
    if (byAccount.isNotEmpty) return byAccount;
  }
  final byName = _normalizeTag(m.displayName);
  if (byName.isNotEmpty) return byName;
  final emailLocal = m.email.split('@').first;
  final byEmail = _normalizeTag(emailLocal);
  return byEmail.isNotEmpty ? byEmail : 'member';
}

/// Mengumpulkan semua handle yang dikenali untuk [m] agar mention lama & `@username` tetap tersorot.
Set<String> memberMentionHandles(Member m) {
  final out = <String>{memberMentionHandle(m)};
  final explicit = _normalizeUsername(m.username);
  if (explicit.isNotEmpty) out.add(explicit);
  final byName = _normalizeTag(m.displayName);
  if (byName.isNotEmpty) out.add(byName);
  final emailLocal = m.email.split('@').first;
  final byEmail = _normalizeUsername(emailLocal);
  if (byEmail.isNotEmpty) out.add(byEmail);
  return out;
}

/// Posisi dan query mention aktif di belakang kursor input chat.
class ActiveMention {
  const ActiveMention({
    required this.start,
    required this.end,
    required this.query,
  });

  final int start;
  final int end;
  final String query;
}

final _tagChar = RegExp(r'[a-zA-Z0-9._-]');
final _whitespaceChar = RegExp(r'\s');
final _mentionPattern = RegExp(r'(^|(?<=\s))@([a-zA-Z0-9._-]+)');

/// Mendeteksi `@query` tepat di kiri kursor [cursorOffset] tanpa salah mengenali email.
ActiveMention? detectActiveMention(String text, int cursorOffset) {
  if (text.isEmpty || cursorOffset <= 0) return null;
  final clamped = cursorOffset.clamp(0, text.length);
  var i = clamped - 1;
  while (i >= 0 && _tagChar.hasMatch(text[i])) {
    i--;
  }
  if (i < 0 || text[i] != '@') return null;
  if (i > 0 && !_whitespaceChar.hasMatch(text[i - 1])) return null;
  return ActiveMention(
    start: i,
    end: clamped,
    query: text.substring(i + 1, clamped).toLowerCase(),
  );
}

/// Menyisipkan `@handle` menggantikan [active] pada [text] dan mengembalikan posisi kursor baru.
({String text, int cursorOffset}) applyMention(
  String text,
  ActiveMention active,
  String handle,
) {
  final before = text.substring(0, active.start);
  final after = text.substring(active.end);
  final hasSpaceAfter = after.startsWith(' ');
  final insert = hasSpaceAfter ? '@$handle' : '@$handle ';
  final nextText = '$before$insert$after';
  final nextCursor = before.length + insert.length + (hasSpaceAfter ? 1 : 0);
  return (text: nextText, cursorOffset: nextCursor);
}

enum MentionKind { plain, all, self, user }

class MentionSegment {
  const MentionSegment(this.text, this.kind);

  final String text;
  final MentionKind kind;
}

/// Memecah pesan menjadi segmen teks biasa dan mention yang dikenal (`@all`, `@user`).
List<MentionSegment> parseMentionSegments(
  String content, {
  required Set<String> knownHandles,
  String? myHandle,
}) {
  if (content.isEmpty) return const [];
  final normalizedMine = myHandle?.trim().toLowerCase();
  final segments = <MentionSegment>[];

  void addPlain(String value) {
    if (value.isEmpty) return;
    if (segments.isNotEmpty && segments.last.kind == MentionKind.plain) {
      final prev = segments.removeLast();
      segments.add(MentionSegment('${prev.text}$value', MentionKind.plain));
    } else {
      segments.add(MentionSegment(value, MentionKind.plain));
    }
  }

  var cursor = 0;
  for (final match in _mentionPattern.allMatches(content)) {
    if (match.start > cursor) {
      addPlain(content.substring(cursor, match.start));
    }
    final tag = match.group(2)!.toLowerCase();
    final MentionKind kind;
    if (tag == 'all') {
      kind = MentionKind.all;
    } else if (normalizedMine != null &&
        normalizedMine.isNotEmpty &&
        tag == normalizedMine) {
      kind = MentionKind.self;
    } else if (knownHandles.contains(tag)) {
      kind = MentionKind.user;
    } else {
      kind = MentionKind.plain;
    }
    if (kind == MentionKind.plain) {
      addPlain(match.group(0)!);
    } else {
      segments.add(MentionSegment(match.group(0)!, kind));
    }
    cursor = match.end;
  }
  if (cursor < content.length) {
    addPlain(content.substring(cursor));
  }
  return segments;
}
