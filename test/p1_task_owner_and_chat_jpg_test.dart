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
import 'package:coora/features/chat/chat_attachments.dart';
import 'package:coora/features/files/files_keepalive.dart';
import 'package:coora/features/voice/voice_controller.dart';
import 'package:coora/features/voice/voice_presence.dart';
import 'package:coora/features/workspace/dialogs.dart';
import 'package:coora/features/workspace/task_panel.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRealtime extends Realtime {
  _FakeRealtime(super.session);

  @override
  Stream<RealtimeEvent> watch(String workspaceId) => const Stream.empty();

  @override
  void closeAll() {}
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

Future<_Harness> _createHarness(
  Future<http.Response> Function(http.Request) handler,
) async {
  SharedPreferences.setMockInitialValues({});
  pageCache.clear();
  modalOverlayCount.value = 0;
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
    ..user = User(
      id: 'u-me',
      email: 'me@coora.id',
      displayName: 'Zaki Member',
      username: 'zaki.m',
    );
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

Widget _wrap(_Harness h, Widget child) => AppScope(
  session: h.session,
  home: h.home,
  realtime: h.realtime,
  voice: h.voice,
  voicePresence: h.voicePresence,
  onlinePresence: h.onlinePresence,
  mentions: h.mentions,
  fileWorkspaces: h.fileWorkspaces,
  child: MaterialApp(
    theme: buildTheme(),
    home: Scaffold(body: child),
  ),
);

void main() {
  testWidgets(
    'TSK-03 & TSK-05: TaskForm places logged-in user first with (You), filters by name/@username, selects owner, and updates task search index',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final h = await _createHarness((req) async {
        if (req.url.path == '/api/v1/workspaces/ws-1/tasks' &&
            req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          return _json({
            'id': 't-99',
            'workspace_id': 'ws-1',
            'title': body['title'],
            'description': body['description'] ?? '',
            'status': body['status'] ?? 'not_started',
            'priority': 'medium',
            'position': 0,
            'assignee_id': body['assignee_id'],
            'version': 1,
          }, status: 201);
        }
        return _json({});
      });
      addTearDown(h.dispose);

      final members = [
        Member(
          userId: 'u-owner',
          displayName: 'Alpha Owner',
          email: 'owner@coora.id',
          role: 'owner',
          username: 'alpha.owner',
        ),
        Member(
          userId: 'u-bob',
          displayName: 'Bob Builder',
          email: 'bob@coora.id',
          role: 'member',
          username: 'bob.handle',
        ),
        Member(
          userId: 'u-me',
          displayName: 'Zaki Member',
          email: 'me@coora.id',
          role: 'member',
          username: 'zaki.m',
        ),
      ];

      Task? created;
      await tester.pumpWidget(
        _wrap(
          h,
          Builder(
            builder: (context) => Center(
              child: Btn(
                'Open Task Form',
                onPressed: () async {
                  created = await showTaskForm(
                    context,
                    workspaceId: 'ws-1',
                    members: members,
                    ownerId: 'u-owner',
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Task Form'));
      await tester.pumpAndSettle();

      // Open the inline owner picker.
      await tester.tap(find.text('Unassigned'));
      await tester.pumpAndSettle();

      // Logged-in member (u-me, role 'member') appears BEFORE workspace owner (u-owner) with (You).
      expect(find.text('(You)'), findsOneWidget);
      final meTop = tester.getTopLeft(find.text('Zaki Member')).dy;
      final ownerTop = tester.getTopLeft(find.text('Alpha Owner')).dy;
      final bobTop = tester.getTopLeft(find.text('Bob Builder')).dy;
      expect(meTop, lessThan(ownerTop));
      expect(ownerTop, lessThan(bobTop));

      // Search with non-matching query shows empty message.
      final searchField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.hintText == 'Search name or @username...',
      );
      expect(searchField, findsOneWidget);
      await tester.enterText(searchField, 'nonexistent');
      await tester.pump();
      expect(find.text('No matching members'), findsOneWidget);

      // Search by @username filters to Bob Builder and selects him.
      await tester.enterText(searchField, '@bob.handle');
      await tester.pump();
      expect(find.text('Bob Builder'), findsOneWidget);
      expect(find.text('Alpha Owner'), findsNothing);
      expect(find.text('Zaki Member'), findsNothing);

      await tester.tap(find.text('Bob Builder'));
      await tester.pumpAndSettle();

      // Picker closed and Bob Builder is now selected.
      expect(find.text('Search name or @username...'), findsNothing);
      expect(find.text('Bob Builder'), findsOneWidget);

      // Submit task and verify TSK-05 task search index upsert.
      await tester.enterText(find.byType(TextFormField).first, 'Indexed Task');
      await tester.tap(find.text('Create task'));
      await tester.pumpAndSettle();

      expect(created, isNotNull);
      expect(created!.assigneeId, 'u-bob');
      final indexed = cachedWorkspaceTasksMap()['ws-1'];
      expect(indexed, isNotNull);
      expect(indexed!.any((t) => t.id == 't-99'), isTrue);
    },
  );

  testWidgets('TSK-05: showTaskPanel pushes and pops modalOverlayCount cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final h = await _createHarness((req) async {
      if (req.url.path.endsWith('/checkins')) return _json(const []);
      return _json({});
    });
    addTearDown(h.dispose);

    final ws = Workspace(
      id: 'ws-1',
      name: 'Kelompok A',
      createdBy: 'u-me',
      myRole: 'owner',
    );
    final task = Task(
      id: 't-1',
      workspaceId: 'ws-1',
      title: 'Check Overlay',
      description: '',
      status: TaskStatus.notStarted,
      priority: 'medium',
      position: 0,
      version: 1,
      updatedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      _wrap(
        h,
        Builder(
          builder: (context) => Center(
            child: Btn(
              'Open Panel',
              onPressed: () => showTaskPanel(
                context,
                workspace: ws,
                members: const [],
                task: task,
              ),
            ),
          ),
        ),
      ),
    );

    expect(modalOverlayCount.value, 0);
    await tester.tap(find.text('Open Panel'));
    await tester.pumpAndSettle();
    expect(modalOverlayCount.value, 1);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(modalOverlayCount.value, 0);
  });

  group('COM-01: normalizeChatImageMime & ChatServerAttachment', () {
    test('normalizeChatImageMime normalizes jpg/pjpeg/jfif and uppercase variants', () {
      expect(normalizeChatImageMime('image/jpg', 'a.jpg'), 'image/jpeg');
      expect(normalizeChatImageMime('image/pjpeg', 'a.jpg'), 'image/jpeg');
      expect(normalizeChatImageMime('image/jfif', 'a.jfif'), 'image/jpeg');
      expect(normalizeChatImageMime('IMAGE/JPEG', 'photo.JPG'), 'image/jpeg');
      expect(normalizeChatImageMime('IMAGE/JPG', 'photo.JPG'), 'image/jpeg');
      expect(normalizeChatImageMime('', 'photo.JPG'), 'image/jpeg');
      expect(
        normalizeChatImageMime('application/octet-stream', 'photo.JPG'),
        'image/jpeg',
      );
      expect(
        normalizeChatImageMime('application/octet-stream', 'pic.jfif'),
        'image/jpeg',
      );
      expect(normalizeChatImageMime('', 'diagram.PNG'), 'image/png');
      expect(normalizeChatImageMime('', 'anim.gif'), 'image/gif');
      expect(normalizeChatImageMime('', 'hero.webp'), 'image/webp');
      expect(
        normalizeChatImageMime('application/pdf', 'notes.pdf'),
        'application/pdf',
      );
    });

    test(
      'ChatServerAttachment.fromMessageJson and ChatAttachment.fromServer detect .jpg/.jfif/image/jpg reliably',
      () {
        final serverJpeg = ChatServerAttachment.fromMessageJson({
          'id': 'm-1',
          'message_type': 'image',
          'attachment_id': 'att-1',
          'attachment_name': 'photo.JPG',
          'attachment_mime_type': 'image/jpeg',
          'attachment_size': 12345,
        });
        expect(serverJpeg, isNotNull);
        expect(serverJpeg!.mimeType, 'image/jpeg');
        expect(serverJpeg.kind, 'image');

        final docKindJpg = ChatServerAttachment.fromMessageJson({
          'id': 'm-2',
          'message_type': 'document',
          'attachment_id': 'att-2',
          'attachment_name': 'scan.jfif',
          'attachment_mime_type': 'image/jpg',
          'attachment_size': 4096,
        });
        expect(docKindJpg, isNotNull);
        final resolved = ChatAttachment.fromServer(
          docKindJpg!,
          workspaceId: 'ws-1',
        );
        expect(resolved.kind, ChatAttachmentKind.image);
        expect(resolved.mimeType, 'image/jpeg');
      },
    );
  });
}
