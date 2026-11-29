import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'models_collab.dart';

export 'models_collab.dart';

const apiBase = String.fromEnvironment(
  'COORA_API',
  defaultValue: 'https://api.coora.tech',
);

String googleLoginStartUrl({
  required String redirectTo,
  String? codeChallenge,
  String base = apiBase,
}) => Uri.parse('$base/api/v1/auth/google/start')
    .replace(
      queryParameters: {
        'redirect_to': redirectTo,
        if (codeChallenge != null && codeChallenge.isNotEmpty) ...{
          'code_challenge': codeChallenge,
          'code_challenge_method': 'S256',
        },
      },
    )
    .toString();

class ApiError implements Exception {
  ApiError(this.status, this.code, this.message);
  final int status;
  final String code, message;

  bool get isVersionConflict => code == 'version_conflict';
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
  Future<User> updateMe({
    String? displayName,
    String? username,
    String? avatarUrl,
  });

  Future<Workspace> updateWorkspace(String id, String name, String description);
  Future<void> deleteWorkspace(String id);
  Future<void> updateMemberRole(String id, String userId, String role);
  Future<void> removeMember(String id, String userId);
  Future<List<Invitation>> invitations(String id);
  Future<void> revokeInvite(String id, String invitationId);

  Future<List<ChatMessage>> messages(String id, {DateTime? before});
  Future<ChatMessage> sendMessage(
    String id,
    String content, {
    String? replyToId,
  });
  Future<ChatMessage> sendAttachmentMessage(
    String id, {
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String caption = '',
    String? replyToId,
    String channel = 'general',
  });
  Future<ChatMessage> sendVoiceNoteMessage(
    String id, {
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required int durationSeconds,
    String? replyToId,
    String channel = 'general',
  });
  Future<({Uint8List bytes, String mimeType})> fetchProtectedMedia(
    String urlOrPath,
  );
  Future<ChatMessage> editMessage(String id, String messageId, String content);
  Future<void> deleteMessage(String id, String messageId);

  /// Posisi baca terakhir chat tiap anggota: userId -> waktu baca terakhir.
  Future<Map<String, DateTime>> chatReads(String id);

  /// Tandai chat sudah dibaca sampai [messageId] (pesan terbaru yang terlihat).
  Future<void> markChatRead(String id, String messageId);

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

  Future<List<Availability>> availabilities(String id);
  Future<Availability> createAvailability(
    String id, {
    required DateTime slotStart,
    required DateTime slotEnd,
    String status,
  });
  Future<void> deleteAvailability(String id, String availabilityId);

  Future<NotificationPage> notifications({bool unreadOnly});
  Future<void> markRead(String notificationId);
  Future<void> markAllRead();
  Future<String> pushVapidPublicKey();
  Future<void> subscribePush({
    required String endpoint,
    required String p256dh,
    required String auth,
  });
  Future<void> unsubscribePush(String endpoint);
  Future<void> testPush();

  Future<VoiceStatus> voiceStatus(String id);
  Future<VoiceToken> voiceToken(String id, {String? displayName});
  Future<void> voiceLeave(String id);
  Future<void> voiceEnd(String id);
  Future<List<String>> onlineUsers(String id);

  Future<GoogleFile> createGoogleFile(String id, String title, String type);
  Future<GoogleFile> linkGoogleFile(
    String id,
    String urlOrId, {
    String? type,
    String? title,
  });
  Future<void> unlinkGoogleFile(String id, String linkId);
  Future<void> disconnectGoogle();

  Future<AuthResult> exchange(String code, {String? codeVerifier});
  Future<String> wsTicket();
  Future<AuthResult> refresh(String refreshToken);
  Future<void> logout(String refreshToken);
  Future<User> me();
  Future<void> deleteAccount({String? confirmEmail});

  Future<HomeData> home();
  Future<Workspace> createWorkspace(String name, String description);
  Future<Workspace> workspace(String id);
  Future<List<Member>> members(String id);
  Future<CreatedInvite> createInvite(String id, {int hours = 72});
  Future<InvitePreview> invitePreview(String token);
  Future<Workspace> acceptInvite(String token);

  Future<GoogleOAuthStatus> googleStatus();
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
    final effectiveQuery = method == 'GET'
        ? <String, String>{
            ...?query,
            '_ts': '${DateTime.now().millisecondsSinceEpoch}',
          }
        : query;
    final uri = Uri.parse('$apiBase/api/v1$path').replace(
      queryParameters: (effectiveQuery == null || effectiveQuery.isEmpty)
          ? null
          : effectiveQuery,
    );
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

  Future<dynamic> _sendMultipart(
    String path, {
    required String fieldName,
    required Uint8List bytes,
    required String fileName,
    Map<String, String> fields = const {},
    bool retried = false,
  }) async {
    final uri = Uri.parse('$apiBase/api/v1$path');
    final req = http.MultipartRequest('POST', uri);
    req.headers['Accept'] = 'application/json';
    final t = token();
    if (t != null) req.headers['Authorization'] = 'Bearer $t';
    req.fields.addAll(fields);
    req.files.add(
      http.MultipartFile.fromBytes(fieldName, bytes, filename: fileName),
    );

    final http.Response res;
    try {
      res = await http.Response.fromStream(
        await _http.send(req).timeout(const Duration(seconds: 45)),
      );
    } catch (_) {
      throw ApiError(0, 'offline', 'Koneksi terputus. Coba lagi.');
    }

    if (res.statusCode == 401 && !retried) {
      final fresh = await onRefresh();
      if (fresh != null) {
        return _sendMultipart(
          path,
          fieldName: fieldName,
          bytes: bytes,
          fileName: fileName,
          fields: fields,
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
  Future<User> updateMe({
    String? displayName,
    String? username,
    String? avatarUrl,
  }) async => User.fromJson(
    _m(
      await _send(
        'PATCH',
        '/auth/me',
        body: {
          'display_name': ?displayName,
          'username': ?username,
          'avatar_url': ?avatarUrl,
        },
      ),
    ),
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
  Future<ChatMessage> sendMessage(
    String id,
    String content, {
    String? replyToId,
  }) async => ChatMessage.fromJson(
    _m(
      await _send(
        'POST',
        '/workspaces/$id/messages',
        body: {
          'channel': 'general',
          'content': content,
          if (replyToId != null && replyToId.isNotEmpty) 'reply_to_id': replyToId,
        },
      ),
    ),
  );

  @override
  Future<ChatMessage> sendAttachmentMessage(
    String id, {
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String caption = '',
    String? replyToId,
    String channel = 'general',
  }) async {
    final lowerMime = mimeType.trim().toLowerCase();
    final normalizedMime =
        (lowerMime == 'image/jpg' ||
            lowerMime == 'image/pjpeg' ||
            lowerMime == 'image/jfif')
        ? 'image/jpeg'
        : lowerMime;
    final fields = <String, String>{
      'channel': channel,
      if (normalizedMime.isNotEmpty) 'mime_type': normalizedMime,
      if (caption.trim().isNotEmpty) 'content': caption.trim(),
      if (replyToId != null && replyToId.isNotEmpty) 'reply_to_id': replyToId,
    };
    return ChatMessage.fromJson(
      _m(
        await _sendMultipart(
          '/workspaces/$id/messages/attachment',
          fieldName: 'file',
          bytes: bytes,
          fileName: fileName,
          fields: fields,
        ),
      ),
    );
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
  }) async {
    final fields = <String, String>{
      'channel': channel,
      if (durationSeconds > 0) 'duration_seconds': '$durationSeconds',
      if (replyToId != null && replyToId.isNotEmpty) 'reply_to_id': replyToId,
    };
    try {
      return ChatMessage.fromJson(
        _m(
          await _sendMultipart(
            '/workspaces/$id/messages/voice-note',
            fieldName: 'file',
            bytes: bytes,
            fileName: fileName,
            fields: fields,
          ),
        ),
      );
    } on ApiError catch (e) {
      if (e.status != 404 && e.status != 405) rethrow;
      return sendAttachmentMessage(
        id,
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
        replyToId: replyToId,
        channel: channel,
      );
    }
  }

  @override
  Future<({Uint8List bytes, String mimeType})> fetchProtectedMedia(
    String urlOrPath, {
    bool retried = false,
  }) async {
    final baseUri = Uri.parse(apiBase);
    final raw = urlOrPath.trim();
    final target = raw.startsWith('http://') || raw.startsWith('https://')
        ? Uri.parse(raw)
        : baseUri.resolve(raw);
    if (target.origin != baseUri.origin) {
      throw ApiError(403, 'forbidden', 'Origin media tidak diizinkan.');
    }
    final req = http.Request('GET', target);
    final t = token();
    if (t != null) req.headers['Authorization'] = 'Bearer $t';

    final http.Response res;
    try {
      res = await http.Response.fromStream(
        await _http.send(req).timeout(const Duration(seconds: 30)),
      );
    } catch (_) {
      throw ApiError(0, 'offline', 'Koneksi terputus. Coba lagi.');
    }

    if (res.statusCode == 401 && !retried) {
      final fresh = await onRefresh();
      if (fresh != null) {
        return fetchProtectedMedia(urlOrPath, retried: true);
      }
    }

    if (res.statusCode >= 400) {
      Map<String, dynamic>? json;
      try {
        json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      } catch (_) {}
      final e = json?['error'] as Map<String, dynamic>?;
      throw ApiError(
        res.statusCode,
        e?['code'] as String? ?? 'unknown',
        e?['message'] as String? ?? 'Gagal memuat lampiran.',
      );
    }
    final contentType = (res.headers['content-type'] ?? '')
        .split(';')
        .first
        .trim();
    return (
      bytes: res.bodyBytes,
      mimeType: contentType.isNotEmpty
          ? contentType
          : 'application/octet-stream',
    );
  }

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

  @override
  Future<Map<String, DateTime>> chatReads(String id) async {
    // _send sudah membuka amplop `data`.
    return parseChatReads(await _send('GET', '/workspaces/$id/messages/reads'));
  }

  @override
  Future<void> markChatRead(String id, String messageId) async {
    await _send(
      'POST',
      '/workspaces/$id/messages/read',
      body: {'message_id': messageId},
    );
  }

  Map<String, dynamic> _scheduleBody(
    String title,
    DateTime startsAt,
    DateTime endsAt,
    String location,
    String color,
  ) => {
    'title': title,
    'description': encodeScheduleColorDescription(color),
    'color': normalizeScheduleColor(color),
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
        body: _scheduleBody(title, startsAt, endsAt, location, color),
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
        body: _scheduleBody(title, startsAt, endsAt, location, color),
      ),
    ),
  );

  @override
  Future<void> deleteSchedule(String id, String scheduleId) async {
    await _send('DELETE', '/workspaces/$id/schedules/$scheduleId');
  }

  @override
  Future<List<Availability>> availabilities(String id) async => _l(
    await _send('GET', '/workspaces/$id/availabilities'),
    Availability.fromJson,
  );

  @override
  Future<Availability> createAvailability(
    String id, {
    required DateTime slotStart,
    required DateTime slotEnd,
    String status = 'available',
  }) async => Availability.fromJson(
    _m(
      await _send(
        'POST',
        '/workspaces/$id/availabilities',
        body: {
          'slot_start': slotStart.toUtc().toIso8601String(),
          'slot_end': slotEnd.toUtc().toIso8601String(),
          'status': status,
        },
      ),
    ),
  );

  @override
  Future<void> deleteAvailability(String id, String availabilityId) async {
    await _send('DELETE', '/workspaces/$id/availabilities/$availabilityId');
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
  Future<String> pushVapidPublicKey() async {
    final d = _m(await _send('GET', '/notifications/push/vapid-public-key'));
    return ((d['public_key'] as String?) ??
            (d['vapid_public_key'] as String?) ??
            '')
        .trim();
  }

  @override
  Future<void> subscribePush({
    required String endpoint,
    required String p256dh,
    required String auth,
  }) async {
    await _send(
      'POST',
      '/notifications/push/subscribe',
      body: {
        'endpoint': endpoint,
        'keys': {'p256dh': p256dh, 'auth': auth},
      },
    );
  }

  @override
  Future<void> unsubscribePush(String endpoint) async {
    await _send(
      'DELETE',
      '/notifications/push/subscribe',
      body: {'endpoint': endpoint},
    );
  }

  @override
  Future<void> testPush() async {
    await _send('POST', '/notifications/push/test', body: const {});
  }

  @override
  Future<VoiceStatus> voiceStatus(String id) async => VoiceStatus.fromJson(
    _m(await _send('GET', '/workspaces/$id/voice/active')),
  );

  @override
  Future<VoiceToken> voiceToken(String id, {String? displayName}) async {
    final name = displayName?.trim();
    final d = _m(
      await _send(
        'POST',
        '/workspaces/$id/voice/token',
        query: name != null && name.isNotEmpty
            ? {'display_name': name}
            : null,
      ),
    );
    return VoiceToken(d['livekit_url'] as String, d['token'] as String);
  }

  @override
  Future<void> voiceLeave(String id) async {
    await _send('POST', '/workspaces/$id/voice/leave');
  }

  @override
  Future<void> voiceEnd(String id) async {
    await _send('POST', '/workspaces/$id/voice/end');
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
  Future<GoogleFile> linkGoogleFile(
    String id,
    String urlOrId, {
    String? type,
    String? title,
  }) async => GoogleFile.fromJson(
    _m(
      await _send(
        'POST',
        '/workspaces/$id/google/files/link',
        body: {
          'url_or_id': urlOrId,
          if (type != null && type.isNotEmpty) 'type': type,
          if (title != null && title.isNotEmpty) 'title': title,
        },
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
  Future<AuthResult> exchange(String code, {String? codeVerifier}) async =>
      AuthResult.fromJson(
        _m(
          await _send(
            'POST',
            '/auth/google/exchange',
            body: {
              'code': code,
              if (codeVerifier != null && codeVerifier.isNotEmpty)
                'code_verifier': codeVerifier,
            },
            auth: false,
          ),
        ),
      );

  @override
  Future<String> wsTicket() async {
    final d = _m(await _send('POST', '/auth/ws-ticket', body: const {}));
    return (d['ticket'] as String? ?? '').trim();
  }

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
  Future<void> deleteAccount({String? confirmEmail}) async {
    final email = confirmEmail?.trim();
    await _send(
      'DELETE',
      '/auth/me',
      body: (email != null && email.isNotEmpty) ? {'confirm_email': email} : null,
    );
  }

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
  Future<CreatedInvite> createInvite(String id, {int hours = 72}) async {
    final d = _m(
      await _send(
        'POST',
        '/workspaces/$id/invitations',
        body: {'expires_in_hours': hours},
      ),
    );
    final inv = d['invitation'];
    DateTime? expiresAt;
    if (inv is Map && inv['expires_at'] is String) {
      expiresAt = DateTime.tryParse(inv['expires_at'] as String)?.toLocal();
    }
    return CreatedInvite(token: d['token'] as String, expiresAt: expiresAt);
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
  Future<GoogleOAuthStatus> googleStatus() async {
    final d = _m(await _send('GET', '/google/oauth/status'));
    final authorized = d['authorized'] == true;
    final hasDriveScope = d['has_drive_scope'] == true;
    return GoogleOAuthStatus(
      connected: authorized && hasDriveScope,
      configured: d['configured'] != false,
      googleEmail: (d['google_email'] as String? ?? '').trim(),
      hasDriveScope: hasDriveScope,
    );
  }

  @override
  Future<bool> googleConnected() async => (await googleStatus()).connected;

  @override
  Future<String> googleAuthUrl() async {
    final d = _m(await _send('POST', '/google/oauth/ticket', body: const {}));
    final raw = ((d['start_url'] as String?) ?? (d['auth_url'] as String?) ?? '')
        .trim();
    if (raw.isEmpty) {
      throw ApiError(502, 'google_upstream_error', 'URL OAuth Google kosong.');
    }
    return Uri.parse(apiBase).resolve(raw).toString();
  }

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
