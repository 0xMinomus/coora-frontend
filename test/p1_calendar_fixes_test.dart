@TestOn('browser')
library;

import 'dart:convert';

import 'package:coora/app/scope.dart';
import 'package:coora/app/theme.dart';
import 'package:coora/core/api.dart';
import 'package:coora/core/i18n.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/page_cache.dart';
import 'package:coora/core/realtime.dart';
import 'package:coora/core/session.dart';
import 'package:coora/features/calendar/calendar_page.dart';
import 'package:coora/features/files/files_keepalive.dart';
import 'package:coora/features/voice/voice_controller.dart';
import 'package:coora/features/voice/voice_presence.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRealtime extends Realtime {
  _FakeRealtime(super.session);

  @override
  Stream<RealtimeEvent> watch(String workspaceId) => const Stream.empty();
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<AppScope> _buildScope({
  required List<Map<String, dynamic>> ws1Schedules,
  List<Map<String, dynamic>> ws2Schedules = const [],
  List<Map<String, dynamic>> availabilities = const [],
  List<Map<String, dynamic>>? homeWorkspaces,
  bool handleScheduleMutations = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  pageCache.clear();
  final prefs = await SharedPreferences.getInstance();
  final mutableWs1 = List<Map<String, dynamic>>.from(ws1Schedules);
  var nextId = 100;

  final client = MockClient((req) async {
    final path = req.url.path;
    final method = req.method;

    if (path == '/api/v1/home') {
      return http.Response(
        jsonEncode({
          'data': {
            'onboarding': {
              'has_workspace': true,
              'has_invited_member': false,
              'google_connected': false,
              'has_task': false,
            },
            'workspaces':
                homeWorkspaces ??
                [
                  {
                    'id': 'ws-1',
                    'name': 'TI-2B Capstone',
                    'role': 'owner',
                    'member_count': 1,
                    'open_tasks': 0,
                  },
                ],
            'my_tasks': const [],
            'upcoming_schedules': const [],
            'active_voice_sessions': const [],
            'needs_attention': const [],
            'unread_notifications': 0,
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path == '/api/v1/workspaces/ws-1') {
      return http.Response(
        jsonEncode({
          'data': {
            'id': 'ws-1',
            'name': 'TI-2B Capstone',
            'description': 'Final sprint',
            'created_by': 'u-1',
            'my_role': 'owner',
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path == '/api/v1/workspaces/ws-1/members') {
      return http.Response(
        jsonEncode({
          'data': [
            {
              'user_id': 'u-1',
              'display_name': 'Andika',
              'email': 'andika@coora.id',
              'role': 'owner',
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path == '/api/v1/workspaces/ws-1/schedules' && method == 'GET') {
      return http.Response(
        jsonEncode({'data': mutableWs1}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (handleScheduleMutations &&
        path == '/api/v1/workspaces/ws-1/schedules' &&
        method == 'POST') {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final created = {
        'id': 'sched-${nextId++}',
        'workspace_id': 'ws-1',
        'title': body['title'],
        'description': body['description'] ?? '[color:biru]',
        'starts_at': body['starts_at'],
        'ends_at': body['ends_at'],
        'location_or_link': body['location_or_link'] ?? '',
      };
      mutableWs1.add(created);
      return http.Response(
        jsonEncode({'data': created}),
        201,
        headers: {'content-type': 'application/json'},
      );
    }

    if (handleScheduleMutations &&
        path.startsWith('/api/v1/workspaces/ws-1/schedules/') &&
        method == 'DELETE') {
      final id = path.split('/').last;
      mutableWs1.removeWhere((s) => s['id'] == id);
      return http.Response(
        jsonEncode({'data': {}}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path == '/api/v1/workspaces/ws-2/schedules' && method == 'GET') {
      return http.Response(
        jsonEncode({'data': ws2Schedules}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path == '/api/v1/workspaces/ws-1/tasks') {
      return http.Response(
        jsonEncode({'data': const []}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path == '/api/v1/workspaces/ws-1/availabilities') {
      return http.Response(
        jsonEncode({'data': availabilities}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path == '/api/v1/workspaces/ws-1/presence') {
      return http.Response(
        jsonEncode({
          'data': {
            'online_user_ids': ['u-1'],
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    return http.Response(
      jsonEncode({'data': {}}),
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
  final home = HomeStore(session);
  final realtime = _FakeRealtime(session);
  final voice = VoiceController(session);
  final voicePresence = VoicePresenceStore(session);
  final onlinePresence = OnlinePresenceStore(session);
  final mentions = MentionNotificationStore(session);
  final fileWorkspaces = KeepAliveWorkspaceStore();
  return AppScope(
    session: session,
    home: home,
    realtime: realtime,
    voice: voice,
    voicePresence: voicePresence,
    onlinePresence: onlinePresence,
    mentions: mentions,
    fileWorkspaces: fileWorkspaces,
    child: const SizedBox.shrink(),
  );
}

Widget _wrapScope(AppScope scope, Widget child) => AppScope(
  session: scope.session,
  home: scope.home,
  realtime: scope.realtime,
  voice: scope.voice,
  voicePresence: scope.voicePresence,
  onlinePresence: scope.onlinePresence,
  mentions: scope.mentions,
  fileWorkspaces: scope.fileWorkspaces,
  child: MaterialApp(
    theme: buildTheme(),
    home: Scaffold(body: child),
  ),
);

void _disposeScope(AppScope scope) {
  scope.home.dispose();
  scope.voice.dispose();
  scope.voicePresence.dispose();
  scope.onlinePresence.dispose();
  scope.mentions.dispose();
  scope.realtime.closeAll();
}

void main() {
  testWidgets(
    'CAL-01: Availability tab renders exactly one Add slot button in both empty and populated states',
    (tester) async {
      L10n.lang = 'en';
      _setViewport(tester, const Size(390, 844));

      // Empty availability state.
      final emptyScope = await _buildScope(
        ws1Schedules: const [],
        availabilities: const [],
      );
      addTearDown(() => _disposeScope(emptyScope));

      await tester.pumpWidget(
        _wrapScope(
          emptyScope,
          const CalendarPage(key: ValueKey('empty'), id: 'ws-1'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Availability'));
      await tester.pumpAndSettle();

      expect(find.text('Add slot'), findsOneWidget);
      expect(find.text('Add first slot'), findsNothing);
      expect(find.text('No availability slots yet'), findsOneWidget);

      // Populated availability state.
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day + 1, 10, 0);
      final end = DateTime(now.year, now.month, now.day + 1, 12, 0);
      final populatedScope = await _buildScope(
        ws1Schedules: const [],
        availabilities: [
          {
            'id': 'av-1',
            'workspace_id': 'ws-1',
            'user_id': 'u-1',
            'user_name': 'Andika',
            'slot_start': start.toIso8601String(),
            'slot_end': end.toIso8601String(),
            'status': 'available',
          },
        ],
      );
      addTearDown(() => _disposeScope(populatedScope));

      await tester.pumpWidget(
        _wrapScope(
          populatedScope,
          const CalendarPage(key: ValueKey('populated'), id: 'ws-1'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Availability'));
      await tester.pumpAndSettle();

      expect(find.text('Add slot'), findsOneWidget);
      expect(find.text('Suggested agreed times'), findsOneWidget);
    },
  );

  testWidgets(
    'LAY-07: Schedule dialog on compact 390x620 viewport scrolls cleanly and Save schedule button is reachable without overflow',
    (tester) async {
      L10n.lang = 'en';
      _setViewport(tester, const Size(390, 620));

      final now = DateTime.now();
      final tomorrow10 = DateTime(now.year, now.month, now.day + 1, 10, 0);
      final tomorrow12 = DateTime(now.year, now.month, now.day + 1, 12, 0);

      final scope = await _buildScope(
        ws1Schedules: const [],
        handleScheduleMutations: true,
      );
      addTearDown(() => _disposeScope(scope));

      await tester.pumpWidget(
        _wrapScope(
          scope,
          Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () {
                  showScheduleDialog(
                    context,
                    workspaceId: 'ws-1',
                    at: tomorrow10,
                    endAt: tomorrow12,
                    availabilities: [
                      Availability(
                        id: 'av-1',
                        workspaceId: 'ws-1',
                        userId: 'u-1',
                        userName: 'Andika',
                        slotStart: tomorrow10,
                        slotEnd: tomorrow12,
                        status: 'available',
                      ),
                    ],
                  );
                },
                child: const Text('Open form'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();

      // Expand optional "Other" location field to test worst-case vertical height.
      await tester.tap(find.text('Other'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).first,
        'Compact Viewport Sync',
      );

      final saveBtn = find.text('Save schedule');

      expect(saveBtn, findsOneWidget);
      final rect = tester.getRect(saveBtn);
      expect(rect.bottom, lessThanOrEqualTo(620));
      expect(rect.right, lessThanOrEqualTo(390));

      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.text('New schedule'), findsNothing);
    },
  );

  testWidgets(
    'CAL-02: CalendarPage and MyCalendarPage publish exact upcoming schedule counts to page_cache',
    (tester) async {
      L10n.lang = 'en';
      _setViewport(tester, const Size(1100, 800));

      final now = DateTime.now();
      final pastStart = now.subtract(const Duration(hours: 3));
      final pastEnd = now.subtract(const Duration(hours: 2));
      final future1Start = now.add(const Duration(hours: 2));
      final future1End = now.add(const Duration(hours: 3));
      final future2Start = now.add(const Duration(hours: 4));
      final future2End = now.add(const Duration(hours: 5));

      final scope = await _buildScope(
        homeWorkspaces: [
          {
            'id': 'ws-1',
            'name': 'TI-2B Capstone',
            'role': 'owner',
            'member_count': 1,
            'open_tasks': 0,
          },
          {
            'id': 'ws-2',
            'name': 'AI Research',
            'role': 'owner',
            'member_count': 1,
            'open_tasks': 0,
          },
        ],
        ws1Schedules: [
          {
            'id': 's-past',
            'workspace_id': 'ws-1',
            'title': 'Past Standup',
            'description': '[color:biru]',
            'starts_at': pastStart.toIso8601String(),
            'ends_at': pastEnd.toIso8601String(),
            'location_or_link': '',
          },
          {
            'id': 's-up-1',
            'workspace_id': 'ws-1',
            'title': 'Sprint Sync',
            'description': '[color:biru]',
            'starts_at': future1Start.toIso8601String(),
            'ends_at': future1End.toIso8601String(),
            'location_or_link': '',
          },
          {
            'id': 's-up-2',
            'workspace_id': 'ws-1',
            'title': 'Design Review',
            'description': '[color:hijau]',
            'starts_at': future2Start.toIso8601String(),
            'ends_at': future2End.toIso8601String(),
            'location_or_link': '',
          },
        ],
        ws2Schedules: [
          {
            'id': 's-ws2-past',
            'workspace_id': 'ws-2',
            'title': 'Old Lab',
            'description': '[color:abu]',
            'starts_at': pastStart.toIso8601String(),
            'ends_at': pastEnd.toIso8601String(),
            'location_or_link': '',
          },
          {
            'id': 's-ws2-up',
            'workspace_id': 'ws-2',
            'title': 'Paper Discussion',
            'description': '[color:ungu]',
            'starts_at': future1Start.toIso8601String(),
            'ends_at': future1End.toIso8601String(),
            'location_or_link': '',
          },
        ],
        handleScheduleMutations: true,
      );
      addTearDown(() => _disposeScope(scope));

      // 1. CalendarPage load publishes exact upcoming count for ws-1.
      await tester.pumpWidget(_wrapScope(scope, const CalendarPage(id: 'ws-1')));
      await tester.pumpAndSettle();

      expect(actualScheduleCount('ws-1'), 2);

      // 2. Creating an upcoming schedule updates count to 3.
      await tester.tap(find.text('New schedule'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Extra Sync',
      );
      await tester.tap(find.text('Save schedule'));
      await tester.pumpAndSettle();

      expect(actualScheduleCount('ws-1'), 3);

      // 3. Deleting an upcoming schedule updates count back to 2.
      await tester.tap(find.text('Design Review'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete schedule'));
      await tester.pumpAndSettle();

      expect(actualScheduleCount('ws-1'), 2);

      // 4. MyCalendarPage publishes aggregate upcoming count to '__all__'.
      await tester.pumpWidget(_wrapScope(scope, const MyCalendarPage()));
      await tester.pumpAndSettle();

      expect(actualScheduleCount('__all__'), 3);
    },
  );
}
