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
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopRealtime extends Realtime {
  _NoopRealtime(super.session);

  @override
  Stream<RealtimeEvent> watch(String workspaceId) => const Stream.empty();
}

http.Response _json(Object body) => http.Response(
  jsonEncode({'data': body}),
  200,
  headers: {'content-type': 'application/json'},
);

Future<AppScope> _buildScopedApp(
  Widget child, {
  List<Map<String, dynamic>> files = const [],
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
      return _json({
        'authorized': true,
        'has_drive_scope': true,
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
  return AppScope(
    session: session,
    home: HomeStore(session),
    realtime: _NoopRealtime(session),
    voice: VoiceController(session),
    voicePresence: VoicePresenceStore(session),
    onlinePresence: OnlinePresenceStore(session),
    mentions: MentionNotificationStore(session),
    fileWorkspaces: KeepAliveWorkspaceStore(),
    child: MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  setUp(() {
    pageCache.clear();
    modalOverlayCount.value = 0;
    C.dark = false;
    L10n.lang = 'en';
  });

  group('validateGoogleFileRefInput', () {
    test('rejects dummy, trivial, non-https, and spoofed URLs/IDs', () {
      const rejected = [
        '',
        '   ',
        'dummy',
        '12345',
        'dummyfileid',
        'aaaaaaaaaaaaaaaaaaaaaaaaaa',
        '12345678901234567890123456',
        'abcdefghijklmnopqrstuvwxyz',
        'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
        'https://evil.com/?q=docs.google.com/document/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms',
        'https://docs.google.com/document/d/dummy/edit',
        'http://docs.google.com/document/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit',
        'https://drive.google.com/drive/folders/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms',
        'https://docs.google.com/forms/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit',
      ];
      for (final input in rejected) {
        expect(
          validateGoogleFileRefInput(input),
          isNotNull,
          reason: 'Expected "$input" to be rejected',
        );
      }
    });

    test('accepts valid Google Docs/Sheets/Slides/Drive URLs and raw IDs', () {
      const accepted = [
        'https://docs.google.com/document/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit',
        'docs.google.com/document/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit',
        'https://docs.google.com/spreadsheets/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit#gid=0',
        'https://docs.google.com/presentation/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit',
        'https://drive.google.com/file/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/view?usp=sharing',
        'https://drive.google.com/open?id=1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms',
        '1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms',
        '1aBcDeFgHiJkLmNoPqRsTuVwXyZ012345',
      ];
      for (final input in accepted) {
        expect(
          validateGoogleFileRefInput(input),
          isNull,
          reason: 'Expected "$input" to be accepted',
        );
      }
    });
  });

  testWidgets(
    'showCooraDialog + _CreateFile tracks modalOverlayCount, allows changing type & title, and closes via X',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final app = await _buildScopedApp(
        const FilesPage(id: 'ws-1'),
        files: [
          {
            'id': 'f-1',
            'title': 'Sprint Doc',
            'file_type': 'doc',
            'web_view_url':
                'https://docs.google.com/document/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit',
            'embed_url':
                'https://docs.google.com/document/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit',
            'preview_url':
                'https://docs.google.com/document/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/preview',
            'shared_anyone': true,
          },
        ],
      );

      await tester.pumpWidget(app);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(modalOverlayCount.value, 0);

      // Open Create new file dialog.
      await tester.tap(find.text('Create new file'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(modalOverlayCount.value, 1);
      expect(find.text('Google Workspace type'), findsOneWidget);

      // Change dropdown type from Google Docs to Google Sheets.
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Google Docs'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Google Sheets').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Google Sheets'),
        ),
        findsOneWidget,
      );

      // Type a file title.
      await tester.enterText(find.byType(TextFormField).first, 'Budget Plan');
      await tester.pump();
      expect(find.text('Budget Plan'), findsOneWidget);

      // Close via X button and verify modalOverlayCount returns to 0.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(modalOverlayCount.value, 0);
      expect(find.text('Google Workspace type'), findsNothing);
    },
  );

  testWidgets(
    'OverviewPage hydrates cachedWorkspaceTasksMap during _load',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final app = await _buildScopedApp(
        const OverviewPage(id: 'ws-1'),
        tasks: [
          {
            'id': 't-99',
            'workspace_id': 'ws-1',
            'title': 'Indexed overview task',
            'status': 'in_progress',
            'priority': 'high',
            'version': 1,
          },
        ],
      );

      await tester.pumpWidget(app);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final cached = cachedWorkspaceTasksMap()['ws-1'];
      expect(cached, isNotNull);
      expect(cached!.map((t) => t.id), contains('t-99'));
      expect(cached.first.title, 'Indexed overview task');
    },
  );
}
