import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'models_collab.dart';

export 'models_collab.dart';

const apiBase = String.fromEnvironment(
  'COORA_API',
  defaultValue: 'https://20-205-4-142.sslip.io',
);

class ApiError implements Exception {
  ApiError(this.status, this.code, this.message);
  final int status;
  final String code, message;

  bool get isVersionConflict => code == 'version_conflict';
  bool get isUnauthenticated => status == 401;
  bool get isForbidden => status == 403;
  bool get isNotFound => status == 404;
  bool get isOffline => status == 0;

  @override
  String toString() => 'ApiError($status, $code)';
}

/// Kontrak yang dipakai layar. Implementasinya [HttpApi] dan DemoApi.
abstract class CooraApi {
  Future<AuthResult> login(String email, String password);
  Future<AuthResult> register(String email, String password, String name);
  Future<User> updateMe({String? displayName});

  Future<Workspace> updateWorkspace(String id, String name, String description);
  Future<void> deleteWorkspace(String id);
  Future<void> updateMemberRole(String id, String userId, String role);
  Future<void> removeMember(String id, String userId);
  Future<List<Invitation>> invitations(String id);
  Future<void> revokeInvite(String id, String invitationId);

  Future<List<ChatMessage>> messages(String id, {DateTime? before});
  Future<ChatMessage> sendMessage(String id, String content);
  Future<ChatMessage> editMessage(String id, String messageId, String content);
  Future<void> deleteMessage(String id, String messageId);

  Future<Schedule> createSchedule(
    String id, {
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    String location,
    String color,
  });
  Future<Schedule> updateSchedule(
    String id,
    String scheduleId, {
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    String location,
    String color,
  });
  Future<void> deleteSchedule(String id, String scheduleId);

  Future<NotificationPage> notifications({bool unreadOnly});
  Future<void> markRead(String notificationId);
  Future<void> markAllRead();

  Future<VoiceStatus> voiceStatus(String id);
  Future<VoiceToken> voiceToken(String id);
  Future<void> voiceLeave(String id);
  Future<List<String>> onlineUsers(String id);

  Future<GoogleFile> createGoogleFile(String id, String title, String type);
  Future<GoogleFile> linkGoogleFile(String id, String urlOrId);
  Future<void> unlinkGoogleFile(String id, String linkId);
  Future<void> disconnectGoogle();

  Future<AuthResult> exchange(String code);
  Future<AuthResult> refresh(String refreshToken);
  Future<void> logout(String refreshToken);
  Future<User> me();

  Future<HomeData> home();
  Future<Workspace> createWorkspace(String name, String description);
  Future<Workspace> workspace(String id);
  Future<List<Member>> members(String id);
  Future<String> createInvite(String id, {int hours = 72});
  Future<InvitePreview> invitePreview(String token);
  Future<Workspace> acceptInvite(String token);

  Future<bool> googleConnected();
  Future<String> googleAuthUrl();
  Future<List<GoogleFile>> googleFiles(String id);
  Future<List<Schedule>> schedules(String id);

  Future<List<Task>> tasks(String id);
  Future<Task> createTask(
    String id, {
    required String title,
    String description,
    String? assigneeId,
    DateTime? dueAt,
    TaskStatus status,
  });
  Future<Task> updateTask(
    String id,
    Task task, {
    TaskStatus? status,
    String? title,
    String? description,
    String? assigneeId,
    bool clearAssignee,
    DateTime? dueAt,
    bool clearDueAt,
  });
  Future<void> deleteTask(String id, String taskId);

  Future<List<Checkin>> checkins(String id, String taskId);
  Future<List<Checkin>> blockers(String id);
  Future<Checkin> createCheckin(
    String id,
    String taskId, {
    required int progress,
    String note,
    bool hasBlocker,
    String blockerText,
    bool needsHelp,
  });
  Future<Checkin> updateBlocker(
    String id,
    String checkinId, {
    required String status,
    String note,
  });
}

class HttpApi implements CooraApi {
  HttpApi({required this.token, required this.onRefresh, http.Client? client})
    : _http = client ?? http.Client();

  final String? Function() token;

  /// Mengembalikan access token baru, atau null bila sesi berakhir.
  final Future<String?> Function() onRefresh;
  final http.Client _http;

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool auth = true,
    bool retried = false,
  }) async {
    final uri = Uri.parse('$apiBase/api/v1$path')
        .replace(queryParameters: query);
    final req = http.Request(method, uri);
    req.headers['Accept'] = 'application/json';
    final t = token();
    if (auth && t != null) req.headers['Authorization'] = 'Bearer $t';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    final http.Response res;
    try {
      res = await http.Response.fromStream(
        await _http.send(req).timeout(const Duration(seconds: 20)),
      );
    } catch (_) {
      throw ApiError(0, 'offline', 'Koneksi terputus. Coba lagi.');
    }

    if (res.statusCode == 401 && auth && !retried) {
      final fresh = await onRefresh();
      if (fresh != null) {
        return _send(
          method,
          path,
          body: body,
          query: query,
          auth: auth,
          retried: true,
        );
      }
    }

    Map<String, dynamic>? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}

    if (res.statusCode >= 400) {
      final e = json?['error'] as Map<String, dynamic>?;
      throw ApiError(
        res.statusCode,
        e?['code'] as String? ?? 'unknown',
        e?['message'] as String? ?? 'Terjadi kesalahan.',
      );
    }
    return json?['data'];
  }

  Map<String, dynamic> _m(Object? v) => Map<String, dynamic>.from(v as Map);
  List<T> _l<T>(Object? v, T Function(Map<String, dynamic>) f) =>
      (v as List? ?? const []).map((e) => f(_m(e))).toList();

  @override
  Future<AuthResult> login(String email, String password) async =>
      AuthResult.fromJson(
        _m(
          await _send(
            'POST',
            '/auth/login',
            body: {'email': email, 'password': password},
            auth: false,
          ),
        ),
      );

  @override
  Future<AuthResult> register(
    String email,
    String password,
    String name,
  ) async => AuthResult.fromJson(
    _m(
      await _send(
        'POST',
        '/auth/register',
        body: {'email': email, 'password': password, 'display_name': name},
        auth: false,
      ),
    ),
  );

  @override
  Future<User> updateMe({String? displayName}) async => User.fromJson(
    _m(await _send('PATCH', '/auth/me', body: {'display_name': ?displayName})),
  );

  @override
  Future<Workspace> updateWorkspace(
    String id,
    String name,
    String description,
  ) async => Workspace.fromJson(
    _m(
      await _send(
        'PATCH',
        '/workspaces/$id',
        body: {'name': name, 'description': description},
      ),
    ),
  );

  @override
  Future<void> deleteWorkspace(String id) async {
    await _send('DELETE', '/workspaces/$id');
  }

  @override
  Future<void> updateMemberRole(String id, String userId, String role) async {
    await _send(
      'PATCH',
      '/workspaces/$id/members/$userId',
      body: {'role': role},
    );
  }

  @override
  Future<void> removeMember(String id, String userId) async {
    await _send('DELETE', '/workspaces/$id/members/$userId');
  }

  @override
  Future<List<Invitation>> invitations(String id) async => _l(
    await _send('GET', '/workspaces/$id/invitations'),
    Invitation.fromJson,
  );

  @override
  Future<void> revokeInvite(String id, String invitationId) async {
    await _send('DELETE', '/workspaces/$id/invitations/$invitationId');
  }

  @override
  Future<List<ChatMessage>> messages(String id, {DateTime? before}) async => _l(
    await _send(
      'GET',
      '/workspaces/$id/messages',
      query: {
        'channel': 'general',
        'limit': '50',
        if (before != null) 'before': before.toUtc().toIso8601String(),
      },
    ),
    ChatMessage.fromJson,
  );

  @override
  Future<ChatMessage> sendMessage(String id, String content) async =>
      ChatMessage.fromJson(
        _m(
          await _send(
            'POST',
            '/workspaces/$id/messages',
            body: {'channel': 'general', 'content': content},
          ),
        ),
      );

  @override
  Future<ChatMessage> editMessage(
    String id,
    String messageId,
    String content,
  ) async => ChatMessage.fromJson(
    _m(
      await _send(
        'PATCH',
        '/workspaces/$id/messages/$messageId',
        body: {'content': content},
      ),
    ),
  );

  @override
  Future<void> deleteMessage(String id, String messageId) async {
    await _send('DELETE', '/workspaces/$id/messages/$messageId');
  }

  Map<String, dynamic> _scheduleBody(
    String title,
    DateTime startsAt,
    DateTime endsAt,
    String location,
  ) => {
    'title': title,
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': endsAt.toUtc().toIso8601String(),
    'location_or_link': location,
  };

  @override
  Future<Schedule> createSchedule(
    String id, {
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    String location = '',
    String color = 'biru',
  }) async => Schedule.fromJson(
    _m(
      await _send(
        'POST',
        '/workspaces/$id/schedules',
        body: _scheduleBody(title, startsAt, endsAt, location),
      ),
    ),
  );

  @override
  Future<Schedule> updateSchedule(
    String id,
    String scheduleId, {
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    String location = '',
    String color = 'biru',
  }) async => Schedule.fromJson(
    _m(
      await _send(
        'PATCH',
        '/workspaces/$id/schedules/$scheduleId',
        body: _scheduleBody(title, startsAt, endsAt, location),
      ),
    ),
  );

  @override
  Future<void> deleteSchedule(String id, String scheduleId) async {
    await _send('DELETE', '/workspaces/$id/schedules/$scheduleId');
  }

  @override
  Future<NotificationPage> notifications({bool unreadOnly = false}) async {
    final d = _m(
      await _send(
        'GET',
        '/notifications',
        query: {'limit': '50', if (unreadOnly) 'unread_only': 'true'},
      ),
    );
    return NotificationPage(
      _l(d['items'], AppNotification.fromJson),
      d['unread_count'] as int? ?? 0,
    );
  }

  @override
  Future<void> markRead(String notificationId) async {
    await _send('PATCH', '/notifications/$notificationId/read');
  }

  @override
  Future<void> markAllRead() async {
    await _send('POST', '/notifications/read-all', body: const {});
  }

  @override
  Future<VoiceStatus> voiceStatus(String id) async => VoiceStatus.fromJson(
    _m(await _send('GET', '/workspaces/$id/voice/active')),
  );

  @override
  Future<VoiceToken> voiceToken(String id) async {
    final d = _m(await _send('POST', '/workspaces/$id/voice/token'));
    return VoiceToken(d['livekit_url'] as String, d['token'] as String);
  }

  @override
  Future<void> voiceLeave(String id) async {
    await _send('POST', '/workspaces/$id/voice/leave');
  }

  @override
  Future<List<String>> onlineUsers(String id) async {
    final d = _m(await _send('GET', '/workspaces/$id/ws/online'));
    return (d['online_user_ids'] as List? ?? const []).cast<String>();
  }

  @override
  Future<GoogleFile> createGoogleFile(
    String id,
    String title,
    String type,
  ) async => GoogleFile.fromJson(
    _m(
      await _send(
        'POST',
        '/workspaces/$id/google/files',
        body: {'title': title, 'type': type, 'role': 'writer'},
      ),
    ),
  );

  @override
  Future<GoogleFile> linkGoogleFile(String id, String urlOrId) async =>
      GoogleFile.fromJson(
        _m(
          await _send(
            'POST',
            '/workspaces/$id/google/files/link',
            body: {'url_or_id': urlOrId},
          ),
        ),
      );

  @override
  Future<void> unlinkGoogleFile(String id, String linkId) async {
    await _send('DELETE', '/workspaces/$id/google/files/$linkId');
  }

  @override
  Future<void> disconnectGoogle() async {
    await _send('DELETE', '/google/oauth');
  }

  @override
  Future<AuthResult> exchange(String code) async => AuthResult.fromJson(
    _m(
      await _send(
        'POST',
        '/auth/google/exchange',
        body: {'code': code},
        auth: false,
      ),
    ),
  );

  @override
  Future<AuthResult> refresh(String refreshToken) async => AuthResult.fromJson(
    _m(
      await _send(
        'POST',
        '/auth/refresh',
        body: {'refresh_token': refreshToken},
        auth: false,
      ),
    ),
  );

  @override
  Future<void> logout(String refreshToken) async {
    await _send(
      'POST',
      '/auth/logout',
      body: {'refresh_token': refreshToken},
      auth: false,
    );
  }

  @override
  Future<User> me() async => User.fromJson(_m(await _send('GET', '/auth/me')));

  @override
  Future<HomeData> home() async =>
      HomeData.fromJson(_m(await _send('GET', '/home')));

  @override
  Future<Workspace> createWorkspace(String name, String description) async =>
      Workspace.fromJson(
        _m(
          await _send(
            'POST',
            '/workspaces',
            body: {'name': name, 'description': description},
          ),
        ),
      );

  @override
  Future<Workspace> workspace(String id) async =>
      Workspace.fromJson(_m(await _send('GET', '/workspaces/$id')));

  @override
  Future<List<Member>> members(String id) async =>
      _l(await _send('GET', '/workspaces/$id/members'), Member.fromJson);

  @override
  Future<String> createInvite(String id, {int hours = 72}) async {
    final d = _m(
      await _send(
        'POST',
        '/workspaces/$id/invitations',
        body: {'expires_in_hours': hours},
      ),
    );
    return d['token'] as String;
  }

  @override
  Future<InvitePreview> invitePreview(String token) async =>
      InvitePreview.fromJson(
        _m(
          await _send(
            'GET',
            '/invitations/preview',
            query: {'token': token},
            auth: false,
          ),
        ),
      );

  @override
  Future<Workspace> acceptInvite(String token) async => Workspace.fromJson(
    _m(await _send('POST', '/invitations/accept', body: {'token': token})),
  );

  @override
  Future<bool> googleConnected() async {
    final d = _m(await _send('GET', '/google/oauth/status'));
    return d['authorized'] == true && d['has_drive_scope'] == true;
  }

  @override
  Future<String> googleAuthUrl() async =>
      _m(await _send('GET', '/google/oauth/url'))['auth_url'] as String;

  @override
  Future<List<GoogleFile>> googleFiles(String id) async => _l(
    await _send('GET', '/workspaces/$id/google/files'),
    GoogleFile.fromJson,
  );

  @override
  Future<List<Schedule>> schedules(String id) async =>
      _l(await _send('GET', '/workspaces/$id/schedules'), Schedule.fromJson);

  @override
  Future<List<Task>> tasks(String id) async =>
      _l(await _send('GET', '/workspaces/$id/tasks'), Task.fromJson);

  @override
  Future<Task> createTask(
    String id, {
    required String title,
    String description = '',
    String? assigneeId,
    DateTime? dueAt,
    TaskStatus status = TaskStatus.notStarted,
  }) async => Task.fromJson(
    _m(
      await _send(
        'POST',
        '/workspaces/$id/tasks',
        body: {
          'title': title,
          'description': description,
          'status': status.api,
          'priority': 'medium',
          'assignee_id': ?assigneeId,
          if (dueAt != null) 'due_at': dueAt.toUtc().toIso8601String(),
        },
      ),
    ),
  );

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
  }) async => Task.fromJson(
    _m(
      await _send(
        'PATCH',
        '/workspaces/$id/tasks/${task.id}',
        body: {
          'version': task.version,
          if (status != null) 'status': status.api,
          'title': ?title,
          'description': ?description,
          'assignee_id': ?assigneeId,
          if (clearAssignee) 'clear_assignee': true,
          if (dueAt != null) 'due_at': dueAt.toUtc().toIso8601String(),
          if (clearDueAt) 'clear_due_at': true,
        },
      ),
    ),
  );

  @override
  Future<void> deleteTask(String id, String taskId) async {
    await _send('DELETE', '/workspaces/$id/tasks/$taskId');
  }

  @override
  Future<List<Checkin>> checkins(String id, String taskId) async => _l(
    await _send('GET', '/workspaces/$id/tasks/$taskId/checkins'),
    Checkin.fromJson,
  );

  @override
  Future<List<Checkin>> blockers(String id) async => _l(
    await _send(
      'GET',
      '/workspaces/$id/checkins/blockers',
      query: {'status': 'all'},
    ),
    Checkin.fromJson,
  );

  @override
  Future<Checkin> createCheckin(
    String id,
    String taskId, {
    required int progress,
    String note = '',
    bool hasBlocker = false,
    String blockerText = '',
    bool needsHelp = false,
  }) async => Checkin.fromJson(
    _m(
      await _send(
        'POST',
        '/workspaces/$id/tasks/$taskId/checkins',
        body: {
          'progress_percent': progress,
          'note': note,
          'has_blocker': hasBlocker,
          'blocker_text': blockerText,
          'needs_help': needsHelp,
        },
      ),
    ),
  );

  @override
  Future<Checkin> updateBlocker(
    String id,
    String checkinId, {
    required String status,
    String note = '',
  }) async => Checkin.fromJson(
    _m(
      await _send(
        'PATCH',
        '/workspaces/$id/checkins/$checkinId',
        body: {'blocker_status': status, 'coordinator_note': note},
      ),
    ),
  );
}
