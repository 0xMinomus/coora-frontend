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
import 'package:coora/shared/shell.dart';
import 'package:coora/shared/ui.dart';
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

http.Response _json(Object body, {int status = 200}) => http.Response(
  jsonEncode({'data': body}),
  status,
  headers: {'content-type': 'application/json'},
);

Future<_Harness> _createHarness({
  List<Map<String, dynamic>> myTasks = const [],
  List<Map<String, dynamic>> upcomingSchedules = const [],
  List<Map<String, dynamic>> workspaceTasks = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  pageCache.clear();
  L10n.lang = 'en';
  C.dark = false;
  Prefs.setSidebarHidden(false);
  final prefs = await SharedPreferences.getInstance();
  late Session session;
  final api = HttpApi(
    token: () => session.accessToken,
    onRefresh: () async => null,
    client: MockClient((req) async {
      if (req.url.path == '/api/v1/home') {
        return _json({
          'onboarding': {
            'has_workspace': true,
            'has_invited_member': true,
            'google_connected': true,
            'has_task': true,
          },
          'workspaces': [
            {
              'id': 'ws-1',
              'name': 'Kelompok A',
              'my_role': 'owner',
              'member_count': 2,
              'total_tasks': 2,
              'completed_tasks': 0,
              'progress_percent': 0,
              'open_blockers': 0,
              'active_voice_count': 0,
            },
          ],
          'my_tasks': myTasks,
          'upcoming_schedules': upcomingSchedules,
          'active_voice_sessions': const [],
          'needs_attention': const [],
          'unread_notifications': 0,
        });
      }
      if (req.url.path == '/api/v1/workspaces/ws-1/tasks') {
        return _json(workspaceTasks);
      }
      return _json({});
    }),
  );
  session = Session(prefs, api: api)
    ..user = User(id: 'u-me', email: 'me@coora.id', displayName: 'Andika');

  return _Harness(
    session: session,
    home: HomeStore(session),
    realtime: _FakeRealtime(session),
    voice: VoiceController(session),
    voicePresence: VoicePresenceStore(session),
    onlinePresence: OnlinePresenceStore(session),
    mentions: MentionNotificationStore(session),
    fileWorkspaces: KeepAliveWorkspaceStore(),
  );
}

Widget _wrapShell(_Harness h, {Widget? homeChild}) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      ShellRoute(
        builder: (_, state, child) =>
            AppShell(location: state.uri.toString(), child: child),
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => homeChild ?? const SizedBox.expand(),
          ),
          GoRoute(
            path: '/w/:id',
            builder: (_, _) => const SizedBox.expand(),
          ),
          GoRoute(
            path: '/w/:id/tasks',
            builder: (_, _) => const SizedBox.expand(),
          ),
          GoRoute(
            path: '/calendar',
            builder: (_, _) => const SizedBox.expand(),
          ),
        ],
      ),
    ],
  );
  return AppScope(
    session: h.session,
    home: h.home,
    realtime: h.realtime,
    voice: h.voice,
    voicePresence: h.voicePresence,
    onlinePresence: h.onlinePresence,
    mentions: h.mentions,
    fileWorkspaces: h.fileWorkspaces,
    child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
  );
}

void main() {
  testWidgets(
    'LAY-03: 360x800 mobile Drawer width <= 281 and Create workspace closes Drawer before dialog',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final h = await _createHarness();
      addTearDown(h.dispose);
      await h.home.refresh();

      await tester.pumpWidget(_wrapShell(h));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();

      final drawerFinder = find.byType(Drawer);
      expect(drawerFinder, findsOneWidget);
      expect(tester.getSize(drawerFinder).width, lessThanOrEqualTo(281.0));

      final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold));
      expect(scaffold.isDrawerOpen, isTrue);

      await tester.tap(find.text('Create workspace'));
      await tester.pumpAndSettle();

      expect(scaffold.isDrawerOpen, isFalse);
      expect(find.byType(Drawer), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Workspace name'), findsOneWidget);
    },
  );

  testWidgets(
    'CAL-02: sidebar calendar badge ignores myTasks due today and syncs with actualScheduleCount',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      final h = await _createHarness(
        myTasks: [
          {
            'id': 't-due-1',
            'workspace_id': 'ws-1',
            'workspace_name': 'Kelompok A',
            'title': 'Tugas hari ini 1',
            'status': 'not_started',
            'due_at': now.add(const Duration(hours: 1)).toUtc().toIso8601String(),
            'urgency': 'today',
          },
          {
            'id': 't-due-2',
            'workspace_id': 'ws-1',
            'workspace_name': 'Kelompok A',
            'title': 'Tugas hari ini 2',
            'status': 'in_progress',
            'due_at': now.add(const Duration(hours: 2)).toUtc().toIso8601String(),
            'urgency': 'today',
          },
        ],
        upcomingSchedules: [
          {
            'id': 's-1',
            'workspace_id': 'ws-1',
            'workspace_name': 'Kelompok A',
            'title': 'Rapat Sprint',
            'starts_at': now.add(const Duration(hours: 1)).toUtc().toIso8601String(),
            'ends_at': now.add(const Duration(hours: 2)).toUtc().toIso8601String(),
          },
        ],
      );
      addTearDown(h.dispose);
      await h.home.refresh();

      await tester.pumpWidget(_wrapShell(h));
      await tester.pumpAndSettle();

      // Fallback uses upcoming schedules only (1), ignoring the 2 myTasks due today.
      final calendarBadge = find.descendant(
        of: find.ancestor(
          of: find.text('My calendar'),
          matching: find.byType(Semantics),
        ).first,
        matching: find.byType(SidebarBadge),
      );
      expect(calendarBadge, findsOneWidget);
      expect(
        find.descendant(of: calendarBadge, matching: find.text('1')),
        findsOneWidget,
      );

      // Updating actualScheduleCount immediately refreshes the sidebar badge.
      setActualScheduleCount('__all__', 4);
      await tester.pump();
      expect(
        find.descendant(of: calendarBadge, matching: find.text('4')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'TSK-05: showSearchModal immediately finds newly created unassigned task added via upsertCachedTask',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final h = await _createHarness();
      addTearDown(h.dispose);
      await h.home.refresh();

      upsertCachedTask(
        Task(
          id: 't-new-unassigned',
          workspaceId: 'ws-1',
          title: 'Riset Arsitektur Baru',
          status: TaskStatus.notStarted,
          assigneeId: null,
          version: 1,
        ),
      );

      late BuildContext hostContext;
      await tester.pumpWidget(
        _wrapShell(
          h,
          homeChild: Builder(
            builder: (ctx) {
              hostContext = ctx;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(showSearchModal(hostContext));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        'Arsitektur',
      );
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Riset Arsitektur Baru'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Not started in Kelompok A'),
        ),
        findsOneWidget,
      );

      // Live updates via upsertCachedTask also appear immediately while modal is open.
      upsertCachedTask(
        Task(
          id: 't-teammate-done',
          workspaceId: 'ws-1',
          title: 'Arsitektur Backend Selesai',
          status: TaskStatus.completed,
          assigneeId: 'u-teammate',
          version: 1,
        ),
      );
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Arsitektur Backend Selesai'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Completed in Kelompok A'),
        ),
        findsOneWidget,
      );
    },
  );
}
