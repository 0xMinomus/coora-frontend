@TestOn('browser')
library;

import 'dart:convert';

import 'package:coora/app/scope.dart';
import 'package:coora/app/theme.dart';
import 'package:coora/core/api.dart';
import 'package:coora/core/page_cache.dart';
import 'package:coora/core/realtime.dart';
import 'package:coora/core/session.dart';
import 'package:coora/features/files/files_keepalive.dart';
import 'package:coora/features/files/files_page.dart';
import 'package:coora/features/voice/voice_controller.dart';
import 'package:coora/features/voice/voice_presence.dart';
import 'package:coora/features/workspace/overview_page.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopRealtime extends Realtime {
  _NoopRealtime(super.session);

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

http.Response _json(Object body) => http.Response(
  jsonEncode({'data': body}),
  200,
  headers: {'content-type': 'application/json'},
);

Future<
  ({
    Session session,
    HomeStore home,
    Realtime realtime,
    VoiceController voice,
    VoicePresenceStore voicePresence,
    OnlinePresenceStore onlinePresence,
    MentionNotificationStore mentions,
    KeepAliveWorkspaceStore fileWorkspaces,
  })
>
_buildScopeDeps({
  required List<Map<String, dynamic>> files,
  required bool Function() googleConnected,
  List<Map<String, dynamic>> tasks = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final client = MockClient((req) async {
    final p = req.url.path;
    if (p == '/api/v1/workspaces/ws-1') {
      return _json({
        'id': 'ws-1',
        'name': 'Kelompok A',
        'description': 'Proyek akhir',
        'created_by': 'u-1',
        'my_role': 'owner',
      });
    }
    if (p == '/api/v1/workspaces/ws-1/members') {
      return _json([
        {
          'user_id': 'u-1',
          'display_name': 'Andika',
          'email': 'andika@example.com',
          'role': 'owner',
        },
      ]);
    }
    if (p == '/api/v1/workspaces/ws-1/ws/online') {
      return _json({
        'online_user_ids': ['u-1'],
      });
    }
    if (p == '/api/v1/workspaces/ws-1/google/files') {
      return _json(files);
    }
    if (p == '/api/v1/google/oauth/status') {
      final ok = googleConnected();
      return _json({
        'authorized': ok,
        'has_drive_scope': ok,
        'configured': true,
      });
    }
    if (p == '/api/v1/workspaces/ws-1/tasks') {
      return _json(tasks);
    }
    if (p == '/api/v1/workspaces/ws-1/schedules' ||
        p == '/api/v1/workspaces/ws-1/checkins/blockers' ||
        p.endsWith('/checkins')) {
      return _json(const []);
    }
    return http.Response('{}', 404);
  });

  final api = HttpApi(
    token: () => 'tok',
    onRefresh: () async => null,
    client: client,
  );
  final session = Session(prefs, api: api);
  final home = HomeStore(session);
  final realtime = _NoopRealtime(session);
  final voice = VoiceController(session);
  final voicePresence = VoicePresenceStore(session);
  final onlinePresence = OnlinePresenceStore(session);
  final mentions = MentionNotificationStore(session);
  final fileWorkspaces = KeepAliveWorkspaceStore();
  return (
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

Widget _wrapWithScope({
  required ({
    Session session,
    HomeStore home,
    Realtime realtime,
    VoiceController voice,
    VoicePresenceStore voicePresence,
    OnlinePresenceStore onlinePresence,
    MentionNotificationStore mentions,
    KeepAliveWorkspaceStore fileWorkspaces,
  })
  deps,
  required Widget child,
}) => AppScope(
  session: deps.session,
  home: deps.home,
  realtime: deps.realtime,
  voice: deps.voice,
  voicePresence: deps.voicePresence,
  onlinePresence: deps.onlinePresence,
  mentions: deps.mentions,
  fileWorkspaces: deps.fileWorkspaces,
  child: MaterialApp(
    theme: buildTheme(),
    home: Scaffold(body: child),
  ),
);

void main() {
  setUp(() {
    pageCache.clear();
    C.dark = false;
    L10n.lang = 'en';
  });

  testWidgets(
    'FilesPage at 390x844 opens tapped file in-app with Back button, white embed viewport, and 8s timeout fallback',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final deps = await _buildScopeDeps(
        googleConnected: () => false,
        files: [
          {
            'id': 'f-1',
            'title': 'Project Budget',
            'file_type': 'sheet',
            'web_view_url': 'https://docs.google.com/spreadsheets/d/abc/edit',
            'embed_url': 'https://docs.google.com/spreadsheets/d/abc/edit',
            'preview_url':
                'https://docs.google.com/spreadsheets/d/abc/preview',
            'shared_anyone': true,
          },
        ],
      );

      await tester.pumpWidget(
        _wrapWithScope(deps: deps, child: const FilesPage(id: 'ws-1')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Step 1 on compact: list shown with singular pluralization, no Back button yet.
      expect(
        find.text('1 group file on Google Workspace (Docs, Sheets, Slides)'),
        findsOneWidget,
      );
      expect(find.text('Project Budget'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      expect(find.byKey(const ValueKey('files-viewer')), findsNothing);

      // Tapping file selects it and opens the in-app viewer instead of external redirect.
      await tester.tap(find.text('Project Budget'));
      await tester.pump();

      expect(find.byKey(const ValueKey('files-viewer')), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.text('Project Budget'), findsOneWidget);
      expect(find.text('Read only'), findsOneWidget);
      expect(find.byType(HtmlElementView), findsOneWidget);

      final whiteSurface = tester.widget<ColoredBox>(
        find
            .ancestor(
              of: find.byType(HtmlElementView),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(whiteSurface.color, Colors.white);

      // While booting (<8s), loading pill shows; after 8s, timeout fallback appears with Try Read-only + Open in Google.
      expect(find.text('Loading document…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 8));
      expect(find.text('Document not showing in frame?'), findsOneWidget);
      expect(find.text('Try Read-only mode'), findsOneWidget);
      expect(find.text('Open in Google'), findsOneWidget);

      // Clicking Try Read-only mode switches to preview mode.
      await tester.tap(find.text('Try Read-only mode'));
      await tester.pump();
      expect(find.text('Edit mode'), findsOneWidget);

      // Back button returns to the file list.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pump();
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      expect(find.byKey(const ValueKey('files-viewer')), findsNothing);
      expect(find.text('Project Budget'), findsOneWidget);
    },
  );

  testWidgets(
    'FilesPage on mobile platform defaults selected file to read-only preview mode',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final deps = await _buildScopeDeps(
        googleConnected: () => true,
        files: [
          {
            'id': 'f-1',
            'title': 'Sprint Notes',
            'file_type': 'doc',
            'web_view_url': 'https://docs.google.com/document/d/xyz/edit',
            'embed_url': 'https://docs.google.com/document/d/xyz/edit',
            'preview_url': 'https://docs.google.com/document/d/xyz/preview',
            'shared_anyone': false,
          },
        ],
      );

      await tester.pumpWidget(
        _wrapWithScope(deps: deps, child: const FilesPage(id: 'ws-1')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.text('Sprint Notes'));
      await tester.pump();

      // Defaults to preview on mobile (shows "Edit mode" toggle) and displays gentle non-blocking share note.
      expect(find.text('Edit mode'), findsOneWidget);
      expect(
        find.textContaining('If the document looks empty or asks for permission'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'OverviewPage omits Needs access on sharedAnyone files when Google disconnected, uses singular counts, navigates on tap, and refreshes on resume',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      var connected = false;
      final deps = await _buildScopeDeps(
        googleConnected: () => connected,
        files: [
          {
            'id': 'f-shared',
            'title': 'Shared Sheet',
            'file_type': 'sheet',
            'web_view_url': 'https://docs.google.com/spreadsheets/d/abc/edit',
            'shared_anyone': true,
          },
        ],
        tasks: [
          {
            'id': 't-1',
            'workspace_id': 'ws-1',
            'title': 'Draft slides',
            'status': 'not_started',
            'priority': 'medium',
            'due_at': '2026-12-10T00:00:00Z',
            'version': 1,
          },
        ],
      );

      final router = GoRouter(
        initialLocation: '/w/ws-1',
        routes: [
          GoRoute(
            path: '/w/ws-1',
            builder: (_, _) => const OverviewPage(id: 'ws-1'),
          ),
          GoRoute(
            path: '/w/ws-1/files',
            builder: (_, _) => const Text('Files Route'),
          ),
        ],
      );

      await tester.pumpWidget(
        AppScope(
          session: deps.session,
          home: deps.home,
          realtime: deps.realtime,
          voice: deps.voice,
          voicePresence: deps.voicePresence,
          onlinePresence: deps.onlinePresence,
          mentions: deps.mentions,
          fileWorkspaces: deps.fileWorkspaces,
          child: MaterialApp.router(
            theme: buildTheme(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Needs access'), findsNothing);
      expect(find.text('Check Drive access'), findsNothing);
      expect(
        find.text('Connect Google Drive to create new files'),
        findsOneWidget,
      );
      expect(find.textContaining('1 group file'), findsOneWidget);
      expect(find.text('1 unassigned task'), findsOneWidget);

      // Returning from Google OAuth (app resume) silently refreshes and clears banner.
      connected = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Connect Google Drive to create new files'),
        findsNothing,
      );

      // Tapping the file row navigates inside Coora to /w/ws-1/files.
      await tester.tap(find.text('Shared Sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Files Route'), findsOneWidget);
    },
  );

  testWidgets(
    'OverviewPage shows subtle Check Drive access chip only when !sharedAnyone',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final deps = await _buildScopeDeps(
        googleConnected: () => false,
        files: [
          {
            'id': 'f-priv',
            'title': 'Private Doc',
            'file_type': 'doc',
            'web_view_url': 'https://docs.google.com/document/d/priv/edit',
            'shared_anyone': false,
          },
        ],
      );

      await tester.pumpWidget(
        _wrapWithScope(deps: deps, child: const OverviewPage(id: 'ws-1')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Needs access'), findsNothing);
      expect(find.text('Check Drive access'), findsOneWidget);
    },
  );
}
