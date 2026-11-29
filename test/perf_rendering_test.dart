import 'dart:convert';

import 'package:coora/app/theme.dart';
import 'package:coora/core/api.dart';
import 'package:coora/core/home_store.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/page_cache.dart';
import 'package:coora/core/session.dart';
import 'package:coora/features/landing/landing_motion.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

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
    'SmoothWheelScroll with shared SmoothWheelState interpolates mouse wheel and bypasses small trackpad deltas',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final controller = ScrollController();
      final wheelState = SmoothWheelState();
      addTearDown(wheelState.dispose);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => RepaintBoundary(
                      child: SmoothWheelScroll(
                        controller: controller,
                        state: wheelState,
                        child: FloatCard(
                          child: SizedBox(
                            height: 300,
                            child: Text('Section $index'),
                          ),
                        ),
                      ),
                    ),
                    childCount: 6,
                    addRepaintBoundaries: false,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(400, 200)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pump();
      await tester.pumpAndSettle(const Duration(milliseconds: 16));

      expect(controller.offset, closeTo(120, 1.0));
      expect(wheelState.target, isNull);

      final before = controller.offset;
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 12.5)));
      await tester.pump();
      expect(wheelState.target, isNull);
      expect(controller.offset, greaterThan(before));
    },
  );

  testWidgets(
    'ScrollLitWords updates via ValueNotifier on scroll without throwing',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              controller: controller,
              child: Column(
                children: [
                  const SizedBox(height: 900),
                  ScrollLitWords(
                    controller: controller,
                    text: 'Keep the group chat for talking.',
                    style: T.display,
                    dim: const Color(0x33FFFFFF),
                    lit: Colors.white,
                  ),
                  const SizedBox(height: 900),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      controller.jumpTo(500);
      await tester.pump();
      controller.jumpTo(950);
      await tester.pump();

      expect(
        find.bySemanticsLabel('Keep the group chat for talking.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'PageEnter and Reveal use FadeTransition instead of Opacity saveLayer',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(
            body: PageEnter(
              child: Reveal(
                order: 1,
                child: Avatar('Dewi', size: 32),
              ),
            ),
          ),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(PageEnter),
          matching: find.byType(FadeTransition),
        ),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: find.byType(PageEnter),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byType(Avatar), findsOneWidget);
    },
  );

  test(
    'HomeStore.refresh skips notifyListeners when payload is identical and notifies on change',
    () async {
      SharedPreferences.setMockInitialValues({});
      pageCache.clear();
      final prefs = await SharedPreferences.getInstance();
      var unread = 1;
      var workspaceName = 'Kelompok A';

      final client = MockClient(
        (_) async => http.Response(
          jsonEncode(_homePayload(workspaceName: workspaceName, unread: unread)),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      final api = HttpApi(
        token: () => 'tok-1',
        onRefresh: () async => null,
        client: client,
      );
      final store = HomeStore(Session(prefs, api: api));
      addTearDown(store.dispose);

      var notifications = 0;
      store.addListener(() => notifications++);

      await store.refresh();
      expect(notifications, 1);

      await store.refresh();
      expect(notifications, 1);

      unread = 2;
      await store.refresh();
      expect(notifications, 2);

      workspaceName = 'Kelompok B';
      await store.refresh();
      expect(notifications, 3);
    },
  );

  test(
    'fetchTaskProgressBatch caches across calls, bounds concurrency, and clears via invalidateWorkspaceCache',
    () async {
      pageCache.clear();
      final tasks = [
        Task(
          id: 't1',
          workspaceId: 'ws-1',
          title: 'Satu',
          status: TaskStatus.inProgress,
          version: 1,
        ),
        Task(
          id: 't2',
          workspaceId: 'ws-1',
          title: 'Dua',
          status: TaskStatus.inProgress,
          version: 1,
        ),
        Task(
          id: 't3',
          workspaceId: 'ws-1',
          title: 'Tiga',
          status: TaskStatus.inProgress,
          version: 1,
        ),
        Task(
          id: 't4',
          workspaceId: 'ws-1',
          title: 'Empat',
          status: TaskStatus.completed,
          version: 1,
        ),
      ];

      var active = 0;
      var maxActive = 0;
      var fetchCalls = 0;

      Future<List<Checkin>> fakeFetch(String wid, String tid) async {
        fetchCalls++;
        active++;
        if (active > maxActive) maxActive = active;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        active--;
        return [
          Checkin(
            id: 'c-$tid',
            taskId: tid,
            authorId: 'u1',
            authorName: 'Andika',
            progress: tid == 't1' ? 40 : 75,
            createdAt: DateTime(2026, 11, 29, 10, 0),
          ),
        ];
      }

      final first = await fetchTaskProgressBatch(
        workspaceId: 'ws-1',
        tasks: tasks,
        fetchCheckins: fakeFetch,
        maxConcurrent: 2,
      );
      expect(fetchCalls, 3);
      expect(maxActive, lessThanOrEqualTo(2));
      expect(first['t1'], 40);
      expect(first['t2'], 75);
      expect(first['t4'], 100);

      final second = await fetchTaskProgressBatch(
        workspaceId: 'ws-1',
        tasks: tasks,
        fetchCheckins: fakeFetch,
        maxConcurrent: 2,
      );
      expect(fetchCalls, 3);
      expect(second['t1'], 40);

      invalidateWorkspaceCache('ws-1');
      await fetchTaskProgressBatch(
        workspaceId: 'ws-1',
        tasks: tasks,
        fetchCheckins: fakeFetch,
        maxConcurrent: 2,
      );
      expect(fetchCalls, 6);
    },
  );

  testWidgets(
    'ScrollReveal uses FadeTransition, reveals on scroll into viewport, and stays visible when re-mounted',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final controller = ScrollController();
      final revealed = <Object>{};
      addTearDown(controller.dispose);

      Widget buildView() => MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            controller: controller,
            child: Column(
              children: [
                const SizedBox(height: 950),
                ScrollReveal(
                  controller: controller,
                  revealed: revealed,
                  revealId: 'card-1',
                  delay: const Duration(milliseconds: 50),
                  child: const Text('Revealed section'),
                ),
                const SizedBox(height: 900),
              ],
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildView());
      await tester.pump();

      final fade = tester.widget<FadeTransition>(
        find.descendant(
          of: find.byType(ScrollReveal),
          matching: find.byType(FadeTransition),
        ),
      );
      expect(fade.opacity.value, 0.0);
      expect(revealed, isEmpty);

      controller.jumpTo(400);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();

      expect(revealed.contains('card-1'), isTrue);
      expect(fade.opacity.value, 1.0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildView());
      await tester.pump();

      final remountedFade = tester.widget<FadeTransition>(
        find.descendant(
          of: find.byType(ScrollReveal),
          matching: find.byType(FadeTransition),
        ),
      );
      expect(remountedFade.opacity.value, 1.0);
    },
  );
}
