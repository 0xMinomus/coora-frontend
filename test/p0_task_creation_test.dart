@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';

import 'package:coora/app/scope.dart';
import 'package:coora/app/theme.dart';
import 'package:coora/core/api.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/page_cache.dart';
import 'package:coora/core/realtime.dart';
import 'package:coora/core/session.dart';
import 'package:coora/features/files/files_keepalive.dart';
import 'package:coora/features/voice/voice_controller.dart';
import 'package:coora/features/voice/voice_presence.dart';
import 'package:coora/features/workspace/board_page.dart';
import 'package:coora/features/workspace/task_panel.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRealtime extends Realtime {
  _FakeRealtime(super.session);

  final _controllers = <String, StreamController<RealtimeEvent>>{};

  @override
  Stream<RealtimeEvent> watch(String workspaceId) => _controllers
      .putIfAbsent(workspaceId, () => StreamController<RealtimeEvent>.broadcast())
      .stream;

  void emit(String workspaceId, RealtimeEvent event) {
    _controllers[workspaceId]?.add(event);
  }

  @override
  void closeAll() {
    for (final c in _controllers.values) {
      c.close();
    }
    _controllers.clear();
  }
}

class _Harness {
  _Harness({
    required this.session,
    required this.home,
    required this.realtime,
    required this.voice,
    required this.voicePresence,
    required this.onlinePresence,
    required this.mentions,
    required this.fileWorkspaces,
  });

  final Session session;
  final HomeStore home;
  final _FakeRealtime realtime;
  final VoiceController voice;
  final VoicePresenceStore voicePresence;
  final OnlinePresenceStore onlinePresence;
  final MentionNotificationStore mentions;
  final KeepAliveWorkspaceStore fileWorkspaces;

  void dispose() {
    realtime.closeAll();
    fileWorkspaces.dispose();
    home.dispose();
    mentions.dispose();
    onlinePresence.dispose();
    voicePresence.dispose();
    voice.dispose();
  }
}

Future<_Harness> _createHarness(
  Future<http.Response> Function(http.Request) handler,
) async {
  SharedPreferences.setMockInitialValues({});
  pageCache.clear();
  L10n.lang = 'en';
  C.dark = false;
  final prefs = await SharedPreferences.getInstance();
  late Session session;
  final api = HttpApi(
    token: () => session.accessToken,
    onRefresh: () async => null,
    client: MockClient(handler),
  );
  session = Session(prefs, api: api)
    ..user = User(id: 'u-me', email: 'me@coora.id', displayName: 'Andika');

  final home = HomeStore(session);
  final realtime = _FakeRealtime(session);
  final voice = VoiceController(session);
  final voicePresence = VoicePresenceStore(session);
  final onlinePresence = OnlinePresenceStore(session);
  final mentions = MentionNotificationStore(session);
  final fileWorkspaces = KeepAliveWorkspaceStore();
  return _Harness(
    session: session,
    home: home,
    realtime: realtime,
    voice: voice,
    voicePresence: voicePresence,
    onlinePresence: onlinePresence,
    mentions: mentions,
    fileWorkspaces: fileWorkspaces,
  );
}

Widget _wrapWithScope(_Harness h, Widget child, {bool useRouter = false}) {
  Widget app;
  if (useRouter) {
    final router = GoRouter(
      initialLocation: '/w/ws-1/tasks',
      routes: [
        ShellRoute(
          builder: (_, _, shellChild) => Scaffold(body: shellChild),
          routes: [
            GoRoute(
              path: '/w/:id/tasks',
              builder: (_, state) => child,
            ),
          ],
        ),
      ],
    );
    app = MaterialApp.router(theme: buildTheme(), routerConfig: router);
  } else {
    app = MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: child),
    );
  }
  return AppScope(
    session: h.session,
    home: h.home,
    realtime: h.realtime,
    voice: h.voice,
    voicePresence: h.voicePresence,
    onlinePresence: h.onlinePresence,
    mentions: h.mentions,
    fileWorkspaces: h.fileWorkspaces,
    child: app,
  );
}

http.Response _json(Object body, {int status = 200}) => http.Response(
  jsonEncode({'data': body}),
  status,
  headers: {'content-type': 'application/json'},
);

void _setDesktopViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets(
    'creating unassigned task under My tasks switches to All, renders card, shows toast, and survives pending _progress',
    (tester) async {
      _setDesktopViewport(tester);
      final checkinsGate = Completer<void>();
      final tasks = <Map<String, dynamic>>[
        {
          'id': 't-1',
          'workspace_id': 'ws-1',
          'title': 'Existing Mine Task',
          'description': '',
          'status': 'not_started',
          'priority': 'medium',
          'position': 0,
          'assignee_id': 'u-me',
          'version': 1,
        },
      ];

      late final _Harness h;
      h = await _createHarness((req) async {
        final p = req.url.path;
        if (p == '/api/v1/workspaces/ws-1' && req.method == 'GET') {
          return _json({
            'id': 'ws-1',
            'name': 'Kelompok A',
            'description': '',
            'created_by': 'u-me',
            'my_role': 'owner',
          });
        }
        if (p == '/api/v1/workspaces/ws-1/members') {
          return _json([
            {
              'user_id': 'u-me',
              'display_name': 'Andika',
              'email': 'me@coora.id',
              'role': 'owner',
            },
          ]);
        }
        if (p == '/api/v1/workspaces/ws-1/tasks' && req.method == 'GET') {
          return _json(tasks);
        }
        if (p == '/api/v1/workspaces/ws-1/checkins/blockers') {
          return _json(const []);
        }
        if (p.endsWith('/checkins')) {
          await checkinsGate.future;
          return _json(const []);
        }
        if (p == '/api/v1/workspaces/ws-1/tasks' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final created = {
            'id': 't-new',
            'workspace_id': 'ws-1',
            'title': body['title'],
            'description': body['description'] ?? '',
            'status': body['status'] ?? 'not_started',
            'priority': 'medium',
            'position': 1,
            'assignee_id': body['assignee_id'],
            'version': 1,
          };
          tasks.add(created);
          return _json(created, status: 201);
        }
        if (p == '/api/v1/home') {
          return _json({
            'onboarding': {
              'has_workspace': true,
              'has_invited_member': false,
              'google_connected': false,
              'has_task': true,
            },
            'workspaces': const [],
            'my_tasks': const [],
            'upcoming_schedules': const [],
            'active_voice_sessions': const [],
            'needs_attention': const [],
            'unread_notifications': 0,
          });
        }
        return _json({});
      });
      addTearDown(h.dispose);

      await tester.pumpWidget(_wrapWithScope(h, const BoardPage(id: 'ws-1')));
      await tester.pump();
      await tester.pump();

      expect(find.text('Existing Mine Task'), findsOneWidget);
      // _loadProgress is still awaiting checkinsGate so _progress is not finished yet.
      expect(checkinsGate.isCompleted, isFalse);

      // Switch to My tasks filter.
      await tester.tap(find.text('My tasks'));
      await tester.pump();

      // Open New task dialog.
      await tester.tap(find.text('New task'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Draft ERD');
      await tester.pump();

      await tester.tap(find.text('Create task'));
      await tester.pumpAndSettle();

      // Unassigned task should switch filter to All, render immediately, and show feedback toast.
      expect(find.text('Draft ERD'), findsOneWidget);
      expect(
        find.text('Task created · Showing All tasks.'),
        findsOneWidget,
      );

      checkinsGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Draft ERD'), findsOneWidget);
    },
  );

  testWidgets(
    'pressing Enter submits task form once, prevents double-pop and ShellRoute blank screen',
    (tester) async {
      _setDesktopViewport(tester);
      final createGate = Completer<void>();
      var createCalls = 0;
      final tasks = <Map<String, dynamic>>[];

      late final _Harness h;
      h = await _createHarness((req) async {
        final p = req.url.path;
        if (p == '/api/v1/workspaces/ws-1' && req.method == 'GET') {
          return _json({
            'id': 'ws-1',
            'name': 'Kelompok A',
            'description': '',
            'created_by': 'u-me',
            'my_role': 'owner',
          });
        }
        if (p == '/api/v1/workspaces/ws-1/members') {
          return _json([
            {
              'user_id': 'u-me',
              'display_name': 'Andika',
              'email': 'me@coora.id',
              'role': 'owner',
            },
          ]);
        }
        if (p == '/api/v1/workspaces/ws-1/tasks' && req.method == 'GET') {
          return _json(tasks);
        }
        if (p == '/api/v1/workspaces/ws-1/checkins/blockers') {
          return _json(const []);
        }
        if (p.endsWith('/checkins')) {
          return _json(const []);
        }
        if (p == '/api/v1/workspaces/ws-1/tasks' && req.method == 'POST') {
          createCalls++;
          await createGate.future;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final created = {
            'id': 't-enter',
            'workspace_id': 'ws-1',
            'title': body['title'],
            'description': body['description'] ?? '',
            'status': body['status'] ?? 'not_started',
            'priority': 'medium',
            'position': 0,
            'assignee_id': body['assignee_id'],
            'version': 1,
          };
          tasks.add(created);
          return _json(created, status: 201);
        }
        return _json({});
      });
      addTearDown(h.dispose);

      await tester.pumpWidget(
        _wrapWithScope(h, const BoardPage(id: 'ws-1'), useRouter: true),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('New task'));
      await tester.pumpAndSettle();

      final titleField = find.byType(TextFormField).first;
      await tester.enterText(titleField, 'Submitted by Enter');
      await tester.pump();

      // Press Enter (TextInputAction.done) once.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(createCalls, 1);
      expect(find.text('Saving...'), findsOneWidget);

      // Attempting second Enter / Esc / barrier pop while busy must not re-submit or pop dialog.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(createCalls, 1);
      expect(find.text('Saving...'), findsOneWidget);

      // Finish network request -> dialog pops cleanly, BoardPage remains mounted (no blank ShellRoute).
      createGate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Saving...'), findsNothing);
      expect(find.byType(BoardPage), findsOneWidget);
      expect(find.text('Submitted by Enter'), findsOneWidget);
    },
  );

  testWidgets(
    'duplicate WS task.created events do not duplicate task card on board',
    (tester) async {
      _setDesktopViewport(tester);
      final tasks = <Map<String, dynamic>>[
        {
          'id': 't-1',
          'workspace_id': 'ws-1',
          'title': 'Initial Task',
          'description': '',
          'status': 'not_started',
          'priority': 'medium',
          'position': 0,
          'assignee_id': 'u-me',
          'version': 1,
        },
      ];

      late final _Harness h;
      h = await _createHarness((req) async {
        final p = req.url.path;
        if (p == '/api/v1/workspaces/ws-1' && req.method == 'GET') {
          return _json({
            'id': 'ws-1',
            'name': 'Kelompok A',
            'description': '',
            'created_by': 'u-me',
            'my_role': 'owner',
          });
        }
        if (p == '/api/v1/workspaces/ws-1/members') {
          return _json([
            {
              'user_id': 'u-me',
              'display_name': 'Andika',
              'email': 'me@coora.id',
              'role': 'owner',
            },
          ]);
        }
        if (p == '/api/v1/workspaces/ws-1/tasks' && req.method == 'GET') {
          return _json(tasks);
        }
        if (p == '/api/v1/workspaces/ws-1/checkins/blockers') {
          return _json(const []);
        }
        if (p.endsWith('/checkins')) {
          return _json(const []);
        }
        if (p == '/api/v1/workspaces/ws-1/tasks' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final created = {
            'id': 't-ws',
            'workspace_id': 'ws-1',
            'title': body['title'],
            'description': '',
            'status': body['status'] ?? 'not_started',
            'priority': 'medium',
            'position': 1,
            'assignee_id': 'u-me',
            'version': 1,
          };
          if (!tasks.any((x) => x['id'] == 't-ws')) {
            tasks.add(created);
          }
          // Simulate WS event arriving right as task is created.
          h.realtime.emit(
            'ws-1',
            RealtimeEvent('task.created', 'u-me', {'task_id': 't-ws'}),
          );
          return _json(created, status: 201);
        }
        return _json({});
      });
      addTearDown(h.dispose);

      await tester.pumpWidget(_wrapWithScope(h, const BoardPage(id: 'ws-1')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('New task'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Realtime Task');
      await tester.tap(find.text('Create task'));
      await tester.pumpAndSettle();

      // Emit duplicate WS task.created events.
      h.realtime.emit(
        'ws-1',
        RealtimeEvent('task.created', 'u-2', {'task_id': 't-ws'}),
      );
      h.realtime.emit(
        'ws-1',
        RealtimeEvent('task.created', 'u-2', {'task_id': 't-ws'}),
      );
      await tester.pumpAndSettle();

      expect(find.text('Realtime Task'), findsOneWidget);
    },
  );

  testWidgets(
    'TaskPanel pluralizes overdue days with enCount and shows feedback on check-in',
    (tester) async {
      _setDesktopViewport(tester);
      final now = DateTime.now();
      final oneDayAgo = DateTime(now.year, now.month, now.day).subtract(
        const Duration(days: 1),
      );
      late final _Harness h;
      h = await _createHarness((req) async {
        final p = req.url.path;
        if (p.endsWith('/checkins') && req.method == 'GET') {
          return _json(const []);
        }
        if (p.endsWith('/checkins') && req.method == 'POST') {
          return _json({
            'id': 'c-1',
            'task_id': 't-1',
            'author_id': 'u-me',
            'author_name': 'Andika',
            'progress_percent': 25,
            'note': 'Started',
            'has_blocker': false,
            'created_at': DateTime.now().toIso8601String(),
          });
        }
        return _json({});
      });
      addTearDown(h.dispose);

      final ws = Workspace(
        id: 'ws-1',
        name: 'Kelompok A',
        description: '',
        avatarUrl: '',
        createdBy: 'u-me',
        myRole: 'owner',
      );
      final members = [
        Member(
          userId: 'u-me',
          displayName: 'Andika',
          email: 'me@coora.id',
          role: 'owner',
          username: 'andika',
          avatarUrl: '',
          joinedAt: DateTime(2026, 1, 1),
        ),
      ];
      final task = Task(
        id: 't-1',
        workspaceId: 'ws-1',
        title: 'Overdue Task',
        description: '',
        status: TaskStatus.inProgress,
        priority: 'medium',
        position: 0,
        assigneeId: 'u-me',
        dueAt: oneDayAgo,
        version: 1,
        updatedAt: now,
      );

      await tester.pumpWidget(
        _wrapWithScope(
          h,
          Builder(
            builder: (context) => Center(
              child: Btn(
                'Open',
                onPressed: () => showTaskPanel(
                  context,
                  workspace: ws,
                  members: members,
                  task: task,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 day overdue'), findsOneWidget);
      expect(find.textContaining('1 days overdue'), findsNothing);

      await tester.tap(find.text('25%'));
      await tester.pump();
      await tester.tap(find.text('Send progress'));
      await tester.pumpAndSettle();

      expect(find.text('Task progress saved.'), findsOneWidget);
    },
  );
}
