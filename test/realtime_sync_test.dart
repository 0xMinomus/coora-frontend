import 'dart:async';
import 'dart:convert';

import 'package:coora/core/api.dart';
import 'package:coora/core/home_store.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/page_cache.dart';
import 'package:coora/core/session.dart';
import 'package:coora/features/voice/voice_presence.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _homePayload({
  required String workspaceName,
  int unread = 0,
}) => {
  'data': {
    'onboarding': {
      'has_workspace': true,
      'has_invited_member': true,
      'google_connected': true,
      'has_task': true,
    },
    'workspaces': [
      {
        'id': 'ws-1',
        'name': workspaceName,
        'my_role': 'owner',
        'member_count': 2,
        'total_tasks': 1,
        'completed_tasks': 0,
        'progress_percent': 0,
        'open_blockers': 0,
        'active_voice_count': 0,
      },
    ],
    'my_tasks': const [],
    'upcoming_schedules': const [],
    'active_voice_sessions': const [],
    'needs_attention': const [],
    'unread_notifications': unread,
  },
};

void main() {
  testWidgets(
    'VoiceAvatarStack renders 0, 1, 2, 3 (+1), and 5 (+3) participants cleanly',
    (tester) async {
      Widget wrap(List<VoiceParticipantInfo> people) => MaterialApp(
        home: Scaffold(
          body: Center(child: VoiceAvatarStack(participants: people)),
        ),
      );

      await tester.pumpWidget(wrap(const []));
      expect(find.byType(Avatar), findsNothing);
      expect(find.textContaining('+'), findsNothing);

      await tester.pumpWidget(wrap([VoiceParticipantInfo('u1', 'Anggra')]));
      expect(find.byType(Avatar), findsOneWidget);
      expect(find.textContaining('+'), findsNothing);

      await tester.pumpWidget(
        wrap([
          VoiceParticipantInfo('u1', 'Anggra'),
          VoiceParticipantInfo('u2', 'Bagus'),
        ]),
      );
      expect(find.byType(Avatar), findsNWidgets(2));
      expect(find.textContaining('+'), findsNothing);

      await tester.pumpWidget(
        wrap([
          VoiceParticipantInfo('u1', 'Anggra'),
          VoiceParticipantInfo('u2', 'Bagus'),
          VoiceParticipantInfo('u3', 'Citra'),
        ]),
      );
      expect(find.byType(Avatar), findsNWidgets(2));
      expect(find.text('+1'), findsOneWidget);

      await tester.pumpWidget(
        wrap([
          for (var i = 1; i <= 5; i++) VoiceParticipantInfo('u$i', 'User $i'),
        ]),
      );
      expect(find.byType(Avatar), findsNWidgets(2));
      expect(find.text('+3'), findsOneWidget);
    },
  );

  test(
    'VoicePresenceStore handles WS events, live peers precedence, and self-ghost cleanup',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final leaveCalls = <String>[];
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/workspaces/ws-1/voice/active') {
          return http.Response(
            jsonEncode({
              'data': {
                'configured': true,
                'participants': [
                  {'user_id': 'u-me', 'display_name': 'Anggra'},
                  {'user_id': 'u-2', 'display_name': 'Bagus'},
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/api/v1/workspaces/ws-1/voice/leave' &&
            req.method == 'POST') {
          leaveCalls.add(req.url.path);
          return http.Response(
            jsonEncode({'data': {'left': true}}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"data":{}}', 200);
      });

      final api = HttpApi(
        token: () => 'tok-1',
        onRefresh: () async => null,
        client: client,
      );
      final session = Session(prefs, api: api)
        ..user = User(id: 'u-me', email: 'a@x.test', displayName: 'Anggra');

      String? activeCallWs;
      List<VoicePeer> livePeers = const [];
      final store = VoicePresenceStore(
        session,
        activeCallWorkspaceId: () => activeCallWs,
        activeCallPeers: () => livePeers,
      );
      addTearDown(store.dispose);

      // Not in call locally, yet server still lists u-me -> auto-cleans self-ghost.
      final fetched = await store.fetch('ws-1');
      expect(leaveCalls, ['/api/v1/workspaces/ws-1/voice/leave']);
      expect(fetched.participants.map((p) => p.userId).toList(), ['u-2']);
      expect(
        store.participantsOf('ws-1').map((p) => p.userId).toList(),
        ['u-2'],
      );

      // WS participant_joined / participant_left / session_ended update immediately.
      expect(
        store.applyRealtimePayload('ws-1', 'voice.participant_joined', {
          'participants': [
            {'user_id': 'u-2', 'display_name': 'Bagus'},
            {'user_id': 'u-3', 'display_name': 'Citra'},
          ],
        }),
        isTrue,
      );
      expect(store.participantsOf('ws-1').length, 2);

      // Live active call peers override cached status.
      activeCallWs = 'ws-1';
      livePeers = [
        VoicePeer('u-me', 'Anggra Live'),
        VoicePeer('u-2', 'Bagus Live'),
        VoicePeer('u-4', 'Dina Live'),
      ];
      expect(store.participantsOf('ws-1').length, 3);
      expect(store.participantsOf('ws-1').first.displayName, 'Anggra Live');

      // Ending local call falls back to WS / cached state, and session_ended clears it.
      activeCallWs = null;
      livePeers = const [];
      expect(
        store.applyRealtimePayload('ws-1', 'voice.session_ended', {
          'workspace_id': 'ws-1',
        }),
        isTrue,
      );
      expect(store.participantsOf('ws-1'), isEmpty);
    },
  );

  test(
    'HomeStore guards out-of-order refreshes, updates unread optimistically, and tracks unseen calendar counts',
    () async {
      SharedPreferences.setMockInitialValues({});
      pageCache.clear();
      final prefs = await SharedPreferences.getInstance();
      final c1 = Completer<http.Response>();
      final c2 = Completer<http.Response>();
      var callCount = 0;

      final client = MockClient((req) {
        callCount++;
        return callCount == 1 ? c1.future : c2.future;
      });
      final api = HttpApi(
        token: () => 'tok-1',
        onRefresh: () async => null,
        client: client,
      );
      final session = Session(prefs, api: api);
      final store = HomeStore(session);
      addTearDown(store.dispose);

      final f1 = store.refresh();
      final f2 = store.refresh();

      // Newer request #2 resolves first with Newer Name + 3 unread notifications.
      c2.complete(
        http.Response(
          jsonEncode(_homePayload(workspaceName: 'Workspace Baru', unread: 3)),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      await f2;
      expect(store.data!.workspaces.first.name, 'Workspace Baru');
      expect((pageCache['home'] as HomeData).workspaces.first.name, 'Workspace Baru');

      // Older request #1 resolves late and must NOT overwrite newer data.
      c1.complete(
        http.Response(
          jsonEncode(_homePayload(workspaceName: 'Workspace Lama', unread: 9)),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      await f1;
      expect(store.data!.workspaces.first.name, 'Workspace Baru');
      expect(store.data!.unread, 3);

      // Optimistic notification read decrements and clears immediately.
      store.markNotificationReadLocal();
      expect(store.data!.unread, 2);
      store.markAllNotificationsReadLocal();
      expect(store.data!.unread, 0);

      // Unseen calendar count clears once seen and reappears when count grows or next day starts.
      final day1 = DateTime(2026, 11, 24, 10, 0);
      final day2 = DateTime(2026, 11, 25, 9, 0);
      expect(store.unseenTodayCount(2, now: day1), 2);
      store.markCalendarSeen(count: 2, now: day1);
      expect(store.unseenTodayCount(2, now: day1), 0);
      expect(store.unseenTodayCount(3, now: day1), 3);

      // Workspace-specific tracking stays independent.
      expect(store.unseenTodayCount(1, workspaceId: 'ws-1', now: day1), 1);
      store.markCalendarSeen(workspaceId: 'ws-1', count: 1, now: day1);
      expect(store.unseenTodayCount(1, workspaceId: 'ws-1', now: day1), 0);

      // Next day resets seen counts.
      expect(store.unseenTodayCount(2, now: day2), 2);
    },
  );

  test(
    'HttpApi GET requests include cache-busting _ts query without non-CORS headers and voiceEnd posts /voice/end',
    () async {
      final captured = <http.Request>[];
      final client = MockClient((req) async {
        captured.add(req);
        if (req.url.path == '/api/v1/home') {
          return http.Response(
            jsonEncode(_homePayload(workspaceName: 'Kelompok A')),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/api/v1/workspaces/ws-1/voice/active') {
          return http.Response(
            jsonEncode({'data': {'configured': true, 'participants': []}}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"data":{"ended":true}}', 200);
      });

      final api = HttpApi(
        token: () => 'tok-1',
        onRefresh: () async => null,
        client: client,
      );

      await api.home();
      await api.voiceStatus('ws-1');
      await api.voiceEnd('ws-1');

      expect(captured, hasLength(3));
      expect(captured[0].method, 'GET');
      expect(captured[0].url.queryParameters['_ts'], isNotEmpty);
      expect(captured[0].headers.containsKey('Cache-Control'), isFalse);
      expect(captured[0].headers.containsKey('Pragma'), isFalse);

      expect(captured[1].method, 'GET');
      expect(captured[1].url.queryParameters['_ts'], isNotEmpty);
      expect(captured[1].headers.containsKey('Cache-Control'), isFalse);

      expect(captured[2].method, 'POST');
      expect(captured[2].url.path, '/api/v1/workspaces/ws-1/voice/end');
      expect(captured[2].url.queryParameters.containsKey('_ts'), isFalse);
    },
  );

  test(
    'invalidateWorkspaceCache clears overview, board, and calendar, and conditionally frame',
    () {
      pageCache.clear();
      pageCache['overview-v2-ws1'] = 'o1';
      pageCache['board-ws1'] = 'b1';
      pageCache['my-calendar-v2'] = 'c1';
      pageCache['frame-ws1'] = 'f1';
      pageCache['overview-v2-ws2'] = 'o2';

      invalidateWorkspaceCache('ws1');
      expect(pageCache.containsKey('overview-v2-ws1'), isFalse);
      expect(pageCache.containsKey('board-ws1'), isFalse);
      expect(pageCache.containsKey('my-calendar-v2'), isFalse);
      expect(pageCache['frame-ws1'], 'f1');
      expect(pageCache['overview-v2-ws2'], 'o2');

      pageCache['my-calendar-v2'] = 'c1';
      invalidateWorkspaceCache('ws1', includeFrame: true);
      expect(pageCache.containsKey('frame-ws1'), isFalse);
      expect(pageCache.containsKey('my-calendar-v2'), isFalse);
      expect(pageCache['overview-v2-ws2'], 'o2');
    },
  );

  testWidgets(
    'Loader ignores stale out-of-order responses and keeps fresh data in widget and pageCache',
    (tester) async {
      pageCache.clear();
      pageCache['test-loader'] = 'Cached';
      final c1 = Completer<String>();
      final c2 = Completer<String>();
      var calls = 0;
      late VoidCallback triggerReload;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Loader<String>(
              key: const ValueKey('loader-race'),
              cacheKey: 'test-loader',
              load: () {
                calls++;
                return calls == 1 ? c1.future : c2.future;
              },
              builder: (context, value, reload) {
                triggerReload = reload;
                return Text(value);
              },
            ),
          ),
        ),
      );

      expect(find.text('Cached'), findsOneWidget);
      expect(calls, 1);

      // Start a newer reload before the first request completes.
      triggerReload();
      await tester.pump();
      expect(calls, 2);

      // Newer response resolves first.
      c2.complete('Baru');
      await tester.pumpAndSettle();
      expect(find.text('Baru'), findsOneWidget);
      expect(pageCache['test-loader'], 'Baru');

      // Stale first response arrives late and must NOT overwrite fresh data.
      c1.complete('Lama');
      await tester.pumpAndSettle();
      expect(find.text('Baru'), findsOneWidget);
      expect(pageCache['test-loader'], 'Baru');
    },
  );

  test(
    'VoicePresenceStore.fetchIfStale skips within maxAge, refetches when stale, and tracks workspaces',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var fetchCount = 0;
      final client = MockClient((req) async {
        fetchCount++;
        return http.Response(
          jsonEncode({
            'data': {
              'configured': true,
              'participants': [
                {'user_id': 'u-2', 'display_name': 'Bagus #$fetchCount'},
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = HttpApi(
        token: () => 'tok-1',
        onRefresh: () async => null,
        client: client,
      );
      final session = Session(prefs, api: api);
      final store = VoicePresenceStore(session);
      addTearDown(store.dispose);

      await store.fetchIfStale('ws-1', maxAge: const Duration(seconds: 5));
      expect(fetchCount, 1);
      expect(store.trackedWorkspaceIds, ['ws-1']);
      expect(store.participantsOf('ws-1').first.displayName, 'Bagus #1');

      // Within maxAge -> skipped cleanly.
      await store.fetchIfStale('ws-1', maxAge: const Duration(minutes: 5));
      expect(fetchCount, 1);

      // Past maxAge -> refetched cleanly.
      await store.fetchIfStale(
        'ws-1',
        maxAge: const Duration(seconds: 5),
        now: DateTime.now().add(const Duration(seconds: 10)),
      );
      expect(fetchCount, 2);
      expect(store.participantsOf('ws-1').first.displayName, 'Bagus #2');

      store.clear();
      expect(store.trackedWorkspaceIds, isEmpty);
    },
  );
}
