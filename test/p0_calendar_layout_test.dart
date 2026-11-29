@TestOn('browser')
library;

import 'dart:convert';

import 'package:coora/app/scope.dart';
import 'package:coora/app/theme.dart';
import 'package:coora/core/api.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/page_cache.dart';
import 'package:coora/core/realtime.dart';
import 'package:coora/core/session.dart';
import 'package:coora/features/calendar/calendar_page.dart';
import 'package:coora/features/calendar/schedule_layout.dart';
import 'package:coora/features/files/files_keepalive.dart';
import 'package:coora/features/voice/voice_controller.dart';
import 'package:coora/features/voice/voice_presence.dart';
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
  required List<Map<String, dynamic>> schedules,
  List<Map<String, dynamic>> tasks = const [],
  List<Map<String, dynamic>> availabilities = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  pageCache.clear();
  final prefs = await SharedPreferences.getInstance();
  final client = MockClient((req) async {
    final path = req.url.path;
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
    if (path == '/api/v1/workspaces/ws-1/schedules') {
      return http.Response(
        jsonEncode({'data': schedules}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path == '/api/v1/workspaces/ws-1/tasks') {
      return http.Response(
        jsonEncode({'data': tasks}),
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
          'data': {'online_user_ids': ['u-1']},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response(jsonEncode({'data': {}}), 200);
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

void main() {
  test('formatShortTimeZone and shortTimeZoneLabel compress verbose timezone names', () {
    expect(
      formatShortTimeZone('Western Indonesia Time', const Duration(hours: 7)),
      'WIB',
    );
    expect(
      formatShortTimeZone('Central Indonesia Time', const Duration(hours: 8)),
      'WITA',
    );
    expect(
      formatShortTimeZone('Eastern Indonesia Time', const Duration(hours: 9)),
      'WIT',
    );
    expect(
      formatShortTimeZone('WIB', const Duration(hours: 7)),
      'WIB',
    );
    expect(
      formatShortTimeZone('Pacific Standard Time', const Duration(hours: -8)),
      'PST',
    );
    expect(
      formatShortTimeZone(
        '(UTC+07:00) Bangkok, Hanoi, Jakarta',
        const Duration(hours: 7),
      ),
      'UTC+7',
    );
    expect(
      formatShortTimeZone('America/New_York', const Duration(hours: -5)),
      'UTC-5',
    );
    expect(
      formatShortTimeZone('Asia/Kolkata', const Duration(hours: 5, minutes: 30)),
      'UTC+5:30',
    );

    final nowLabel = shortTimeZoneLabel(DateTime.now());
    expect(nowLabel, isNotEmpty);
    expect(nowLabel.length, lessThanOrEqualTo(8));
  });

  test('scheduleColumnBounds and schedulesIntersectingMarquee clamp overlapping columns within day width', () {
    const usable = 40.0;
    const pad = 2.0;
    for (final count in [1, 2, 4, 7]) {
      for (var col = 0; col < count; col++) {
        final b = scheduleColumnBounds(
          column: col,
          columnCount: count,
          usableWidth: usable,
          pad: pad,
        );
        expect(b.left, greaterThanOrEqualTo(pad));
        expect(b.width, greaterThan(0));
        expect(b.left + b.width, lessThanOrEqualTo(pad + usable + 0.001));
      }
    }

    final tiny = scheduleColumnBounds(
      column: 2,
      columnCount: 4,
      usableWidth: 8,
      pad: pad,
    );
    expect(tiny.left + tiny.width, lessThanOrEqualTo(pad + 8 + 0.001));

    final zero = scheduleColumnBounds(
      column: 0,
      columnCount: 3,
      usableWidth: 0,
      pad: pad,
    );
    expect(zero.width, 0);

    // 7 days across narrow gridWidth 336 => dayWidth 40, usable 36.
    // 5 simultaneous events must stay inside day 0 [56..96], never spilling into day 1 [96..136].
    final days = [for (var i = 0; i < 7; i++) DateTime(2026, 11, 23 + i)];
    final items = [
      for (var i = 0; i < 5; i++)
        Schedule(
          id: 's$i',
          workspaceId: 'ws-1',
          title: 'Slot $i',
          startsAt: DateTime(2026, 11, 23, 10, 0),
          endsAt: DateTime(2026, 11, 23, 11, 0),
        ),
    ];
    // Marquee placed inside day 1 (x = 100..130) must NOT hit day 0's overlapping events.
    final day1Marquee = schedulesIntersectingMarquee(
      marquee: const Rect.fromLTWH(100, 440, 30, 44),
      days: days,
      items: items,
      gridWidth: 336,
      hourHeight: 44,
    );
    expect(day1Marquee, isEmpty);

    // Marquee inside day 0 (x = 58..94) hits all 5 events.
    final day0Marquee = schedulesIntersectingMarquee(
      marquee: const Rect.fromLTWH(58, 440, 36, 44),
      days: days,
      items: items,
      gridWidth: 336,
      hourHeight: 44,
    );
    expect(day0Marquee, {'s0', 's1', 's2', 's3', 's4'});
  });

  testWidgets(
    'CalendarPage on 390x844 mobile renders unclipped tabs, hides desktop hint, shows tooltip, and navigates weeks',
    (tester) async {
      L10n.lang = 'en';
      _setViewport(tester, const Size(390, 844));

      final capturedErrors = <FlutterErrorDetails>[];
      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        capturedErrors.add(details);
      };
      addTearDown(() => FlutterError.onError = oldOnError);

      final now = DateTime.now();
      final todayAt10 = DateTime(now.year, now.month, now.day, 10, 0);
      final todayAt11 = DateTime(now.year, now.month, now.day, 11, 0);
      final nextWeekDay = DateTime(now.year, now.month, now.day + 10, 14, 0);

      final scope = await _buildScope(
        schedules: [
          {
            'id': 'sched-today',
            'workspace_id': 'ws-1',
            'title': 'Sprint Sync',
            'description': '[color:biru]',
            'starts_at': todayAt10.toIso8601String(),
            'ends_at': todayAt11.toIso8601String(),
            'location_or_link': '',
          },
        ],
        tasks: [
          {
            'id': 'task-next',
            'workspace_id': 'ws-1',
            'title': 'Submit Proposal',
            'description': '',
            'status': 'in_progress',
            'due_at': nextWeekDay.toIso8601String(),
          },
        ],
        availabilities: [
          {
            'id': 'av-1',
            'workspace_id': 'ws-1',
            'user_id': 'u-1',
            'user_name': 'Andika',
            'slot_start': todayAt10.toIso8601String(),
            'slot_end': todayAt11.toIso8601String(),
            'status': 'available',
          },
        ],
      );
      addTearDown(() {
        scope.home.dispose();
        scope.voice.dispose();
        scope.voicePresence.dispose();
        scope.onlinePresence.dispose();
        scope.mentions.dispose();
        scope.realtime.closeAll();
      });

      await tester.pumpWidget(
        AppScope(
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
            home: const Scaffold(body: CalendarPage(id: 'ws-1')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No overflow or layout errors.
      expect(capturedErrors, isEmpty);

      // All 3 SegmentedTabs labels are present and fully within the 390px viewport.
      for (final label in ['Week', 'Month', 'Availability']) {
        final f = find.text(label);
        expect(f, findsOneWidget);
        final rect = tester.getRect(f);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(390));
      }

      // Title stays readable (not crushed by timezone chip).
      final chipFinder = find.byType(Chip2);
      expect(chipFinder, findsOneWidget);
      final chipText = tester.widget<Chip2>(chipFinder).label;
      expect(chipText.length, lessThanOrEqualTo(8));

      // Desktop right-click drag hint is hidden on mobile; swipe hint is shown.
      expect(
        find.text('· Right-click + drag to select multiple schedules'),
        findsNothing,
      );
      expect(
        find.text('· Swipe dates to switch week · Tap a schedule to edit'),
        findsOneWidget,
      );

      // Schedule item renders inside a Tooltip.
      expect(find.text('Sprint Sync'), findsOneWidget);
      final tooltipFinder = find.ancestor(
        of: find.text('Sprint Sync'),
        matching: find.byType(Tooltip),
      );
      expect(tooltipFinder, findsOneWidget);
      final tip = tester.widget<Tooltip>(tooltipFinder);
      expect(tip.message, contains('Sprint Sync'));

      // Capture current week title before advancing week.
      final initialRangeText = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('agenda-week-strip')),
              matching: find.byType(Text),
            ).first,
          )
          .data!;

      // Swipe left on weekStrip advances to next week.
      await tester.fling(
        find.byKey(const ValueKey('agenda-week-strip')),
        const Offset(-250, 0),
        600,
      );
      await tester.pumpAndSettle();

      final nextRangeText = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('agenda-week-strip')),
              matching: find.byType(Text),
            ).first,
          )
          .data!;
      expect(nextRangeText, isNot(initialRangeText));

      // Tapping agenda-next-week advances week further (or reveals jump if empty).
      await tester.tap(find.byKey(const ValueKey('agenda-next-week')));
      await tester.pumpAndSettle();
      final thirdRangeText = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('agenda-week-strip')),
              matching: find.byType(Text),
            ).first,
          )
          .data!;
      expect(thirdRangeText, isNot(nextRangeText));

      // Switch to Availability tab and verify no overflow on 390px viewport.
      await tester.tap(find.text('Availability'));
      await tester.pumpAndSettle();
      expect(find.text('Find agreed meeting times with your team'), findsOneWidget);
      expect(find.text('Schedule'), findsOneWidget);
      expect(capturedErrors, isEmpty);

      // Switch to Month tab and verify no overflow on 390px viewport.
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(capturedErrors, isEmpty);
    },
  );

  testWidgets(
    'Mobile agenda offers Jump to nearest deadline/schedule when visible week has no upcoming items',
    (tester) async {
      L10n.lang = 'en';
      _setViewport(tester, const Size(390, 844));

      final now = DateTime.now();
      final futureDeadline = DateTime(now.year, now.month, now.day + 14, 15, 0);

      final scope = await _buildScope(
        schedules: const [],
        tasks: [
          {
            'id': 'task-future',
            'workspace_id': 'ws-1',
            'title': 'Final Demo Deck',
            'description': '',
            'status': 'not_started',
            'due_at': futureDeadline.toIso8601String(),
          },
        ],
      );
      addTearDown(() {
        scope.home.dispose();
        scope.voice.dispose();
        scope.voicePresence.dispose();
        scope.onlinePresence.dispose();
        scope.mentions.dispose();
        scope.realtime.closeAll();
      });

      await tester.pumpWidget(
        AppScope(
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
            home: const Scaffold(body: CalendarPage(id: 'ws-1')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Jump to nearest'), findsOneWidget);
      expect(find.text('Final Demo Deck'), findsNothing);

      await tester.tap(find.text('Jump to nearest'));
      await tester.pumpAndSettle();

      expect(find.text('Final Demo Deck'), findsOneWidget);
    },
  );
}
