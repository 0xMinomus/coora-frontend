import 'dart:convert';

import 'package:coora/app/theme.dart';
import 'package:coora/core/api.dart';
import 'package:coora/core/demo_api.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/session.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('googleLoginStartUrl builds start endpoint with redirect_to query', () {
    final url = googleLoginStartUrl(
      redirectTo: 'http://localhost:3000/auth/callback',
    );
    final uri = Uri.parse(url);
    expect(uri.scheme, 'https');
    expect(uri.host, '20-205-4-142.sslip.io');
    expect(uri.path, '/api/v1/auth/google/start');
    expect(
      uri.queryParameters['redirect_to'],
      'http://localhost:3000/auth/callback',
    );
  });

  test('HttpApi.exchange posts code and parses AuthResult', () async {
    late http.Request captured;
    final client = MockClient((req) async {
      captured = req;
      return http.Response(
        jsonEncode({
          'data': {
            'access_token': 'acc-1',
            'refresh_token': 'ref-1',
            'user': {
              'id': 'u-1',
              'email': 'anggra@example.com',
              'display_name': 'Anggra',
              'avatar_url': '',
            },
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = HttpApi(
      token: () => null,
      onRefresh: () async => null,
      client: client,
    );
    final res = await api.exchange('test-code');

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/auth/google/exchange');
    expect(jsonDecode(captured.body), {'code': 'test-code'});
    expect(res.accessToken, 'acc-1');
    expect(res.refreshToken, 'ref-1');
    expect(res.user.id, 'u-1');
    expect(res.user.email, 'anggra@example.com');
    expect(res.user.displayName, 'Anggra');
  });

  test('HttpApi.voiceToken sends display_name query when provided', () async {
    late http.Request captured;
    final client = MockClient((req) async {
      captured = req;
      return http.Response(
        jsonEncode({
          'data': {
            'livekit_url': 'wss://livekit.example.com',
            'token': 'lk-tok-1',
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = HttpApi(
      token: () => 'acc-1',
      onRefresh: () async => null,
      client: client,
    );
    final tok = await api.voiceToken('ws-1', displayName: 'Anggra');

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/workspaces/ws-1/voice/token');
    expect(captured.url.queryParameters['display_name'], 'Anggra');
    expect(captured.headers['Authorization'], 'Bearer acc-1');
    expect(tok.url, 'wss://livekit.example.com');
    expect(tok.token, 'lk-tok-1');
  });

  test('DemoApi.exchange returns valid demo AuthResult', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final api = DemoApi(prefs);

    final res = await api.exchange('demo');
    expect(res.accessToken, isNotEmpty);
    expect(res.refreshToken, isNotEmpty);
    expect(res.user.id, isNotEmpty);
    expect(res.user.displayName, isNotEmpty);
  });

  test('Session.load clears stale demo tokens when demoMode is false', () async {
    SharedPreferences.setMockInitialValues({
      'coora.access': 'demo-access',
      'coora.refresh': 'demo-refresh',
      'coora.user': '{"id":"u1","email":"d@coora.invalid","display_name":"Dewi"}',
    });

    final session = await Session.load();
    final prefs = await SharedPreferences.getInstance();

    expect(session.isSignedIn, isFalse);
    expect(session.accessToken, isNull);
    expect(prefs.containsKey('coora.access'), isFalse);
    expect(prefs.containsKey('coora.refresh'), isFalse);
    expect(prefs.containsKey('coora.user'), isFalse);
  });

  test('validateUsername accepts valid usernames and rejects invalid ones', () {
    expect(validateUsername('anggra.k'), isNull);
    expect(validateUsername('dewi_01'), isNull);
    expect(validateUsername('ab'), isNotNull);
    expect(validateUsername('anggra krishna'), isNotNull);
    expect(validateUsername('.anggra'), isNotNull);
    expect(validateUsername('anggra.'), isNotNull);
    expect(validateUsername('anggra..k'), isNotNull);
  });

  test('suggestUsername creates valid usernames from email or display name', () {
    for (final candidate in [
      suggestUsername('Anggra.Krishna+dev@gmail.com', 'Anggra'),
      suggestUsername('ab@gmail.com', 'AB'),
      suggestUsername('', 'Dewi Ayu!'),
      suggestUsername('very.long.student.email.address@unud.ac.id', 'Long'),
      suggestUsername('', '!!'),
    ]) {
      expect(validateUsername(candidate), isNull, reason: 'Got: $candidate');
    }
  });

  test('Session profile setup persists display_name and username across load for new accounts', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final requests = <http.Request>[];
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final client = MockClient((req) async {
      requests.add(req);
      if (req.url.path == '/api/v1/auth/google/exchange') {
        return http.Response(
          jsonEncode({
            'data': {
              'access_token': 'acc-live',
              'refresh_token': 'ref-live',
              'user': {
                'id': 'u-99',
                'email': 'anggra@gmail.com',
                'display_name': 'Anggra Google',
                'avatar_url': '',
                'created_at': nowIso,
                'updated_at': nowIso,
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.url.path == '/api/v1/auth/me' && req.method == 'PATCH') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'data': {
              'id': 'u-99',
              'email': 'anggra@gmail.com',
              'display_name': body['display_name'],
              'avatar_url': '',
              'created_at': nowIso,
              'updated_at': nowIso,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('not found', 404);
    });

    final api = HttpApi(
      token: () => 'acc-live',
      onRefresh: () async => null,
      client: client,
    );
    final session = Session(prefs, api: api);
    await session.signInWithCode('code-123');
    expect(session.needsProfileSetup, isTrue);

    await session.completeProfile(displayName: 'Anggra', username: 'Anggra.K');
    expect(session.needsProfileSetup, isFalse);
    expect(session.user?.displayName, 'Anggra');
    expect(session.user?.username, 'anggra.k');
    expect(session.user?.handle, '@anggra.k');

    final patchReq = requests.last;
    expect(patchReq.method, 'PATCH');
    expect(patchReq.url.path, '/api/v1/auth/me');
    expect(jsonDecode(patchReq.body), {
      'display_name': 'Anggra',
      'username': 'anggra.k',
    });

    final reloaded = await Session.load(api: api);
    expect(reloaded.needsProfileSetup, isFalse);
    expect(reloaded.user?.displayName, 'Anggra');
    expect(reloaded.user?.username, 'anggra.k');
    expect(reloaded.user?.handle, '@anggra.k');
  });

  test('Any account without a username is asked for one, even an older account', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();
    final createdIso = now.subtract(const Duration(hours: 2)).toIso8601String();
    final updatedIso = now.toIso8601String();
    final client = MockClient((req) async {
      if (req.url.path == '/api/v1/auth/google/exchange') {
        return http.Response(
          jsonEncode({
            'data': {
              'access_token': 'acc-old',
              'refresh_token': 'ref-old',
              'user': {
                'id': 'u-existing',
                'email': 'lama@gmail.com',
                'display_name': 'Akun Lama',
                'avatar_url': '',
                'created_at': createdIso,
                'updated_at': updatedIso,
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('not found', 404);
    });

    final api = HttpApi(
      token: () => 'acc-old',
      onRefresh: () async => null,
      client: client,
    );
    final session = Session(prefs, api: api);
    await session.signInWithCode('code-old');
    expect(session.isSignedIn, isTrue);
    expect(session.needsProfileSetup, isTrue);

    final reloaded = await Session.load(api: api);
    expect(reloaded.isSignedIn, isTrue);
    expect(reloaded.needsProfileSetup, isTrue);

    // Langkah profil yang sudah diselesaikan untuk akun ini menghentikannya.
    await prefs.setString('coora.username.u-existing', 'akun.lama');
    await prefs.setBool('coora.profile_confirmed.u-existing', true);
    final withUsername = await Session.load(api: api);
    expect(withUsername.needsProfileSetup, isFalse);
  });

  test('Backend auto-generated username still asks for profile until chosen', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    String? changedAt;
    var username = 'anggrakrishna000';
    final client = MockClient((req) async {
      Map<String, dynamic> userJson() => {
        'id': 'u-auto',
        'email': 'anggrakrishna000@gmail.com',
        'display_name': 'Anggra',
        'avatar_url': '',
        'username': username,
        'username_changed_at': ?changedAt,
      };
      if (req.url.path == '/api/v1/auth/google/exchange') {
        return http.Response(
          jsonEncode({
            'data': {
              'access_token': 'acc-auto',
              'refresh_token': 'ref-auto',
              'user': userJson(),
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.method == 'PATCH' && req.url.path == '/api/v1/auth/me') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final next = body['username'] as String?;
        // Sama seperti backend 4ee4e13: changed_at hanya terisi bila berubah.
        if (next != null && next != username) {
          username = next;
          changedAt = DateTime.now().toUtc().toIso8601String();
        }
        return http.Response(
          jsonEncode({'data': userJson()}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('not found', 404);
    });
    final api = HttpApi(
      token: () => 'acc-auto',
      onRefresh: () async => null,
      client: client,
    );

    final session = Session(prefs, api: api);
    await session.signInWithCode('code-auto');
    expect(session.user?.username, 'anggrakrishna000');
    expect(session.needsProfileSetup, isTrue);

    // Menyimpan username otomatis apa adanya tetap menandai langkah selesai.
    await session.completeProfile(
      displayName: 'Anggra',
      username: 'anggrakrishna000',
    );
    expect(session.needsProfileSetup, isFalse);
    expect((await Session.load(api: api)).needsProfileSetup, isFalse);

    // Akun yang sudah memilih username (changed_at terisi) tidak ditanya,
    // walau di browser yang belum pernah melihatnya.
    SharedPreferences.setMockInitialValues({});
    final fresh = Session(await SharedPreferences.getInstance(), api: api);
    username = 'anggra.k';
    changedAt = DateTime.now().toUtc().toIso8601String();
    await fresh.signInWithCode('code-auto');
    expect(fresh.needsProfileSetup, isFalse);
  });

  test('isNewlyCreatedUser distinguishes fresh signups from returning logins', () {
    final now = DateTime.utc(2026, 11, 24, 8, 0, 0);
    expect(
      isNewlyCreatedUser(
        User(
          id: 'u1',
          email: 'a@b.c',
          displayName: 'A',
          createdAt: now,
          updatedAt: now.add(const Duration(seconds: 1)),
        ),
        now: now,
      ),
      isTrue,
    );
    expect(
      isNewlyCreatedUser(User(id: 'u2', email: 'a@b.c', displayName: 'A'), now: now),
      isFalse,
    );
    expect(
      isNewlyCreatedUser(
        User(
          id: 'u3',
          email: 'a@b.c',
          displayName: 'A',
          createdAt: now.subtract(const Duration(minutes: 15)),
          updatedAt: now.subtract(const Duration(minutes: 15)),
        ),
        now: now,
      ),
      isFalse,
    );
    expect(
      isNewlyCreatedUser(
        User(
          id: 'u4',
          email: 'a@b.c',
          displayName: 'A',
          createdAt: now.subtract(const Duration(minutes: 2)),
          updatedAt: now,
        ),
        now: now,
      ),
      isFalse,
    );
  });

  test('resolveWorkspaceOwnerId and nextWorkspaceOwner distinguish Owner from Koordinator', () {
    final w = Workspace(
      id: 'ws-1',
      name: 'Kelompok',
      createdBy: 'u1',
      myRole: 'owner',
    );
    final t0 = DateTime.utc(2026, 11, 1, 8, 0);
    final u1 = Member(
      userId: 'u1',
      displayName: 'Creator',
      email: 'u1@x.id',
      role: 'owner',
      joinedAt: t0,
    );
    final u2 = Member(
      userId: 'u2',
      displayName: 'Kedua',
      email: 'u2@x.id',
      role: 'member',
      joinedAt: t0.add(const Duration(minutes: 5)),
    );
    final u3 = Member(
      userId: 'u3',
      displayName: 'Ketiga',
      email: 'u3@x.id',
      role: 'owner',
      joinedAt: t0.add(const Duration(minutes: 10)),
    );
    final members = [u1, u2, u3];

    final ownerId = resolveWorkspaceOwnerId(w, members);
    expect(ownerId, 'u1');
    expect(workspaceRoleLabel(u1, ownerId), 'Owner');
    expect(workspaceRoleLabel(u2, ownerId), 'Member');
    expect(workspaceRoleLabel(u3, ownerId), 'Coordinator');

    final second = nextWorkspaceOwner('u1', members);
    expect(second?.userId, 'u2');

    // Simulasikan u2 dipromosikan ke owner di backend lalu u1 keluar.
    final u2Promoted = Member(
      userId: 'u2',
      displayName: 'Kedua',
      email: 'u2@x.id',
      role: 'owner',
      joinedAt: t0.add(const Duration(minutes: 5)),
    );
    final remaining = [u3, u2Promoted];
    final nextOwner = resolveWorkspaceOwnerId(w, remaining);
    expect(nextOwner, 'u2');
    expect(workspaceRoleLabel(u2Promoted, nextOwner), 'Owner');
    expect(workspaceRoleLabel(u3, nextOwner), 'Coordinator');
    expect(nextWorkspaceOwner('u2', [u2Promoted]), isNull);
  });

  test('parseVoicePeersJson parses local, remote, and fallback names', () {
    final peers = parseVoicePeersJson(
      jsonEncode([
        {'id': 'u1', 'name': 'Anggra', 'muted': false, 'speaking': true},
        {'id': 'u2', 'name': '', 'muted': true, 'speaking': false},
      ]),
    );
    expect(peers.length, 2);
    expect(peers[0].id, 'u1');
    expect(peers[0].name, 'Anggra');
    expect(peers[0].muted, isFalse);
    expect(peers[0].speaking, isTrue);
    expect(peers[1].id, 'u2');
    expect(peers[1].name, 'Member');
    expect(peers[1].muted, isTrue);
    expect(peers[1].speaking, isFalse);
  });

  test('canSubmitCheckin allows blocker report without changing progress while blocking loading/busy', () {
    expect(canSubmitCheckin(progress: 0, initial: 0), isFalse);
    expect(canSubmitCheckin(progress: 50, initial: 50), isFalse);
    expect(canSubmitCheckin(progress: 0, initial: 0, hasBlocker: true), isTrue);
    expect(canSubmitCheckin(progress: 50, initial: 50, hasBlocker: true), isTrue);
    expect(
      canSubmitCheckin(
        progress: 0,
        initial: 0,
        hasBlocker: true,
        loading: true,
      ),
      isFalse,
    );
    expect(
      canSubmitCheckin(
        progress: 0,
        initial: 0,
        hasBlocker: true,
        busy: true,
      ),
      isFalse,
    );
    expect(canSubmitCheckin(progress: 50, initial: 25, loading: true), isFalse);
    expect(canSubmitCheckin(progress: 50, initial: 25, busy: true), isFalse);
    expect(canSubmitCheckin(progress: 50, initial: 25), isTrue);
    expect(canSubmitCheckin(progress: 25, initial: 50), isTrue);
  });

  test('HttpApi.createInvite sends expires_in_hours and parses token and expires_at', () async {
    late http.Request captured;
    final expIso = '2026-12-01T08:00:00Z';
    final client = MockClient((req) async {
      captured = req;
      return http.Response(
        jsonEncode({
          'data': {
            'token': 'inv-tok-123',
            'invitation': {
              'id': 'inv-1',
              'expires_at': expIso,
            },
          },
        }),
        201,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = HttpApi(
      token: () => 'acc-1',
      onRefresh: () async => null,
      client: client,
    );
    final created = await api.createInvite('ws-1', hours: 168);

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/workspaces/ws-1/invitations');
    expect(jsonDecode(captured.body), {'expires_in_hours': 168});
    expect(created.token, 'inv-tok-123');
    expect(created.expiresAt?.toUtc(), DateTime.parse(expIso).toUtc());
  });

  test('canDemoteMember and canRemoveOtherMember restrict Koordinator powers to Owner only', () {
    final owner = Member(userId: 'u1', displayName: 'Owner', email: 'o@x.id', role: 'owner');
    final coord1 = Member(userId: 'u2', displayName: 'Koor 1', email: 'k1@x.id', role: 'owner');
    final coord2 = Member(userId: 'u3', displayName: 'Koor 2', email: 'k2@x.id', role: 'owner');
    final member = Member(userId: 'u4', displayName: 'Anggota', email: 'm@x.id', role: 'member');

    // Owner bisa menurunkan/mengeluarkan Koordinator lain dan mengeluarkan Anggota, tapi tidak dirinya sendiri.
    expect(canDemoteMember(actorId: 'u1', ownerId: 'u1', target: coord1), isTrue);
    expect(canDemoteMember(actorId: 'u1', ownerId: 'u1', target: owner), isFalse);
    expect(canDemoteMember(actorId: 'u1', ownerId: 'u1', target: member), isFalse);
    expect(canRemoveOtherMember(actorId: 'u1', ownerId: 'u1', actorIsManager: true, target: coord1), isTrue);
    expect(canRemoveOtherMember(actorId: 'u1', ownerId: 'u1', actorIsManager: true, target: member), isTrue);
    expect(canRemoveOtherMember(actorId: 'u1', ownerId: 'u1', actorIsManager: true, target: owner), isFalse);

    // Koordinator tidak bisa menurunkan atau mengeluarkan Owner maupun Koordinator lain.
    expect(canDemoteMember(actorId: 'u2', ownerId: 'u1', target: coord2), isFalse);
    expect(canDemoteMember(actorId: 'u2', ownerId: 'u1', target: owner), isFalse);
    expect(canRemoveOtherMember(actorId: 'u2', ownerId: 'u1', actorIsManager: true, target: coord2), isFalse);
    expect(canRemoveOtherMember(actorId: 'u2', ownerId: 'u1', actorIsManager: true, target: owner), isFalse);
    expect(canRemoveOtherMember(actorId: 'u2', ownerId: 'u1', actorIsManager: true, target: member), isTrue);

    // Anggota biasa tidak bisa menurunkan atau mengeluarkan siapa pun.
    expect(canDemoteMember(actorId: 'u4', ownerId: 'u1', target: coord1), isFalse);
    expect(canRemoveOtherMember(actorId: 'u4', ownerId: 'u1', actorIsManager: false, target: coord1), isFalse);
  });

  test('voiceLobbySummary formats empty and populated participant summaries', () {
    L10n.lang = 'en';
    addTearDown(() => Prefs.setLanguage('en'));

    expect(voiceLobbySummary(const []), contains('Nobody is in voice yet'));
    expect(
      voiceLobbySummary([VoiceParticipantInfo('u1', 'Bagus')]),
      'Bagus is in voice',
    );
    expect(
      voiceLobbySummary([
        VoiceParticipantInfo('u1', 'Bagus'),
        VoiceParticipantInfo('u2', 'Haryanto'),
      ]),
      'Bagus and Haryanto are in voice',
    );
    expect(
      voiceLobbySummary([
        for (var i = 0; i < 7; i++) VoiceParticipantInfo('u$i', 'User $i'),
      ]),
      'User 0, User 1, and 5 others are in voice',
    );

    Prefs.setLanguage('id');
    expect(
      voiceLobbySummary([
        for (var i = 0; i < 7; i++) VoiceParticipantInfo('u$i', 'User $i'),
      ]),
      'User 0, User 1, dan 5 lainnya sedang di voice',
    );
  });

  test('orderWorkspaces puts pinned workspaces first and preserves custom drag order', () {
    WorkspaceSummary ws(String id, String name) => WorkspaceSummary(
          id: id,
          name: name,
          myRole: 'member',
          memberCount: 2,
          totalTasks: 0,
          completedTasks: 0,
          progress: 0,
          openBlockers: 0,
        );

    final items = [
      ws('w1', 'Alpha'),
      ws('w2', 'Beta'),
      ws('w3', 'Gamma'),
      ws('w4', 'Delta'),
    ];
    final ordered = orderWorkspaces(
      items,
      pinned: {'w3', 'w1'},
      order: ['w4', 'w3', 'w2', 'w1'],
    );
    expect(ordered.map((w) => w.id).toList(), ['w3', 'w1', 'w4', 'w2']);

    final reordered = reorderWorkspaceIds(
      ordered.map((w) => w.id).toList(),
      'w1',
      'w3',
    );
    expect(reordered, ['w1', 'w3', 'w4', 'w2']);

    final afterDrag = orderWorkspaces(
      items,
      pinned: {'w3', 'w1'},
      order: reordered,
    );
    expect(afterDrag.map((w) => w.id).toList(), ['w1', 'w3', 'w4', 'w2']);
  });

  test('Prefs.setDarkMode toggles C.dark and persists across Prefs.load', () async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => Prefs.setDarkMode(false));

    await Prefs.load();
    expect(Prefs.darkMode.value, isFalse);
    expect(C.dark, isFalse);

    Prefs.setDarkMode(true);
    expect(Prefs.darkMode.value, isTrue);
    expect(C.dark, isTrue);

    await Prefs.load();
    expect(Prefs.darkMode.value, isTrue);
    expect(C.dark, isTrue);

    Prefs.setDarkMode(false);
    expect(Prefs.darkMode.value, isFalse);
    expect(C.dark, isFalse);
  });

  test('HttpApi.deleteAccount and Session.deleteAccount handle 200 and 404 properly', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var statusToReturn = 404;
    late http.Request captured;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final client = MockClient((req) async {
      captured = req;
      if (req.url.path == '/api/v1/auth/login') {
        return http.Response(
          jsonEncode({
            'data': {
              'access_token': 'acc-del',
              'refresh_token': 'ref-del',
              'user': {
                'id': 'u-del',
                'email': 'del@coora.id',
                'display_name': 'Delete Test',
                'avatar_url': '',
                'created_at': nowIso,
                'updated_at': nowIso,
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.url.path == '/api/v1/auth/me' && req.method == 'DELETE') {
        if (statusToReturn == 404) {
          return http.Response(
            jsonEncode({
              'error': {'code': 'not_found', 'message': 'Route not found'},
            }),
            404,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'data': null}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('not found', 404);
    });

    late Session session;
    final api = HttpApi(
      token: () => session.accessToken,
      onRefresh: () async => null,
      client: client,
    );
    session = Session(prefs, api: api);
    await session.signIn('deluser', 'secret');
    expect(session.isSignedIn, isTrue);

    // Saat backend belum punya route (404), sesi tidak terhapus paksa.
    await expectLater(
      session.deleteAccount(),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 404)),
    );
    expect(captured.method, 'DELETE');
    expect(captured.url.path, '/api/v1/auth/me');
    expect(captured.headers['Authorization'], 'Bearer acc-del');
    expect(session.isSignedIn, isTrue);

    // Saat backend sukses (200), sesi dibersihkan.
    statusToReturn = 200;
    await session.deleteAccount();
    expect(session.isSignedIn, isFalse);
    expect(session.accessToken, isNull);
  });

  test('Prefs.setLanguage defaults to en, switches L10n strings, and persists across Prefs.load', () async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => Prefs.setLanguage('en'));

    await Prefs.load();
    expect(Prefs.language.value, 'en');
    expect(L10n.isEn, isTrue);
    expect(TaskStatus.inProgress.label, 'In progress');
    expect(tr('Beranda', 'Home'), 'Home');

    Prefs.setLanguage('id');
    expect(Prefs.language.value, 'id');
    expect(L10n.isEn, isFalse);
    expect(TaskStatus.inProgress.label, 'Dikerjakan');
    expect(tr('Beranda', 'Home'), 'Beranda');
    expect(
      voiceLobbySummary([VoiceParticipantInfo('u1', 'Bagus')]),
      'Bagus sedang di voice',
    );

    await Prefs.load();
    expect(Prefs.language.value, 'id');
    expect(L10n.isEn, isFalse);
    expect(TaskStatus.inProgress.label, 'Dikerjakan');

    Prefs.setLanguage('en');
    expect(L10n.isEn, isTrue);
    expect(TaskStatus.inProgress.label, 'In progress');
  });
}
