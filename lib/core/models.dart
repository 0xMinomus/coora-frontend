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

class User {
  User({
    required this.id,
    required this.email,
    required this.displayName,
    this.avatarUrl = '',
  });
  final String id, email, displayName, avatarUrl;

  factory User.fromJson(Map<String, dynamic> j) => User(
    id: j['id'] as String,
    email: j['email'] as String? ?? '',
    displayName: j['display_name'] as String? ?? '',
    avatarUrl: j['avatar_url'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'display_name': displayName,
    'avatar_url': avatarUrl,
  };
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

class Workspace {
  Workspace({
    required this.id,
    required this.name,
    this.description = '',
    this.myRole = 'member',
  });
  final String id, name, description, myRole;
  bool get isOwner => myRole == 'owner';

  factory Workspace.fromJson(Map<String, dynamic> j) => Workspace(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    description: j['description'] as String? ?? '',
    myRole: j['my_role'] as String? ?? 'member',
  );
}

class Member {
  Member({
    required this.userId,
    required this.displayName,
    required this.email,
    required this.role,
  });
  final String userId, displayName, email, role;

  factory Member.fromJson(Map<String, dynamic> j) => Member(
    userId: j['user_id'] as String,
    displayName: j['display_name'] as String? ?? '',
    email: j['email'] as String? ?? '',
    role: j['role'] as String? ?? 'member',
  );
}

enum TaskStatus {
  notStarted('not_started', 'Belum mulai'),
  inProgress('in_progress', 'Dikerjakan'),
  completed('completed', 'Selesai');

  const TaskStatus(this.api, this.label);
  final String api, label;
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
    color: j['color'] as String? ?? 'biru',
  );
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
  });
  final String id, title, type, webViewUrl, embedUrl, previewUrl, ownerUserId;

  String get typeLabel => switch (type) {
    'sheet' => 'Google Sheets',
    'slide' => 'Google Slides',
    _ => 'Google Docs',
  };

  factory GoogleFile.fromJson(Map<String, dynamic> j) => GoogleFile(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    type: j['file_type'] as String? ?? 'doc',
    webViewUrl: j['web_view_url'] as String? ?? '',
    embedUrl: j['embed_url'] as String? ?? '',
    previewUrl: j['preview_url'] as String? ?? '',
    ownerUserId: j['owner_user_id'] as String? ?? '',
  );
}

class InvitePreview {
  InvitePreview({
    required this.status,
    required this.valid,
    required this.workspaceName,
    this.description = '',
    this.inviterName = '',
    this.memberCount = 0,
    this.expiresAt,
  });
  final String status, workspaceName, description, inviterName;
  final bool valid;
  final int memberCount;
  final DateTime? expiresAt;

  factory InvitePreview.fromJson(Map<String, dynamic> j) => InvitePreview(
    status: j['status'] as String? ?? 'expired',
    valid: j['valid'] as bool? ?? false,
    workspaceName: j['workspace_name'] as String? ?? '',
    description: j['workspace_description'] as String? ?? '',
    inviterName: j['inviter_name'] as String? ?? '',
    memberCount: j['member_count'] as int? ?? 0,
    expiresAt: _date(j['expires_at']),
  );
}

class WorkspaceSummary {
  WorkspaceSummary({
    required this.id,
    required this.name,
    this.memberCount = 0,
    this.totalTasks = 0,
    this.completedTasks = 0,
    this.progress = 0,
    this.openBlockers = 0,
    this.activeVoice = 0,
    this.myRole = 'member',
  });
  final String myRole;
  final String id, name;
  final int memberCount, totalTasks, completedTasks, progress;
  final int openBlockers, activeVoice;

  factory WorkspaceSummary.fromJson(Map<String, dynamic> j) => WorkspaceSummary(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    memberCount: j['member_count'] as int? ?? 0,
    totalTasks: j['total_tasks'] as int? ?? 0,
    completedTasks: j['completed_tasks'] as int? ?? 0,
    progress: j['progress_percent'] as int? ?? 0,
    openBlockers: j['open_blockers'] as int? ?? 0,
    activeVoice: j['active_voice_count'] as int? ?? 0,
    myRole: j['my_role'] as String? ?? 'member',
  );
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

  int get stepsDone => [
    hasWorkspace,
    hasInvited,
    googleConnected,
    hasTask,
  ].where((b) => b).length;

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
