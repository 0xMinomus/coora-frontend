import 'i18n.dart';

DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.parse(v).toLocal() : null;

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) f) =>
    (v as List? ?? const [])
        .map((e) => f(Map<String, dynamic>.from(e as Map)))
        .toList();

const usernameDomain = 'coora.invalid';

/// Tampilkan `@username` untuk akun username, email untuk akun lain.
String accountHandle(String email) => email.endsWith('@$usernameDomain')
    ? '@${email.substring(0, email.length - usernameDomain.length - 1)}'
    : email;

final _usernamePattern = RegExp(r'^[a-z0-9_]+(\.[a-z0-9_]+)*$');

String? validateUsername(String? raw) {
  final v = (raw ?? '').trim().toLowerCase();
  if (v.length < 3 || v.length > 20) {
    return tr(
      'Username 3 sampai 20 karakter.',
      'Username must be 3 to 20 characters.',
    );
  }
  if (!_usernamePattern.hasMatch(v)) {
    return tr(
      'Pakai huruf kecil, angka, titik, atau garis bawah.',
      'Use lowercase letters, numbers, dots, or underscores.',
    );
  }
  return null;
}

String suggestUsername(String email, String displayName) {
  final local = email.split('@').first.trim();
  var s = (local.isNotEmpty ? local : displayName).trim().toLowerCase();
  s = s
      .replaceAll(RegExp(r'[^a-z0-9_.]'), '.')
      .replaceAll(RegExp(r'\.{2,}'), '.')
      .replaceAll(RegExp(r'^\.+|\.+$'), '');
  if (s.length > 20) {
    s = s.substring(0, 20).replaceAll(RegExp(r'\.+$'), '');
  }
  if (s.length < 3) {
    s = '${s}user';
    if (s.length > 20) s = s.substring(0, 20);
  }
  return s;
}

const kUsernameCooldown = Duration(days: 7);

Duration? usernameCooldownRemaining(
  DateTime? lastChangedAt, {
  DateTime? now,
}) {
  if (lastChangedAt == null) return null;
  final ref = (now ?? DateTime.now()).toUtc();
  final unlockAt = lastChangedAt.toUtc().add(kUsernameCooldown);
  final rem = unlockAt.difference(ref);
  return rem > Duration.zero ? rem : null;
}

String formatUsernameCooldown(Duration remaining) {
  if (remaining.inDays >= 1) {
    final days = remaining.inDays;
    final hours = remaining.inHours.remainder(24);
    if (hours > 0) {
      return tr('$days hari $hours jam', '${days}d ${hours}h');
    }
    return tr('$days hari', '${days}d');
  }
  if (remaining.inHours >= 1) {
    return tr('${remaining.inHours} jam', '${remaining.inHours}h');
  }
  return tr('kurang dari 1 jam', 'less than 1 hour');
}

bool isUsernameTakenByOther(
  String candidate, {
  required String myUserId,
  required Iterable<Member> members,
}) {
  final clean = candidate.trim().toLowerCase();
  if (clean.isEmpty) return false;
  for (final m in members) {
    if (m.userId == myUserId) continue;
    final explicit = m.username.trim().toLowerCase();
    if (explicit.isNotEmpty) {
      if (explicit == clean) return true;
      continue;
    }
    if (m.email.isNotEmpty) {
      final derived = suggestUsername(m.email, m.displayName);
      if (derived == clean) return true;
      if (m.email.toLowerCase().endsWith('@$usernameDomain')) {
        final local = m.email
            .substring(0, m.email.length - usernameDomain.length - 1)
            .toLowerCase();
        if (local == clean) return true;
      }
    }
  }
  return false;
}

class User {
  User({
    required this.id,
    required this.email,
    required this.displayName,
    this.username = '',
    this.avatarUrl = '',
    this.usernameChangedAt,
    this.createdAt,
    this.updatedAt,
  });
  final String id, email, displayName, username, avatarUrl;
  final DateTime? usernameChangedAt, createdAt, updatedAt;

  String get handle => username.trim().isNotEmpty
      ? '@${username.trim().toLowerCase()}'
      : accountHandle(email);

  User copyWith({
    String? displayName,
    String? username,
    String? avatarUrl,
    DateTime? usernameChangedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => User(
    id: id,
    email: email,
    displayName: displayName ?? this.displayName,
    username: username ?? this.username,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    usernameChangedAt: usernameChangedAt ?? this.usernameChangedAt,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  factory User.fromJson(Map<String, dynamic> j) => User(
    id: j['id'] as String,
    email: j['email'] as String? ?? '',
    displayName: j['display_name'] as String? ?? '',
    username: _readUsername(j),
    avatarUrl: j['avatar_url'] as String? ?? '',
    usernameChangedAt: _date(j['username_changed_at']),
    createdAt: _date(j['created_at']),
    updatedAt: _date(j['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'display_name': displayName,
    'username': username,
    'avatar_url': avatarUrl,
    if (usernameChangedAt != null)
      'username_changed_at': usernameChangedAt!.toUtc().toIso8601String(),
    if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
    if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
  };
}

/// Akun baru Google punya `created_at` dan `updated_at` yang identik saat
/// login pertama; saat login ulang `updated_at` ikut maju sedangkan `created_at`
/// tetap waktu pendaftaran awal.
bool isNewlyCreatedUser(User u, {DateTime? now}) {
  final createdRaw = u.createdAt;
  if (createdRaw == null) return false;
  final ref = (now ?? DateTime.now()).toUtc();
  final created = createdRaw.toUtc();
  if (ref.difference(created).abs() > const Duration(minutes: 10)) {
    return false;
  }
  final updatedRaw = u.updatedAt;
  if (updatedRaw != null &&
      updatedRaw.toUtc().difference(created).abs() >
          const Duration(seconds: 10)) {
    return false;
  }
  return true;
}

class AuthResult {
  AuthResult(this.accessToken, this.refreshToken, this.user);
  final String accessToken, refreshToken;
  final User user;

  factory AuthResult.fromJson(Map<String, dynamic> j) => AuthResult(
    j['access_token'] as String,
    j['refresh_token'] as String,
    User.fromJson(Map<String, dynamic>.from(j['user'] as Map)),
  );
}

final _workspaceAvatarTag = RegExp(
  r'\[avatar:((?:data:image\/[a-zA-Z0-9.+_-]+;base64,[A-Za-z0-9+/=]+)|(?:https?:\/\/[^\s\]]+))\]',
);

({String description, String avatarUrl}) decodeWorkspaceMeta(String raw) {
  final m = _workspaceAvatarTag.firstMatch(raw);
  if (m == null) {
    return (description: raw.trim(), avatarUrl: '');
  }
  final avatarUrl = m.group(1) ?? '';
  final stripped = raw.replaceAll(_workspaceAvatarTag, '').trim();
  return (description: stripped, avatarUrl: avatarUrl);
}

String encodeWorkspaceMeta(String description, String avatarUrl) {
  final cleanDesc = decodeWorkspaceMeta(description).description;
  final cleanAvatar = avatarUrl.trim();
  if (cleanAvatar.isEmpty) return cleanDesc;
  if (cleanDesc.isEmpty) return '[avatar:$cleanAvatar]';
  return '$cleanDesc\n[avatar:$cleanAvatar]';
}

class GoogleOAuthStatus {
  const GoogleOAuthStatus({
    required this.connected,
    this.configured = true,
    this.googleEmail = '',
    this.hasDriveScope = true,
  });

  final bool connected, configured, hasDriveScope;
  final String googleEmail;
}

class Workspace {
  Workspace({
    required this.id,
    required this.name,
    this.description = '',
    this.avatarUrl = '',
    this.createdBy = '',
    this.myRole = 'member',
  });
  final String id, name, description, avatarUrl, createdBy, myRole;
  bool get isOwner => myRole == 'owner';

  factory Workspace.fromJson(Map<String, dynamic> j) {
    final meta = decodeWorkspaceMeta(j['description'] as String? ?? '');
    final directAvatar = (j['avatar_url'] as String? ?? '').trim();
    return Workspace(
      id: j['id'] as String,
      name: j['name'] as String? ?? '',
      description: meta.description,
      avatarUrl: directAvatar.isNotEmpty ? directAvatar : meta.avatarUrl,
      createdBy: j['created_by'] as String? ?? '',
      myRole: j['my_role'] as String? ?? 'member',
    );
  }
}

String _readUsername(Map<String, dynamic> j) =>
    ((j['username'] as String?) ??
            (j['user_name'] as String?) ??
            (j['handle'] as String?) ??
            '')
        .trim()
        .toLowerCase();

class Member {
  Member({
    required this.userId,
    required this.displayName,
    required this.email,
    required this.role,
    this.username = '',
    this.avatarUrl = '',
    this.joinedAt,
  });
  final String userId, displayName, email, role, username, avatarUrl;
  final DateTime? joinedAt;

  Member copyWith({
    String? displayName,
    String? username,
    String? avatarUrl,
  }) => Member(
    userId: userId,
    displayName: displayName ?? this.displayName,
    email: email,
    role: role,
    username: username ?? this.username,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    joinedAt: joinedAt,
  );

  factory Member.fromJson(Map<String, dynamic> j) {
    final nestedUser = j['user'] is Map
        ? Map<String, dynamic>.from(j['user'] as Map)
        : null;
    final rawUsername = _readUsername(j);
    final username = rawUsername.isNotEmpty || nestedUser == null
        ? rawUsername
        : _readUsername(nestedUser);
    return Member(
      userId: j['user_id'] as String,
      displayName: j['display_name'] as String? ?? '',
      email: j['email'] as String? ?? '',
      role: j['role'] as String? ?? 'member',
      username: username,
      avatarUrl: j['avatar_url'] as String? ?? '',
      joinedAt: _date(j['joined_at']),
    );
  }
}

/// Menyelaraskan profil terbaru akun aktif ke daftar anggota workspace agar perubahan
/// display name atau username langsung terbaca di mention dan header.
List<Member> syncMembersWithSessionUser(
  List<Member> members,
  User? currentUser,
) {
  if (currentUser == null || members.isEmpty) return members;
  var changed = false;
  final synced = <Member>[];
  for (final m in members) {
    if (m.userId != currentUser.id) {
      synced.add(m);
      continue;
    }
    final nextName = currentUser.displayName.trim().isNotEmpty
        ? currentUser.displayName.trim()
        : m.displayName;
    final nextUsername = currentUser.username.trim().isNotEmpty
        ? currentUser.username.trim().toLowerCase()
        : m.username;
    final nextAvatar = currentUser.avatarUrl.trim().isNotEmpty
        ? currentUser.avatarUrl.trim()
        : m.avatarUrl;
    if (nextName != m.displayName ||
        nextUsername != m.username ||
        nextAvatar != m.avatarUrl) {
      changed = true;
      synced.add(
        m.copyWith(
          displayName: nextName,
          username: nextUsername,
          avatarUrl: nextAvatar,
        ),
      );
    } else {
      synced.add(m);
    }
  }
  return changed ? synced : members;
}

List<Member> sortMembersByJoinOrder(List<Member> members) {
  final indexed = members.indexed.toList();
  indexed.sort((a, b) {
    final aj = a.$2.joinedAt?.toUtc();
    final bj = b.$2.joinedAt?.toUtc();
    if (aj != null && bj != null) {
      final cmp = aj.compareTo(bj);
      if (cmp != 0) return cmp;
    } else if (aj != null || bj != null) {
      return aj != null ? -1 : 1;
    }
    return a.$1.compareTo(b.$1);
  });
  return [for (final item in indexed) item.$2];
}

String? resolveWorkspaceOwnerId(Workspace w, List<Member> members) {
  if (members.isEmpty) {
    return w.createdBy.isNotEmpty ? w.createdBy : null;
  }
  if (w.createdBy.isNotEmpty && members.any((m) => m.userId == w.createdBy)) {
    return w.createdBy;
  }
  final sorted = sortMembersByJoinOrder(members);
  return (sorted.where((m) => m.role == 'owner').firstOrNull ?? sorted.first)
      .userId;
}

Member? nextWorkspaceOwner(String leavingOwnerId, List<Member> members) =>
    sortMembersByJoinOrder(
      members.where((m) => m.userId != leavingOwnerId).toList(),
    ).firstOrNull;

String workspaceRoleLabel(Member m, String? ownerId) {
  if (ownerId != null && m.userId == ownerId) return 'Owner';
  if (m.role == 'owner') return tr('Koordinator', 'Coordinator');
  return tr('Anggota', 'Member');
}

/// Hanya Owner workspace yang boleh menurunkan Koordinator menjadi Anggota.
bool canDemoteMember({
  required String? actorId,
  required String? ownerId,
  required Member target,
}) =>
    actorId != null &&
    ownerId != null &&
    actorId == ownerId &&
    target.userId != ownerId &&
    target.role == 'owner';

/// Owner tidak bisa dikeluarkan siapa pun; Koordinator hanya bisa dikeluarkan oleh Owner.
bool canRemoveOtherMember({
  required String? actorId,
  required String? ownerId,
  required bool actorIsManager,
  required Member target,
}) {
  if (actorId == null || !actorIsManager || target.userId == actorId) {
    return false;
  }
  if (ownerId != null && target.userId == ownerId) return false;
  if (target.role == 'owner') {
    return ownerId != null && actorId == ownerId;
  }
  return true;
}

enum TaskStatus {
  notStarted('not_started'),
  inProgress('in_progress'),
  completed('completed');

  const TaskStatus(this.api);
  final String api;
  String get label => switch (this) {
    notStarted => tr('Belum mulai', 'Not started'),
    inProgress => tr('Dikerjakan', 'In progress'),
    completed => tr('Selesai', 'Completed'),
  };
  static TaskStatus parse(String? v) =>
      values.firstWhere((s) => s.api == v, orElse: () => notStarted);
}

class Task {
  Task({
    required this.id,
    required this.workspaceId,
    required this.title,
    this.description = '',
    required this.status,
    this.priority = 'medium',
    this.position = 0,
    this.assigneeId,
    this.dueAt,
    required this.version,
    this.updatedAt,
  });
  final String id, workspaceId, title, description, priority;
  final TaskStatus status;
  final int position, version;
  final String? assigneeId;
  final DateTime? dueAt;
  final DateTime? updatedAt;

  factory Task.fromJson(Map<String, dynamic> j) => Task(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String? ?? '',
    title: j['title'] as String? ?? '',
    description: j['description'] as String? ?? '',
    status: TaskStatus.parse(j['status'] as String?),
    priority: j['priority'] as String? ?? 'medium',
    position: j['position'] as int? ?? 0,
    assigneeId: j['assignee_id'] as String?,
    dueAt: _date(j['due_at']),
    version: j['version'] as int? ?? 1,
    updatedAt: _date(j['updated_at']),
  );

  Task copyWith({TaskStatus? status, int? version}) => Task(
    id: id,
    workspaceId: workspaceId,
    title: title,
    description: description,
    status: status ?? this.status,
    priority: priority,
    position: position,
    assigneeId: assigneeId,
    dueAt: dueAt,
    version: version ?? this.version,
    updatedAt: updatedAt,
  );
}

class Checkin {
  Checkin({
    required this.id,
    required this.taskId,
    this.taskTitle = '',
    required this.authorId,
    required this.authorName,
    required this.progress,
    this.note = '',
    this.hasBlocker = false,
    this.blockerText = '',
    this.needsHelp = false,
    this.blockerStatus = '',
    this.coordinatorNote = '',
    required this.createdAt,
  });
  final String id, taskId, taskTitle, authorId, authorName, note;
  final String blockerText, blockerStatus, coordinatorNote;
  final int progress;
  final bool hasBlocker, needsHelp;
  final DateTime createdAt;

  bool get isOpenBlocker =>
      (hasBlocker || needsHelp) &&
      (blockerStatus == 'open' || blockerStatus == 'acknowledged');

  factory Checkin.fromJson(Map<String, dynamic> j) => Checkin(
    id: j['id'] as String,
    taskId: j['task_id'] as String? ?? '',
    taskTitle: j['task_title'] as String? ?? '',
    authorId: j['author_id'] as String? ?? '',
    authorName: j['author_name'] as String? ?? '',
    progress: j['progress_percent'] as int? ?? 0,
    note: j['note'] as String? ?? '',
    hasBlocker: j['has_blocker'] as bool? ?? false,
    blockerText: j['blocker_text'] as String? ?? '',
    needsHelp: j['needs_help'] as bool? ?? false,
    blockerStatus: j['blocker_status'] as String? ?? '',
    coordinatorNote: j['coordinator_note'] as String? ?? '',
    createdAt: _date(j['created_at']) ?? DateTime.now(),
  );
}

const _scheduleColors = {'biru', 'hijau', 'ungu', 'merah-muda', 'abu'};
final _scheduleColorTag = RegExp(r'^\[color:([a-z-]+)\]\s*');

String normalizeScheduleColor(String? raw) =>
    raw != null && _scheduleColors.contains(raw) ? raw : 'biru';

String encodeScheduleColorDescription(String color) =>
    '[color:${normalizeScheduleColor(color)}]';

String parseScheduleColor(Map<String, dynamic> j) {
  final direct = j['color'] as String?;
  if (direct != null && _scheduleColors.contains(direct)) return direct;
  final desc = j['description'] as String? ?? '';
  final m = _scheduleColorTag.firstMatch(desc.trim());
  if (m != null && _scheduleColors.contains(m.group(1))) {
    return m.group(1)!;
  }
  return 'biru';
}

class Schedule {
  Schedule({
    required this.id,
    required this.workspaceId,
    this.workspaceName = '',
    required this.title,
    required this.startsAt,
    required this.endsAt,
    this.location = '',
    this.color = 'biru',
  });
  final String id, workspaceId, workspaceName, title, location, color;
  final DateTime startsAt, endsAt;

  factory Schedule.fromJson(Map<String, dynamic> j) => Schedule(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String? ?? '',
    workspaceName: j['workspace_name'] as String? ?? '',
    title: j['title'] as String? ?? '',
    startsAt: _date(j['starts_at'])!,
    endsAt: _date(j['ends_at'])!,
    location: j['location_or_link'] as String? ?? '',
    color: parseScheduleColor(j),
  );
}

class Availability {
  Availability({
    required this.id,
    required this.workspaceId,
    required this.userId,
    this.userName = '',
    required this.slotStart,
    required this.slotEnd,
    this.status = 'available',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id, workspaceId, userId, userName, status;
  final DateTime slotStart, slotEnd, createdAt;

  bool get isAvailable => status == 'available';
  bool get isMaybe => status == 'maybe';
  bool get isUnavailable => status == 'unavailable';

  Map<String, dynamic> toJson() => {
    'id': id,
    'workspace_id': workspaceId,
    'user_id': userId,
    'user_name': userName,
    'slot_start': slotStart.toUtc().toIso8601String(),
    'slot_end': slotEnd.toUtc().toIso8601String(),
    'status': status,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  factory Availability.fromJson(Map<String, dynamic> j) {
    final rawStatus = (j['status'] as String? ?? 'available')
        .trim()
        .toLowerCase();
    final normalized = switch (rawStatus) {
      'maybe' => 'maybe',
      'unavailable' => 'unavailable',
      _ => 'available',
    };
    return Availability(
      id: j['id'] as String? ?? '',
      workspaceId: j['workspace_id'] as String? ?? '',
      userId: j['user_id'] as String? ?? '',
      userName: j['user_name'] as String? ?? '',
      slotStart: _date(j['slot_start']) ?? DateTime.now(),
      slotEnd: _date(j['slot_end']) ?? DateTime.now(),
      status: normalized,
      createdAt: _date(j['created_at']) ?? DateTime.now(),
    );
  }
}

class GoogleFile {
  GoogleFile({
    required this.id,
    required this.title,
    required this.type,
    required this.webViewUrl,
    this.embedUrl = '',
    this.previewUrl = '',
    this.ownerUserId = '',
    this.sharedAnyone = false,
    this.shareError = '',
    this.isLocal = false,
  });
  final String id, title, type, webViewUrl, embedUrl, previewUrl, ownerUserId;
  final bool sharedAnyone, isLocal;
  final String shareError;

  String get typeLabel => switch (type) {
    'sheet' => 'Google Sheets',
    'slide' => 'Google Slides',
    'form' => 'Google Forms',
    'keep' => 'Google Keep',
    'note' => 'Google Notes',
    _ => 'Google Docs',
  };

  GoogleFile copyWith({String? title}) => GoogleFile(
    id: id,
    title: title ?? this.title,
    type: type,
    webViewUrl: webViewUrl,
    embedUrl: embedUrl,
    previewUrl: previewUrl,
    ownerUserId: ownerUserId,
    sharedAnyone: sharedAnyone,
    shareError: shareError,
    isLocal: isLocal,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'file_type': type,
    'web_view_url': webViewUrl,
    'embed_url': embedUrl,
    'preview_url': previewUrl,
    'owner_user_id': ownerUserId,
    'shared_anyone': sharedAnyone,
    'share_error': shareError,
    'is_local': isLocal,
  };

  factory GoogleFile.fromJson(Map<String, dynamic> j) => GoogleFile(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    type: j['file_type'] as String? ?? 'doc',
    webViewUrl: j['web_view_url'] as String? ?? '',
    embedUrl: j['embed_url'] as String? ?? '',
    previewUrl: j['preview_url'] as String? ?? '',
    ownerUserId: j['owner_user_id'] as String? ?? '',
    sharedAnyone: j['shared_anyone'] == true,
    shareError: j['share_error'] as String? ?? '',
    isLocal: j['is_local'] == true,
  );
}

class InvitePreview {
  InvitePreview({
    required this.status,
    required this.valid,
    required this.workspaceName,
    this.description = '',
    this.avatarUrl = '',
    this.inviterName = '',
    this.memberCount = 0,
    this.expiresAt,
  });
  final String status, workspaceName, description, avatarUrl, inviterName;
  final bool valid;
  final int memberCount;
  final DateTime? expiresAt;

  factory InvitePreview.fromJson(Map<String, dynamic> j) {
    final meta = decodeWorkspaceMeta(j['workspace_description'] as String? ?? '');
    final directAvatar = (j['avatar_url'] as String? ?? '').trim();
    return InvitePreview(
      status: j['status'] as String? ?? 'expired',
      valid: j['valid'] as bool? ?? false,
      workspaceName: j['workspace_name'] as String? ?? '',
      description: meta.description,
      avatarUrl: directAvatar.isNotEmpty ? directAvatar : meta.avatarUrl,
      inviterName: j['inviter_name'] as String? ?? '',
      memberCount: j['member_count'] as int? ?? 0,
      expiresAt: _date(j['expires_at']),
    );
  }
}

class WorkspaceSummary {
  WorkspaceSummary({
    required this.id,
    required this.name,
    this.avatarUrl = '',
    this.memberCount = 0,
    this.totalTasks = 0,
    this.completedTasks = 0,
    this.progress = 0,
    this.openBlockers = 0,
    this.activeVoice = 0,
    this.myRole = 'member',
  });
  final String myRole;
  final String id, name, avatarUrl;
  final int memberCount, totalTasks, completedTasks, progress;
  final int openBlockers, activeVoice;

  factory WorkspaceSummary.fromJson(Map<String, dynamic> j) {
    final meta = decodeWorkspaceMeta(j['description'] as String? ?? '');
    final directAvatar = (j['avatar_url'] as String? ?? '').trim();
    return WorkspaceSummary(
      id: j['id'] as String,
      name: j['name'] as String? ?? '',
      avatarUrl: directAvatar.isNotEmpty ? directAvatar : meta.avatarUrl,
      memberCount: j['member_count'] as int? ?? 0,
      totalTasks: j['total_tasks'] as int? ?? 0,
      completedTasks: j['completed_tasks'] as int? ?? 0,
      progress: j['progress_percent'] as int? ?? 0,
      openBlockers: j['open_blockers'] as int? ?? 0,
      activeVoice: j['active_voice_count'] as int? ?? 0,
      myRole: j['my_role'] as String? ?? 'member',
    );
  }
}

List<WorkspaceSummary> orderWorkspaces(
  List<WorkspaceSummary> items, {
  required Set<String> pinned,
  required List<String> order,
}) {
  if (items.isEmpty) return const [];
  final rank = <String, int>{
    for (final (i, id) in order.indexed) id: i,
  };
  final orig = <String, int>{
    for (final (i, w) in items.indexed) w.id: i,
  };
  final out = List<WorkspaceSummary>.of(items);
  out.sort((a, b) {
    final ap = pinned.contains(a.id);
    final bp = pinned.contains(b.id);
    if (ap != bp) return ap ? -1 : 1;
    final ar = rank[a.id];
    final br = rank[b.id];
    if (ar != null && br != null) return ar.compareTo(br);
    if (ar != null || br != null) return ar != null ? -1 : 1;
    return orig[a.id]!.compareTo(orig[b.id]!);
  });
  return out;
}

List<String> reorderWorkspaceIds(
  List<String> currentVisibleIds,
  String draggedId,
  String targetId,
) {
  if (draggedId == targetId) return currentVisibleIds;
  final next = List<String>.of(currentVisibleIds);
  final from = next.indexOf(draggedId);
  final to = next.indexOf(targetId);
  if (from < 0 || to < 0) return currentVisibleIds;
  final item = next.removeAt(from);
  next.insert(to, item);
  return next;
}

class HomeTask {
  HomeTask({
    required this.id,
    required this.workspaceId,
    required this.workspaceName,
    required this.title,
    required this.status,
    this.dueAt,
    required this.urgency,
  });
  final String id, workspaceId, workspaceName, title, urgency;
  final TaskStatus status;
  final DateTime? dueAt;

  factory HomeTask.fromJson(Map<String, dynamic> j) => HomeTask(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String? ?? '',
    workspaceName: j['workspace_name'] as String? ?? '',
    title: j['title'] as String? ?? '',
    status: TaskStatus.parse(j['status'] as String?),
    dueAt: _date(j['due_at']),
    urgency: j['urgency'] as String? ?? 'none',
  );
}

class VoiceNow {
  VoiceNow(this.workspaceId, this.workspaceName, this.count);
  final String workspaceId, workspaceName;
  final int count;

  factory VoiceNow.fromJson(Map<String, dynamic> j) => VoiceNow(
    j['workspace_id'] as String? ?? '',
    j['workspace_name'] as String? ?? '',
    j['participant_count'] as int? ?? 0,
  );
}

class AttentionItem {
  AttentionItem({
    required this.kind,
    required this.workspaceId,
    required this.workspaceName,
    required this.taskId,
    required this.taskTitle,
    this.detail = '',
  });
  final String kind, workspaceId, workspaceName, taskId, taskTitle, detail;

  factory AttentionItem.fromJson(Map<String, dynamic> j) => AttentionItem(
    kind: j['kind'] as String? ?? '',
    workspaceId: j['workspace_id'] as String? ?? '',
    workspaceName: j['workspace_name'] as String? ?? '',
    taskId: j['task_id'] as String? ?? '',
    taskTitle: j['task_title'] as String? ?? '',
    detail: j['detail'] as String? ?? '',
  );
}

class HomeData {
  HomeData({
    required this.hasWorkspace,
    required this.hasInvited,
    required this.googleConnected,
    required this.hasTask,
    required this.workspaces,
    required this.myTasks,
    required this.schedules,
    required this.voice,
    required this.attention,
    required this.unread,
  });
  final bool hasWorkspace, hasInvited, googleConnected, hasTask;
  final List<WorkspaceSummary> workspaces;
  final List<HomeTask> myTasks;
  final List<Schedule> schedules;
  final List<VoiceNow> voice;
  final List<AttentionItem> attention;
  final int unread;

  HomeData copyWith({int? unread}) => HomeData(
    hasWorkspace: hasWorkspace,
    hasInvited: hasInvited,
    googleConnected: googleConnected,
    hasTask: hasTask,
    workspaces: workspaces,
    myTasks: myTasks,
    schedules: schedules,
    voice: voice,
    attention: attention,
    unread: unread ?? this.unread,
  );

  factory HomeData.fromJson(Map<String, dynamic> j) {
    final o = Map<String, dynamic>.from(j['onboarding'] as Map? ?? const {});
    return HomeData(
      hasWorkspace: o['has_workspace'] as bool? ?? false,
      hasInvited: o['has_invited_member'] as bool? ?? false,
      googleConnected: o['google_connected'] as bool? ?? false,
      hasTask: o['has_task'] as bool? ?? false,
      workspaces: _list(j['workspaces'], WorkspaceSummary.fromJson),
      myTasks: _list(j['my_tasks'], HomeTask.fromJson),
      schedules: _list(j['upcoming_schedules'], Schedule.fromJson),
      voice: _list(j['active_voice_sessions'], VoiceNow.fromJson),
      attention: _list(j['needs_attention'], AttentionItem.fromJson),
      unread: j['unread_notifications'] as int? ?? 0,
    );
  }
}

bool canSubmitCheckin({
  required int progress,
  required int initial,
  bool hasBlocker = false,
  bool loading = false,
  bool busy = false,
}) => !loading && !busy && (progress != initial || hasBlocker);


/// `[{user_id, last_read_at}]` dari `GET /messages/reads` menjadi peta.
Map<String, DateTime> parseChatReads(Object? raw) {
  final out = <String, DateTime>{};
  final items = raw is Map ? raw['items'] ?? raw['reads'] : raw;
  if (items is! List) return out;
  for (final item in items) {
    if (item is! Map) continue;
    final uid = item['user_id'];
    final at = DateTime.tryParse('${item['last_read_at'] ?? ''}');
    if (uid is String && uid.isNotEmpty && at != null) out[uid] = at;
  }
  return out;
}

/// Status pesan milik sendiri untuk centang: terkirim, atau sudah dibaca
/// semua anggota lain. `null` bila tidak ada anggota lain.
enum ReceiptState { sent, readByAll }

ReceiptState receiptFor({
  required DateTime messageAt,
  required String me,
  required Iterable<String> memberIds,
  required Map<String, DateTime> reads,
}) {
  final others = memberIds.where((id) => id != me).toList();
  if (others.isEmpty) return ReceiptState.sent;
  for (final id in others) {
    final at = reads[id];
    if (at == null || at.isBefore(messageAt)) return ReceiptState.sent;
  }
  return ReceiptState.readByAll;
}
