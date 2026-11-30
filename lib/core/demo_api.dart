import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'models.dart';

String? _iso(DateTime? d) => d?.toUtc().toIso8601String();

/// Backend statis untuk build `--dart-define=COORA_DEMO=true`.
/// Data contoh berasal dari file desain dan perubahan tersimpan di browser.
/// Aplikasi menampilkan label mode uji selama mode ini aktif.
class DemoApi implements CooraApi {
  DemoApi(this._prefs) {
    final raw = _prefs.getString(_kState);
    if (raw != null) {
      try {
        _restore(jsonDecode(raw) as Map<String, dynamic>);
        return;
      } on Object {
        // Data rusak atau versi lama: mulai lagi dari data contoh.
        _tasks.clear();
        _checkins.clear();
        _schedules.clear();
        _availabilities.clear();
        _messages.clear();
        _files.clear();
        _fileWorkspace.clear();
        _invites.clear();
        _extra.clear();
      }
    }
    final now = DateTime.now();
    DateTime d(int days) =>
        DateTime(now.year, now.month, now.day + days, 23, 59);
    _tasks.addAll([
      _t('Susun ERD awal', TaskStatus.notStarted, 'raka', d(4)),
      _t('Rangkum kebutuhan sistem', TaskStatus.notStarted, 'bayu', d(4)),
      _t('Desain mockup halaman utama', TaskStatus.notStarted, 'sinta', d(7)),
      _t('Rencana pengujian', TaskStatus.notStarted, null, d(11)),
      _t('Daftar aktor dan use case', TaskStatus.inProgress, 'dewi', d(1)),
      _t('Slide presentasi bagian 1', TaskStatus.inProgress, 'sinta', d(-1)),
      _t(
        'Analisis kebutuhan nonfungsional',
        TaskStatus.inProgress,
        'raka',
        d(2),
      ),
      _t('Kumpulkan referensi jurnal', TaskStatus.completed, 'sinta', d(-5)),
      _t('Tentukan topik proyek', TaskStatus.completed, 'dewi', d(-7)),
    ]);
    _checkins.add(
      Checkin(
        id: 'c1',
        taskId: _tasks.first.id,
        taskTitle: _tasks.first.title,
        authorId: 'raka',
        authorName: 'Raka',
        progress: 0,
        note: 'Belum bisa mulai, butuh contoh ERD dulu.',
        hasBlocker: true,
        needsHelp: true,
        blockerText: 'Butuh contoh ERD dari kelas lalu',
        blockerStatus: 'open',
        createdAt: now.subtract(const Duration(hours: 2)),
      ),
    );
    for (final (index, author, id, percent, note) in const [
      (5, 'Sinta', 'sinta', 60, 'Slide pembuka dan latar belakang selesai.'),
      (6, 'Raka', 'raka', 35, 'Kebutuhan performa sudah dirangkum.'),
    ]) {
      final task = _tasks[index];
      _checkins.add(
        Checkin(
          id: 'c-seed-$index',
          taskId: task.id,
          taskTitle: task.title,
          authorId: id,
          authorName: author,
          progress: percent,
          note: note,
          createdAt: now.subtract(const Duration(hours: 5)),
        ),
      );
    }
    _schedules.add(
      Schedule(
        id: 's1',
        workspaceId: _wsId,
        workspaceName: _ws.name,
        title: 'Rapat pembagian tugas',
        startsAt: DateTime(now.year, now.month, now.day + 1, 19),
        endsAt: DateTime(now.year, now.month, now.day + 1, 20),
        location: 'voice room',
        color: 'biru',
      ),
    );
    _availabilities.addAll([
      Availability(
        id: 'av1',
        workspaceId: _wsId,
        userId: 'dewi',
        userName: 'Dewi',
        slotStart: DateTime(now.year, now.month, now.day + 1, 19),
        slotEnd: DateTime(now.year, now.month, now.day + 1, 21),
        status: 'available',
        createdAt: now.subtract(const Duration(hours: 3)),
      ),
      Availability(
        id: 'av2',
        workspaceId: _wsId,
        userId: 'raka',
        userName: 'Raka',
        slotStart: DateTime(now.year, now.month, now.day + 1, 19),
        slotEnd: DateTime(now.year, now.month, now.day + 1, 20, 30),
        status: 'available',
        createdAt: now.subtract(const Duration(hours: 2)),
      ),
    ]);
    _seedNotifications(now);
    _seedChat(now);
    _seedFiles();
  }

  /// Reset data simulasi ke kondisi awal (atau kosong bila `empty: true`).
  Future<void> resetDemo({bool empty = false}) async {
    await _prefs.remove(_kState);
    _extra.clear();
    _tasks.clear();
    _checkins.clear();
    _schedules.clear();
    _availabilities.clear();
    _messages.clear();
    _messageWorkspace.clear();
    _notifications.clear();
    _files.clear();
    _fileWorkspace.clear();
    _invites.clear();
    _mainDeleted = empty;
    _invited = !empty;
    if (!empty) {
      final now = DateTime.now();
      DateTime d(int days) =>
          DateTime(now.year, now.month, now.day + days, 23, 59);
      _tasks.addAll([
        _t('Susun ERD awal', TaskStatus.notStarted, 'raka', d(4)),
        _t('Rangkum kebutuhan sistem', TaskStatus.notStarted, 'bayu', d(4)),
        _t('Desain mockup halaman utama', TaskStatus.notStarted, 'sinta', d(7)),
        _t('Rencana pengujian', TaskStatus.notStarted, null, d(11)),
        _t('Daftar aktor dan use case', TaskStatus.inProgress, 'dewi', d(1)),
        _t('Slide presentasi bagian 1', TaskStatus.inProgress, 'sinta', d(-1)),
        _t(
          'Analisis kebutuhan nonfungsional',
          TaskStatus.inProgress,
          'raka',
          d(2),
        ),
        _t('Kumpulkan referensi jurnal', TaskStatus.completed, 'sinta', d(-5)),
        _t('Tentukan topik proyek', TaskStatus.completed, 'dewi', d(-7)),
      ]);
      _checkins.add(
        Checkin(
          id: 'c1',
          taskId: _tasks.first.id,
          taskTitle: _tasks.first.title,
          authorId: 'raka',
          authorName: 'Raka',
          progress: 0,
          note: 'Belum bisa mulai, butuh contoh ERD dulu.',
          hasBlocker: true,
          needsHelp: true,
          blockerText: 'Butuh contoh ERD dari kelas lalu',
          blockerStatus: 'open',
          createdAt: now.subtract(const Duration(hours: 2)),
        ),
      );
      _schedules.add(
        Schedule(
          id: 's1',
          workspaceId: _wsId,
          workspaceName: _ws.name,
          title: 'Rapat pembagian tugas',
          startsAt: DateTime(now.year, now.month, now.day + 1, 19),
          endsAt: DateTime(now.year, now.month, now.day + 1, 20),
          location: 'voice room',
          color: 'biru',
        ),
      );
      _availabilities.addAll([
        Availability(
          id: 'av1',
          workspaceId: _wsId,
          userId: 'dewi',
          userName: 'Dewi',
          slotStart: DateTime(now.year, now.month, now.day + 1, 19),
          slotEnd: DateTime(now.year, now.month, now.day + 1, 21),
          status: 'available',
          createdAt: now.subtract(const Duration(hours: 3)),
        ),
        Availability(
          id: 'av2',
          workspaceId: _wsId,
          userId: 'raka',
          userName: 'Raka',
          slotStart: DateTime(now.year, now.month, now.day + 1, 19),
          slotEnd: DateTime(now.year, now.month, now.day + 1, 20, 30),
          status: 'available',
          createdAt: now.subtract(const Duration(hours: 2)),
        ),
      ]);
      _seedNotifications(now);
      _seedChat(now);
      _seedFiles();
    }
    _save();
  }

  void _seedChat(DateTime now) {
    final seeded = [
      ChatMessage(
        id: 'm-seed-1',
        senderId: 'raka',
        senderName: 'Raka',
        content:
            'Aku masih butuh contoh ERD dari kelas lalu sebelum lanjut skema.',
        createdAt: now.subtract(const Duration(hours: 2)),
      ),
      ChatMessage(
        id: 'm-seed-2',
        senderId: 'sinta',
        senderName: 'Sinta',
        content:
            'Slide pembuka sudah beres, nanti malam kita review bareng di voice ya.',
        createdAt: now.subtract(const Duration(minutes: 45)),
      ),
      ChatMessage(
        id: 'm-seed-3',
        senderId: 'bayu',
        senderName: 'Bayu',
        content: 'Siap, aku sudah tandai jam kosongku di tab Availability.',
        createdAt: now.subtract(const Duration(minutes: 18)),
      ),
    ];
    for (final m in seeded) {
      _messages.add(m);
      _messageWorkspace[m.id] = _wsId;
    }
  }

  void _seedFiles() {
    final seeded = [
      GoogleFile(
        id: 'f-seed-1',
        title: 'Laporan Akhir RPL Kelompok 3',
        type: 'doc',
        webViewUrl: '',
      ),
      GoogleFile(
        id: 'f-seed-2',
        title: 'Deck Presentasi Sprint 1',
        type: 'slide',
        webViewUrl: '',
      ),
    ];
    for (final f in seeded) {
      _files.add(f);
      _fileWorkspace[f.id] = _wsId;
    }
  }

  /// Notifikasi contoh yang sesuai dengan tugas, check-in, dan hambatan di atas.
  void _seedNotifications(DateTime now) {
    final erd = _tasks.firstWhere((t) => t.title == 'Susun ERD awal');
    final aktor = _tasks.firstWhere(
      (t) => t.title == 'Daftar aktor dan use case',
    );
    final slide = _tasks.firstWhere(
      (t) => t.title == 'Slide presentasi bagian 1',
    );
    _notifications.addAll([
      AppNotification(
        id: 'n-seed-1',
        workspaceId: _wsId,
        taskId: erd.id,
        kind: 'blocker',
        title: 'Raka butuh bantuan di Susun ERD awal',
        body: 'Butuh contoh ERD dari kelas lalu.',
        isRead: false,
        createdAt: now.subtract(const Duration(hours: 2)),
      ),
      AppNotification(
        id: 'n-seed-2',
        workspaceId: _wsId,
        taskId: aktor.id,
        kind: 'deadline',
        title: 'Tenggat besok: Daftar aktor dan use case',
        body: 'Tugas ini atas namamu dan jatuh tempo besok pukul 23.59.',
        isRead: false,
        createdAt: now.subtract(const Duration(hours: 4)),
      ),
      AppNotification(
        id: 'n-seed-3',
        workspaceId: _wsId,
        taskId: slide.id,
        kind: 'checkin',
        title: 'Sinta memperbarui Slide presentasi bagian 1',
        body: 'Progres 60 persen. Slide pembuka dan latar belakang selesai.',
        isRead: true,
        createdAt: now.subtract(const Duration(hours: 5)),
      ),
    ]);
  }

  static const _wsId = 'demo-rpl';
  static const validInvite = 'demo-undangan';
  static const _kState = 'coora.static_state.v1';
  final SharedPreferences _prefs;
  User _user = User(
    id: 'dewi',
    email: 'dewi@contoh.example',
    displayName: 'Dewi',
  );
  Workspace _ws = Workspace(
    id: _wsId,
    name: 'RPL Kelompok 3',
    description: 'Rekayasa Perangkat Lunak, kelas B',
    createdBy: 'dewi',
    myRole: 'owner',
  );
  final _extra = <Workspace>[];
  final _tasks = <Task>[];
  final _checkins = <Checkin>[];
  final _schedules = <Schedule>[];
  final _availabilities = <Availability>[];
  final _fileWorkspace = <String, String>{};
  bool _mainDeleted = false;
  bool _invited = false;
  int _seq = 100;

  List<Workspace> get _allWorkspaces => [if (!_mainDeleted) _ws, ..._extra];

  Map<String, dynamic> _workspaceJson(Workspace w) => {
    'id': w.id,
    'name': w.name,
    'description': encodeWorkspaceMeta(w.description, w.avatarUrl),
    'avatar_url': w.avatarUrl,
    'created_by': w.createdBy,
    'my_role': w.myRole,
  };

  void _save() {
    _prefs.setString(
      _kState,
      jsonEncode({
        'seq': _seq,
        'invited': _invited,
        'main_deleted': _mainDeleted,
        'user': _user.toJson(),
        'main': _workspaceJson(_ws),
        'extra': _extra.map(_workspaceJson).toList(),
        'members': [
          for (final m in _members)
            {
              'user_id': m.userId,
              'display_name': m.displayName,
              'email': m.email,
              'avatar_url': m.avatarUrl,
              'role': m.role,
              'joined_at': _iso(m.joinedAt),
            },
        ],
        'tasks': [
          for (final t in _tasks)
            {
              'id': t.id,
              'workspace_id': t.workspaceId,
              'title': t.title,
              'description': t.description,
              'status': t.status.api,
              'priority': t.priority,
              'position': t.position,
              'assignee_id': t.assigneeId,
              'due_at': _iso(t.dueAt),
              'version': t.version,
              'updated_at': _iso(t.updatedAt),
            },
        ],
        'checkins': [
          for (final c in _checkins)
            {
              'id': c.id,
              'task_id': c.taskId,
              'task_title': c.taskTitle,
              'author_id': c.authorId,
              'author_name': c.authorName,
              'progress_percent': c.progress,
              'note': c.note,
              'has_blocker': c.hasBlocker,
              'blocker_text': c.blockerText,
              'needs_help': c.needsHelp,
              'blocker_status': c.blockerStatus,
              'coordinator_note': c.coordinatorNote,
              'created_at': _iso(c.createdAt),
            },
        ],
        'schedules': [
          for (final s in _schedules)
            {
              'id': s.id,
              'workspace_id': s.workspaceId,
              'workspace_name': s.workspaceName,
              'title': s.title,
              'starts_at': _iso(s.startsAt),
              'ends_at': _iso(s.endsAt),
              'location_or_link': s.location,
              'color': s.color,
            },
        ],
        'availabilities': [for (final a in _availabilities) a.toJson()],
        'notifications': [
          for (final n in _notifications)
            {
              'id': n.id,
              'workspace_id': n.workspaceId,
              'task_id': n.taskId,
              'kind': n.kind,
              'title': n.title,
              'body': n.body,
              'is_read': n.isRead,
              'created_at': _iso(n.createdAt),
            },
        ],
        'messages': [
          for (final m in _messages)
            {
              'id': m.id,
              'sender_id': m.senderId,
              'sender_name': m.senderName,
              'content': m.content,
              'created_at': _iso(m.createdAt),
              'edited_at': _iso(m.editedAt),
              'workspace_id': _messageWorkspace[m.id],
            },
        ],
        'files': [
          for (final f in _files)
            {
              'id': f.id,
              'title': f.title,
              'file_type': f.type,
              'web_view_url': f.webViewUrl,
              'workspace_id': _fileWorkspace[f.id],
            },
        ],
        'invites': [
          for (final i in _invites)
            {'id': i.id, 'expires_at': _iso(i.expiresAt)},
        ],
      }),
    );
  }

  void _restore(Map<String, dynamic> j) {
    List<Map<String, dynamic>> rows(String key) => (j[key] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    _seq = j['seq'] as int;
    _invited = j['invited'] as bool;
    _mainDeleted = j['main_deleted'] as bool;
    _user = User.fromJson(Map<String, dynamic>.from(j['user'] as Map));
    _ws = Workspace.fromJson(Map<String, dynamic>.from(j['main'] as Map));
    _extra.addAll(rows('extra').map(Workspace.fromJson));
    _members
      ..clear()
      ..addAll(rows('members').map(Member.fromJson));
    _tasks.addAll(rows('tasks').map(Task.fromJson));
    _checkins.addAll(rows('checkins').map(Checkin.fromJson));
    _schedules.addAll(rows('schedules').map(Schedule.fromJson));
    if (j['availabilities'] is List) {
      _availabilities.addAll(rows('availabilities').map(Availability.fromJson));
    }
    if (j['notifications'] is List) {
      _notifications.addAll(
        rows('notifications').map(AppNotification.fromJson),
      );
    }
    for (final m in rows('messages')) {
      final message = ChatMessage.fromJson(m);
      _messages.add(message);
      _messageWorkspace[message.id] = m['workspace_id'] as String? ?? _wsId;
    }
    for (final f in rows('files')) {
      final file = GoogleFile.fromJson(f);
      _files.add(file);
      _fileWorkspace[file.id] = f['workspace_id'] as String? ?? _wsId;
    }
    _invites.addAll(rows('invites').map(Invitation.fromJson));
  }

  /// Akun statis memakai data contoh dengan identitas yang diketik tester.
  Future<AuthResult> _enter(String email, String name, {bool keepExistingName = false}) {
    final nextName =
        keepExistingName &&
            _user.email == email &&
            _user.displayName.trim().isNotEmpty
        ? _user.displayName
        : name;
    _user = User(
      id: _user.id,
      email: email,
      displayName: nextName,
      username: _user.username,
      avatarUrl: _user.avatarUrl,
      createdAt: _user.createdAt,
      updatedAt: _user.updatedAt,
      usernameChangedAt: _user.usernameChangedAt,
    );
    final i = _members.indexWhere((m) => m.userId == _user.id);
    if (i >= 0) {
      _members[i] = Member(
        userId: _user.id,
        displayName: nextName,
        email: email,
        username: _user.username,
        avatarUrl: _user.avatarUrl,
        role: _members[i].role,
        joinedAt: _members[i].joinedAt,
      );
    }
    return exchange('static');
  }

  final _members = <Member>[
    Member(
      userId: 'dewi',
      displayName: 'Dewi',
      email: 'dewi@contoh.example',
      role: 'owner',
      joinedAt: DateTime.utc(2026, 1, 1, 8, 0),
    ),
    Member(
      userId: 'raka',
      displayName: 'Raka',
      email: 'raka@contoh.example',
      role: 'member',
      joinedAt: DateTime.utc(2026, 1, 1, 8, 5),
    ),
    Member(
      userId: 'sinta',
      displayName: 'Sinta',
      email: 'sinta@contoh.example',
      role: 'member',
      joinedAt: DateTime.utc(2026, 1, 1, 8, 10),
    ),
    Member(
      userId: 'bayu',
      displayName: 'Bayu',
      email: 'bayu@contoh.example',
      role: 'member',
      joinedAt: DateTime.utc(2026, 1, 1, 8, 15),
    ),
  ];

  Task _t(String title, TaskStatus s, String? who, DateTime due) => Task(
    id: 't${_seq++}',
    workspaceId: _wsId,
    title: title,
    status: s,
    assigneeId: who,
    dueAt: due,
    version: 1,
  );

  Future<T> _later<T>(T v) {
    _save();
    return Future.microtask(() => v);
  }

  Workspace _find(String id) {
    if (id == _wsId && !_mainDeleted) return _ws;
    return _extra.firstWhere(
      (w) => w.id == id,
      orElse: () =>
          throw ApiError(404, 'not_found', 'Workspace tidak ditemukan.'),
    );
  }

  final _messages = <ChatMessage>[];
  final _notifications = <AppNotification>[];
  final _files = <GoogleFile>[];
  final _invites = <Invitation>[];
  final _messageWorkspace = <String, String>{};
  final _mediaStore = <String, ({Uint8List bytes, String mimeType})>{};

  // Sandi tidak disimpan dan tidak dikirim ke mana pun di mode statis.
  @override
  Future<AuthResult> login(String email, String password) =>
      _enter(email, email.split('@').first, keepExistingName: true);
  @override
  Future<AuthResult> register(String email, String password, String name) =>
      _enter(email, name);
  @override
  Future<User> updateMe({
    String? displayName,
    String? username,
    String? avatarUrl,
  }) async {
    final cleanUsername = username?.trim().toLowerCase() ?? '';
    if (cleanUsername.isNotEmpty &&
        cleanUsername != _user.username.trim().toLowerCase() &&
        isUsernameTakenByOther(
          cleanUsername,
          myUserId: _user.id,
          members: _members,
        )) {
      throw ApiError(409, 'username_taken', 'Username already in use.');
    }
    await _enter(_user.email, displayName ?? _user.displayName);
    final changedUsername =
        cleanUsername.isNotEmpty &&
        cleanUsername != _user.username.trim().toLowerCase();
    _user = _user.copyWith(
      username: cleanUsername.isNotEmpty ? cleanUsername : _user.username,
      usernameChangedAt: changedUsername
          ? DateTime.now().toUtc()
          : _user.usernameChangedAt,
      avatarUrl: avatarUrl ?? _user.avatarUrl,
    );
    final i = _members.indexWhere((m) => m.userId == _user.id);
    if (i >= 0) {
      _members[i] = Member(
        userId: _user.id,
        displayName: _user.displayName,
        email: _user.email,
        username: _user.username,
        avatarUrl: _user.avatarUrl,
        role: _members[i].role,
        joinedAt: _members[i].joinedAt,
      );
    }
    await _later(null);
    return _user;
  }

  @override
  Future<Workspace> updateWorkspace(
    String id,
    String name,
    String description,
  ) {
    final prev = _find(id);
    final meta = decodeWorkspaceMeta(description);
    final w = Workspace(
      id: id,
      name: name,
      description: meta.description,
      avatarUrl: meta.avatarUrl,
      createdBy: prev.createdBy,
      myRole: prev.myRole,
    );
    if (id == _wsId) {
      _ws = w;
    } else {
      _extra[_extra.indexWhere((x) => x.id == id)] = w;
    }
    return _later(w);
  }

  void _dropWorkspace(String id) {
    if (id == _wsId) {
      _mainDeleted = true;
    } else {
      _extra.removeWhere((w) => w.id == id);
    }
    final taskIds = _tasks
        .where((t) => t.workspaceId == id)
        .map((t) => t.id)
        .toSet();
    _tasks.removeWhere((t) => t.workspaceId == id);
    _checkins.removeWhere((c) => taskIds.contains(c.taskId));
    _schedules.removeWhere((s) => s.workspaceId == id);
    _availabilities.removeWhere((a) => a.workspaceId == id);
    _messages.removeWhere((m) => _messageWorkspace[m.id] == id);
    _files.removeWhere((f) => _fileWorkspace[f.id] == id);
  }

  @override
  Future<void> deleteWorkspace(String id) {
    _dropWorkspace(id);
    return _later(null);
  }

  @override
  Future<void> updateMemberRole(String id, String userId, String role) {
    final i = _members.indexWhere((m) => m.userId == userId);
    if (id == _wsId && i >= 0) {
      final m = _members[i];
      _members[i] = Member(
        userId: m.userId,
        displayName: m.displayName,
        email: m.email,
        role: role,
        joinedAt: m.joinedAt,
      );
    }
    return _later(null);
  }

  @override
  Future<void> removeMember(String id, String userId) {
    if (userId == _user.id) {
      _dropWorkspace(id);
    } else if (id == _wsId) {
      _members.removeWhere((m) => m.userId == userId);
    }
    return _later(null);
  }

  @override
  Future<List<Invitation>> invitations(String id) => _later(List.of(_invites));
  @override
  Future<void> revokeInvite(String id, String invitationId) {
    _invites.removeWhere((i) => i.id == invitationId);
    return _later(null);
  }

  @override
  Future<List<ChatMessage>> messages(String id, {DateTime? before}) => _later(
    before == null
        ? _messages.where((m) => _messageWorkspace[m.id] == id).toList()
        : const [],
  );
  @override
  Future<ChatMessage> sendMessage(
    String id,
    String content, {
    String? replyToId,
  }) {
    final m = ChatMessage(
      id: 'm${_seq++}',
      senderId: _user.id,
      senderName: _user.displayName,
      content: content,
      replyToId: replyToId,
      createdAt: DateTime.now(),
    );
    _messages.add(m);
    _messageWorkspace[m.id] = id;
    return _later(m);
  }

  @override
  Future<ChatMessage> sendAttachmentMessage(
    String id, {
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String caption = '',
    String? replyToId,
    String channel = 'general',
  }) {
    final attId = 'att-${_seq++}';
    final lowerMime = mimeType.toLowerCase();
    final kind = lowerMime.startsWith('image/')
        ? 'image'
        : (lowerMime.startsWith('audio/') ? 'audio' : 'document');
    final mediaUrl = '/api/v1/workspaces/$id/attachments/$attId';
    _mediaStore[mediaUrl] = (bytes: bytes, mimeType: mimeType);
    final m = ChatMessage(
      id: 'm${_seq++}',
      senderId: _user.id,
      senderName: _user.displayName,
      content: caption.trim(),
      replyToId: replyToId,
      createdAt: DateTime.now(),
      messageType: kind,
      attachment: ChatServerAttachment(
        id: attId,
        kind: kind,
        fileName: fileName,
        fileUrl: mediaUrl,
        mimeType: mimeType,
        sizeBytes: bytes.length,
      ),
    );
    _messages.add(m);
    _messageWorkspace[m.id] = id;
    return _later(m);
  }

  @override
  Future<ChatMessage> sendVoiceNoteMessage(
    String id, {
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required int durationSeconds,
    String? replyToId,
    String channel = 'general',
  }) {
    final vnId = 'vn-${_seq++}';
    final mediaUrl = '/api/v1/workspaces/$id/voice-notes/$vnId';
    _mediaStore[mediaUrl] = (bytes: bytes, mimeType: mimeType);
    final m = ChatMessage(
      id: 'm${_seq++}',
      senderId: _user.id,
      senderName: _user.displayName,
      content: '',
      replyToId: replyToId,
      createdAt: DateTime.now(),
      messageType: 'voice_note',
      attachment: ChatServerAttachment(
        id: vnId,
        kind: 'audio',
        fileName: fileName,
        fileUrl: mediaUrl,
        mimeType: mimeType,
        sizeBytes: bytes.length,
        durationSeconds: durationSeconds,
        isVoiceNote: true,
      ),
    );
    _messages.add(m);
    _messageWorkspace[m.id] = id;
    return _later(m);
  }

  @override
  Future<({Uint8List bytes, String mimeType})> fetchProtectedMedia(
    String urlOrPath,
  ) {
    final stored = _mediaStore[urlOrPath];
    if (stored == null) {
      throw ApiError(404, 'not_found', 'Lampiran tidak ditemukan.');
    }
    return _later(stored);
  }

  @override
  Future<ChatMessage> editMessage(String id, String messageId, String content) {
    final i = _messages.indexWhere((m) => m.id == messageId);
    final o = _messages[i];
    final m = ChatMessage(
      id: o.id,
      senderId: o.senderId,
      senderName: o.senderName,
      content: content,
      replyToId: o.replyToId,
      createdAt: o.createdAt,
      editedAt: DateTime.now(),
      messageType: o.messageType,
      attachment: o.attachment,
    );
    _messages[i] = m;
    return _later(m);
  }

  @override
  Future<void> deleteMessage(String id, String messageId) {
    _messages.removeWhere((m) => m.id == messageId);
    return _later(null);
  }

  @override
  Future<Map<String, DateTime>> chatReads(String id) =>
      _later(const <String, DateTime>{});

  @override
  Future<void> markChatRead(String id, String messageId) => _later(null);

  @override
  Future<Schedule> createSchedule(
    String id, {
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    String location = '',
    String color = 'biru',
  }) {
    final s = Schedule(
      id: 's${_seq++}',
      workspaceId: id,
      workspaceName: _find(id).name,
      title: title,
      startsAt: startsAt,
      endsAt: endsAt,
      location: location,
      color: normalizeScheduleColor(color),
    );
    _schedules.add(s);
    return _later(s);
  }

  @override
  Future<Schedule> updateSchedule(
    String id,
    String scheduleId, {
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    String location = '',
    String color = 'biru',
  }) {
    final s = Schedule(
      id: scheduleId,
      workspaceId: id,
      workspaceName: _find(id).name,
      title: title,
      startsAt: startsAt,
      endsAt: endsAt,
      location: location,
      color: normalizeScheduleColor(color),
    );
    _schedules[_schedules.indexWhere((x) => x.id == scheduleId)] = s;
    return _later(s);
  }

  @override
  Future<void> deleteSchedule(String id, String scheduleId) {
    _schedules.removeWhere((s) => s.id == scheduleId);
    return _later(null);
  }

  @override
  Future<List<Availability>> availabilities(String id) =>
      _later(_availabilities.where((a) => a.workspaceId == id).toList());

  @override
  Future<Availability> createAvailability(
    String id, {
    required DateTime slotStart,
    required DateTime slotEnd,
    String status = 'available',
  }) {
    final a = Availability(
      id: 'av${_seq++}',
      workspaceId: id,
      userId: _user.id,
      userName: _user.displayName,
      slotStart: slotStart,
      slotEnd: slotEnd,
      status: status,
    );
    _availabilities.add(a);
    return _later(a);
  }

  @override
  Future<void> deleteAvailability(String id, String availabilityId) {
    _availabilities.removeWhere(
      (a) => a.workspaceId == id && a.id == availabilityId && a.userId == _user.id,
    );
    return _later(null);
  }

  @override
  Future<NotificationPage> notifications({bool unreadOnly = false}) => _later(
    NotificationPage(
      _notifications.where((n) => !unreadOnly || !n.isRead).toList(),
      _notifications.where((n) => !n.isRead).length,
    ),
  );
  @override
  Future<void> markRead(String notificationId) {
    final i = _notifications.indexWhere((n) => n.id == notificationId);
    if (i >= 0) {
      final n = _notifications[i];
      _notifications[i] = AppNotification(
        id: n.id,
        workspaceId: n.workspaceId,
        taskId: n.taskId,
        kind: n.kind,
        title: n.title,
        body: n.body,
        isRead: true,
        createdAt: n.createdAt,
      );
    }
    return _later(null);
  }

  @override
  Future<void> markAllRead() {
    for (var i = 0; i < _notifications.length; i++) {
      final n = _notifications[i];
      if (!n.isRead) {
        _notifications[i] = AppNotification(
          id: n.id,
          workspaceId: n.workspaceId,
          taskId: n.taskId,
          kind: n.kind,
          title: n.title,
          body: n.body,
          isRead: true,
          createdAt: n.createdAt,
        );
      }
    }
    return _later(null);
  }

  @override
  Future<String> pushVapidPublicKey() => _later('');
  @override
  Future<void> subscribePush({
    required String endpoint,
    required String p256dh,
    required String auth,
  }) => _later(null);
  @override
  Future<void> unsubscribePush(String endpoint) => _later(null);
  @override
  Future<void> testPush() => _later(null);

  @override
  Future<VoiceStatus> voiceStatus(String id) =>
      _later(VoiceStatus(configured: true, participants: const []));
  @override
  Future<VoiceToken> voiceToken(String id, {String? displayName}) => throw ApiError(
    503,
    'livekit_unconfigured',
    'Voice belum tersedia di versi uji.',
  );
  @override
  Future<void> voiceLeave(String id) => _later(null);
  @override
  Future<void> voiceEnd(String id) => _later(null);
  @override
  Future<List<String>> onlineUsers(String id) => _later([_user.id]);

  @override
  Future<GoogleFile> createGoogleFile(String id, String title, String type) {
    final f = GoogleFile(
      id: 'f${_seq++}',
      title: title,
      type: type,
      webViewUrl: '',
    );
    _files.add(f);
    _fileWorkspace[f.id] = id;
    return _later(f);
  }

  @override
  Future<GoogleFile> linkGoogleFile(
    String id,
    String urlOrId, {
    String? type,
    String? title,
  }) {
    final uri = Uri.tryParse(urlOrId.trim());
    final host = uri?.host.toLowerCase() ?? '';
    final isGoogleHost = host == 'docs.google.com' ||
        host == 'drive.google.com' ||
        host == 'keep.google.com' ||
        host == 'forms.gle';
    if (uri == null || uri.scheme != 'https' || !isGoogleHost) {
      throw ApiError(
        400,
        'validation_error',
        'Tempel link Google Workspace yang lengkap.',
      );
    }
    final first = uri.pathSegments.firstOrNull;
    final (inferredType, fallbackTitle) = switch (first) {
      'spreadsheets' => ('sheet', 'Google Sheets tertaut'),
      'presentation' => ('slide', 'Google Slides tertaut'),
      'forms' => ('form', 'Google Forms tertaut'),
      _ => host == 'keep.google.com'
          ? ('note', 'Google Keep tertaut')
          : host == 'forms.gle'
          ? ('form', 'Google Forms tertaut')
          : ('doc', 'Google Docs tertaut'),
    };
    final effectiveType = (type != null && type.isNotEmpty) ? type : inferredType;
    final f = GoogleFile(
      id: 'f${_seq++}',
      title: (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : fallbackTitle,
      type: effectiveType,
      webViewUrl: uri.toString(),
    );
    _files.add(f);
    _fileWorkspace[f.id] = id;
    return _later(f);
  }

  @override
  Future<void> unlinkGoogleFile(String id, String linkId) {
    _files.removeWhere((f) => f.id == linkId);
    return _later(null);
  }

  @override
  Future<void> disconnectGoogle() => _later(null);

  @override
  Future<AuthResult> exchange(String code, {String? codeVerifier}) =>
      _later(AuthResult('demo-access', 'demo-refresh', _user));
  @override
  Future<String> wsTicket() => _later('demo-ws-ticket');
  @override
  Future<AuthResult> refresh(String refreshToken) => exchange('demo');
  @override
  Future<void> logout(String refreshToken) => _later(null);
  @override
  Future<User> me() => _later(_user);

  @override
  Future<void> deleteAccount({String? confirmEmail}) => resetDemo(empty: true);

  @override
  Future<HomeData> home() {
    final now = DateTime.now();
    String urgency(Task t) {
      final due = t.dueAt;
      if (due == null) return 'none';
      if (due.isBefore(now)) return 'overdue';
      return due.difference(now).inHours <= 48 ? 'due_soon' : 'upcoming';
    }

    const order = ['overdue', 'due_soon', 'upcoming', 'none'];
    final mine =
        _tasks
            .where(
              (t) =>
                  t.assigneeId == _user.id && t.status != TaskStatus.completed,
            )
            .map(
              (t) => HomeTask(
                id: t.id,
                workspaceId: t.workspaceId,
                workspaceName: _find(t.workspaceId).name,
                title: t.title,
                status: t.status,
                dueAt: t.dueAt,
                urgency: urgency(t),
              ),
            )
            .toList()
          ..sort((a, b) => order.indexOf(a.urgency) - order.indexOf(b.urgency));

    WorkspaceSummary sum(Workspace w) {
      final ts = _tasks.where((t) => t.workspaceId == w.id).toList();
      final done = ts.where((t) => t.status == TaskStatus.completed).length;
      return WorkspaceSummary(
        id: w.id,
        name: w.name,
        avatarUrl: w.avatarUrl,
        myRole: w.myRole,
        memberCount: w.id == _wsId ? _members.length : 1,
        totalTasks: ts.length,
        completedTasks: done,
        progress: ts.isEmpty ? 0 : (done * 100 / ts.length).round(),
        openBlockers: _checkins
            .where((c) => c.isOpenBlocker && ts.any((t) => t.id == c.taskId))
            .length,
      );
    }

    return _later(
      HomeData(
        hasWorkspace: _allWorkspaces.isNotEmpty,
        hasInvited: _invited || _members.length > 1,
        googleConnected: true,
        hasTask: _tasks.isNotEmpty,
        workspaces: _allWorkspaces.map(sum).toList(),
        myTasks: mine,
        schedules: List.of(_schedules),
        voice: const [],
        attention: [
          for (final c in _checkins.where((c) => c.isOpenBlocker))
            AttentionItem(
              kind: 'blocker',
              workspaceId: _tasks
                  .firstWhere((t) => t.id == c.taskId)
                  .workspaceId,
              workspaceName: _find(
                _tasks.firstWhere((t) => t.id == c.taskId).workspaceId,
              ).name,
              taskId: c.taskId,
              taskTitle: c.taskTitle,
              detail: '${c.authorName}: ${c.blockerText}',
            ),
        ],
        unread: _notifications.where((n) => !n.isRead).length,
      ),
    );
  }

  @override
  Future<Workspace> createWorkspace(String name, String description) {
    final w = Workspace(
      id: 'demo-${_seq++}',
      name: name,
      description: description,
      createdBy: _user.id,
      myRole: 'owner',
    );
    _extra.add(w);
    return _later(w);
  }

  @override
  Future<Workspace> workspace(String id) async => _later(_find(id));
  @override
  Future<List<Member>> members(String id) => _later(
    id == _wsId
        ? List.of(_members)
        : [
            Member(
              userId: _user.id,
              displayName: _user.displayName,
              email: _user.email,
              avatarUrl: _user.avatarUrl,
              role: 'owner',
            ),
          ],
  );
  @override
  Future<CreatedInvite> createInvite(String id, {int hours = 72}) {
    _invited = true;
    final exp = DateTime.now().add(Duration(hours: hours));
    _invites.add(Invitation(id: 'i${_seq++}', expiresAt: exp));
    return _later(CreatedInvite(token: validInvite, expiresAt: exp));
  }

  @override
  Future<InvitePreview> invitePreview(String token) async {
    if (token == validInvite) {
      return _later(
        InvitePreview(
          status: 'valid',
          valid: true,
          workspaceName: _ws.name,
          description: _ws.description,
          avatarUrl: _ws.avatarUrl,
          inviterName: _user.displayName,
          memberCount: _members.length,
          expiresAt: DateTime.now().add(const Duration(days: 3)),
        ),
      );
    }
    if (token == 'demo-kedaluwarsa') {
      return _later(
        InvitePreview(status: 'expired', valid: false, workspaceName: _ws.name),
      );
    }
    throw ApiError(404, 'invalid_invitation', 'Undangan tidak ditemukan.');
  }

  @override
  Future<Workspace> acceptInvite(String token) => _later(_ws);

  @override
  Future<GoogleOAuthStatus> googleStatus() => _later(
    const GoogleOAuthStatus(
      connected: true,
      configured: true,
      googleEmail: 'dewi@contoh.example',
      hasDriveScope: true,
    ),
  );
  @override
  Future<bool> googleConnected() => _later(true);
  @override
  Future<String> googleAuthUrl() => _later('');

  @override
  Future<List<GoogleFile>> googleFiles(String id) =>
      _later(_files.where((f) => _fileWorkspace[f.id] == id).toList());
  @override
  Future<List<Schedule>> schedules(String id) =>
      _later(_schedules.where((s) => s.workspaceId == id).toList());
  @override
  Future<List<Task>> tasks(String id) =>
      _later(_tasks.where((t) => t.workspaceId == id).toList());

  @override
  Future<Task> createTask(
    String id, {
    required String title,
    String description = '',
    String? assigneeId,
    DateTime? dueAt,
    TaskStatus status = TaskStatus.notStarted,
  }) {
    final t = Task(
      id: 't${_seq++}',
      workspaceId: id,
      title: title,
      description: description,
      status: status,
      assigneeId: assigneeId,
      dueAt: dueAt,
      version: 1,
    );
    _tasks.add(t);
    return _later(t);
  }

  @override
  Future<Task> updateTask(
    String id,
    Task task, {
    TaskStatus? status,
    String? title,
    String? description,
    String? assigneeId,
    bool clearAssignee = false,
    DateTime? dueAt,
    bool clearDueAt = false,
  }) async {
    final i = _tasks.indexWhere((t) => t.id == task.id);
    if (i < 0) throw ApiError(404, 'not_found', 'Tugas tidak ditemukan.');
    final c = _tasks[i];
    if (c.version != task.version) {
      throw ApiError(
        409,
        'version_conflict',
        'Tugas sudah diubah anggota lain.',
      );
    }
    final u = Task(
      id: c.id,
      workspaceId: c.workspaceId,
      title: title ?? c.title,
      description: description ?? c.description,
      status: status ?? c.status,
      priority: c.priority,
      position: c.position,
      assigneeId: clearAssignee ? null : assigneeId ?? c.assigneeId,
      dueAt: clearDueAt ? null : dueAt ?? c.dueAt,
      version: c.version + 1,
    );
    _tasks[i] = u;
    return _later(u);
  }

  @override
  Future<void> deleteTask(String id, String taskId) {
    _tasks.removeWhere((t) => t.id == taskId);
    _checkins.removeWhere((c) => c.taskId == taskId);
    return _later(null);
  }

  @override
  Future<List<Checkin>> checkins(String id, String taskId) => _later(
    _checkins.where((c) => c.taskId == taskId).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
  );
  @override
  Future<List<Checkin>> blockers(String id) {
    final ids = _tasks
        .where((t) => t.workspaceId == id)
        .map((t) => t.id)
        .toSet();
    return _later(_checkins.where((c) => ids.contains(c.taskId)).toList());
  }

  @override
  Future<Checkin> createCheckin(
    String id,
    String taskId, {
    required int progress,
    String note = '',
    bool hasBlocker = false,
    String blockerText = '',
    bool needsHelp = false,
  }) {
    final c = Checkin(
      id: 'c${_seq++}',
      taskId: taskId,
      taskTitle: _tasks.firstWhere((t) => t.id == taskId).title,
      authorId: _user.id,
      authorName: _user.displayName,
      progress: progress,
      note: note,
      hasBlocker: hasBlocker,
      blockerText: blockerText,
      needsHelp: needsHelp,
      blockerStatus: hasBlocker || needsHelp ? 'open' : '',
      createdAt: DateTime.now(),
    );
    _checkins.add(c);
    return _later(c);
  }

  @override
  Future<Checkin> updateBlocker(
    String id,
    String checkinId, {
    required String status,
    String note = '',
  }) {
    final i = _checkins.indexWhere((c) => c.id == checkinId);
    final o = _checkins[i];
    final u = Checkin(
      id: o.id,
      taskId: o.taskId,
      taskTitle: o.taskTitle,
      authorId: o.authorId,
      authorName: o.authorName,
      progress: o.progress,
      note: o.note,
      hasBlocker: o.hasBlocker,
      blockerText: o.blockerText,
      needsHelp: o.needsHelp,
      blockerStatus: status,
      coordinatorNote: note,
      createdAt: o.createdAt,
    );
    _checkins[i] = u;
    return _later(u);
  }
}
