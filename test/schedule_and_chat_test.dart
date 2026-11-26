import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:coora/core/api.dart';
import 'package:coora/core/i18n.dart';
import 'package:coora/core/mention_notifications.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/session.dart';
import 'package:coora/features/calendar/schedule_layout.dart';
import 'package:coora/features/chat/chat_mentions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Schedule _sched(String id, int startH, int startM, int endH, int endM) =>
    Schedule(
      id: id,
      workspaceId: 'ws-1',
      title: 'Meeting $id',
      startsAt: DateTime(2026, 11, 24, startH, startM),
      endsAt: DateTime(2026, 11, 24, endH, endM),
    );

void main() {
  test('Schedule color encodes into description and parses back reliably', () {
    expect(encodeScheduleColorDescription('ungu'), '[color:ungu]');
    expect(encodeScheduleColorDescription('unknown'), '[color:biru]');

    expect(
      parseScheduleColor({
        'color': 'hijau',
        'description': '',
      }),
      'hijau',
    );
    expect(
      parseScheduleColor({
        'description': '[color:merah-muda]',
      }),
      'merah-muda',
    );
    expect(parseScheduleColor({'description': 'random text'}), 'biru');
  });

  test('HttpApi.createSchedule and updateSchedule persist color in payload and parse result', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      bodies.add(body);
      return http.Response(
        jsonEncode({
          'data': {
            'id': 's1',
            'workspace_id': 'ws-1',
            'title': body['title'],
            'description': body['description'],
            'starts_at': body['starts_at'],
            'ends_at': body['ends_at'],
            'location_or_link': body['location_or_link'],
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = HttpApi(
      token: () => 'tok',
      onRefresh: () async => null,
      client: client,
    );
    final created = await api.createSchedule(
      'ws-1',
      title: 'Design Sync',
      startsAt: DateTime(2026, 11, 24, 14),
      endsAt: DateTime(2026, 11, 24, 15),
      location: 'voice room',
      color: 'ungu',
    );
    expect(bodies[0]['description'], '[color:ungu]');
    expect(bodies[0]['color'], 'ungu');
    expect(created.color, 'ungu');

    final updated = await api.updateSchedule(
      'ws-1',
      's1',
      title: 'Design Sync',
      startsAt: DateTime(2026, 11, 24, 15),
      endsAt: DateTime(2026, 11, 24, 16),
      location: '',
      color: 'hijau',
    );
    expect(bodies[1]['description'], '[color:hijau]');
    expect(bodies[1]['color'], 'hijau');
    expect(updated.color, 'hijau');
  });

  test('ChatMessage parses reply_to_id and HttpApi.sendMessage includes it', () async {
    late Map<String, dynamic> sentBody;
    final client = MockClient((req) async {
      sentBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'data': {
            'id': 'm2',
            'sender_id': 'u1',
            'sender_name': 'Anggra',
            'content': sentBody['content'],
            'reply_to_id': sentBody['reply_to_id'],
            'created_at': '2026-11-24T15:00:00Z',
            'edited_at': '2026-11-24T15:02:00Z',
          },
        }),
        201,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = HttpApi(
      token: () => 'tok',
      onRefresh: () async => null,
      client: client,
    );
    final msg = await api.sendMessage('ws-1', 'Got it!', replyToId: 'm1');
    expect(sentBody['reply_to_id'], 'm1');
    expect(msg.replyToId, 'm1');
    expect(msg.editedAt, isNotNull);
  });

  test('layoutOverlappingSchedules positions simultaneous and chained schedules side-by-side', () {
    // Non-overlapping events each occupy full width (columnCount == 1).
    final separate = layoutOverlappingSchedules([
      _sched('a', 9, 0, 10, 0),
      _sched('b', 11, 0, 12, 0),
    ]);
    expect(separate.map((e) => (e.schedule.id, e.column, e.columnCount)), [
      ('a', 0, 1),
      ('b', 0, 1),
    ]);

    // Two overlapping events get 2 columns.
    final pair = layoutOverlappingSchedules([
      _sched('a', 10, 0, 11, 0),
      _sched('b', 10, 30, 11, 30),
    ]);
    expect(pair.map((e) => (e.schedule.id, e.column, e.columnCount)), [
      ('a', 0, 2),
      ('b', 1, 2),
    ]);

    // Three overlapping events get 3 distinct columns.
    final triple = layoutOverlappingSchedules([
      _sched('a', 10, 0, 11, 0),
      _sched('b', 10, 0, 11, 0),
      _sched('c', 10, 15, 11, 15),
    ]);
    expect(triple.map((e) => e.column).toSet(), {0, 1, 2});
    expect(triple.every((e) => e.columnCount == 3), isTrue);

    // Chained overlap reuses column 0 when event 'a' ends before 'c' starts.
    final chained = layoutOverlappingSchedules([
      _sched('a', 10, 0, 11, 0),
      _sched('b', 10, 30, 11, 30),
      _sched('c', 11, 0, 12, 0),
    ]);
    expect(chained.map((e) => (e.schedule.id, e.column, e.columnCount)), [
      ('a', 0, 2),
      ('b', 1, 2),
      ('c', 0, 2),
    ]);
  });

  test('chat mentions detect @all/@user, avoid emails, and parse styled segments', () {
    final anggra = Member(
      userId: 'u1',
      displayName: 'Anggra Krishna',
      email: 'anggra@coora.id',
      role: 'owner',
    );
    final art = Member(
      userId: 'u2',
      displayName: 'Art Rumagit',
      email: 'art@coora.id',
      role: 'member',
    );
    expect(memberMentionHandle(anggra), 'anggra.krishna');
    expect(memberMentionHandle(art), 'art.rumagit');

    // Does not trigger inside email address.
    expect(detectActiveMention('mail anggra@co', 14), isNull);

    // Triggers on @ at start or after space.
    final active = detectActiveMention('halo @art', 9);
    expect(active, isNotNull);
    expect(active!.query, 'art');

    final applied = applyMention('halo @art tolong cek', active, 'art.rumagit');
    expect(applied.text, 'halo @art.rumagit tolong cek');
    expect(applied.cursorOffset, 'halo @art.rumagit '.length);

    final segments = parseMentionSegments(
      'Hey @all please ask @art.rumagit and @anggra.krishna (ignore @unknown)',
      knownHandles: {'art.rumagit', 'anggra.krishna'},
      myHandle: 'anggra.krishna',
    );
    expect(
      segments.map((s) => (s.text, s.kind)).toList(),
      [
        ('Hey ', MentionKind.plain),
        ('@all', MentionKind.all),
        (' please ask ', MentionKind.plain),
        ('@art.rumagit', MentionKind.user),
        (' and ', MentionKind.plain),
        ('@anggra.krishna', MentionKind.self),
        (' (ignore @unknown)', MentionKind.plain),
      ],
    );
  });

  test('schedulesIntersectingMarquee selects 24-hour multi-day blocks and shiftSchedules preserves metadata', () {
    final days = [
      for (var i = 0; i < 7; i++) DateTime(2026, 11, 23 + i),
    ];
    final items = [
      Schedule(
        id: 'early',
        workspaceId: 'ws-1',
        title: 'Midnight Deploy',
        startsAt: DateTime(2026, 11, 23, 0, 30),
        endsAt: DateTime(2026, 11, 23, 2, 0),
        color: 'ungu',
      ),
      Schedule(
        id: 'late',
        workspaceId: 'ws-1',
        title: 'Late Sync',
        startsAt: DateTime(2026, 11, 24, 22, 30),
        endsAt: DateTime(2026, 11, 24, 23, 45),
        color: 'hijau',
      ),
      Schedule(
        id: 'mid',
        workspaceId: 'ws-1',
        title: 'Afternoon',
        startsAt: DateTime(2026, 11, 25, 13, 0),
        endsAt: DateTime(2026, 11, 25, 14, 0),
        color: 'biru',
      ),
    ];

    // Grid width 756 => axis 56 + 7 * 100px day columns.
    // Hour height 44 => 0..24h spans 0..1056px.
    final earlyHit = schedulesIntersectingMarquee(
      marquee: const Rect.fromLTWH(70, 20, 40, 60),
      days: days,
      items: items,
      gridWidth: 756,
      hourHeight: 44,
    );
    expect(earlyHit, {'early'});

    final lateHit = schedulesIntersectingMarquee(
      marquee: const Rect.fromLTWH(160, 990, 60, 60),
      days: days,
      items: items,
      gridWidth: 756,
      hourHeight: 44,
    );
    expect(lateHit, {'late'});

    final shifted = shiftSchedules(
      [items[0], items[1]],
      const Duration(days: 1, hours: 1),
    );
    expect(shifted[0].startsAt, DateTime(2026, 11, 24, 1, 30));
    expect(shifted[0].endsAt, DateTime(2026, 11, 24, 3, 0));
    expect(shifted[0].color, 'ungu');
    expect(shifted[1].startsAt, DateTime(2026, 11, 25, 23, 30));
    expect(shifted[1].color, 'hijau');
  });

  test('MentionNotificationStore tracks @all and @user mentions and persists read state', () async {
    L10n.lang = 'en';
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final client = MockClient((req) async {
      if (req.url.path == '/api/v1/auth/google/exchange') {
        return http.Response(
          jsonEncode({
            'data': {
              'access_token': 'acc-1',
              'refresh_token': 'ref-1',
              'user': {
                'id': 'u-me',
                'email': 'anggra.krishna@coora.id',
                'display_name': 'Anggra Krishna',
                'username': 'anggra.k',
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
      return http.Response('not found', 404);
    });
    final api = HttpApi(
      token: () => 'acc-1',
      onRefresh: () async => null,
      client: client,
    );
    final session = Session(prefs, api: api);
    await session.signInWithCode('code-me');

    final handles = userMentionHandles(session.user!);
    expect(handles, containsAll(['anggra.krishna', 'anggra.k']));

    final store = MentionNotificationStore(session);
    await store.ensureLoaded();

    final selfMsg = ChatMessage(
      id: 'm-self',
      senderId: 'u-me',
      senderName: 'Anggra Krishna',
      content: 'Halo @all @anggra.krishna',
      createdAt: DateTime(2026, 11, 24, 10, 0),
    );
    expect(
      detectUserMentionInMessage(
        selfMsg,
        myUserId: 'u-me',
        myHandles: handles,
      ),
      isNull,
    );
    expect(
      store.ingestMessage(
        workspaceId: 'ws-1',
        workspaceName: 'COORA',
        message: selfMsg,
      ),
      isFalse,
    );

    final otherUserMention = ChatMessage(
      id: 'm-other-tag',
      senderId: 'u-art',
      senderName: 'Art Rumagit',
      content: 'Hey @sinta cek dong',
      createdAt: DateTime(2026, 11, 24, 10, 5),
    );
    expect(
      store.ingestMessage(
        workspaceId: 'ws-1',
        workspaceName: 'COORA',
        message: otherUserMention,
      ),
      isFalse,
    );

    final mentionMe = ChatMessage(
      id: 'm-1',
      senderId: 'u-art',
      senderName: 'Art Rumagit',
      content: 'Tolong cek ya @anggra.k',
      createdAt: DateTime(2026, 11, 24, 10, 10),
    );
    expect(
      store.ingestMessage(
        workspaceId: 'ws-1',
        workspaceName: 'COORA',
        message: mentionMe,
      ),
      isTrue,
    );
    // Re-ingesting same message does not re-trigger unread alert.
    expect(
      store.ingestMessage(
        workspaceId: 'ws-1',
        workspaceName: 'COORA',
        message: mentionMe,
      ),
      isFalse,
    );

    final mentionAll = ChatMessage(
      id: 'm-2',
      senderId: 'u-art',
      senderName: 'Art Rumagit',
      content: '@all rapat malam ini jam 8',
      createdAt: DateTime(2026, 11, 24, 10, 15),
    );
    expect(
      store.ingestMessage(
        workspaceId: 'ws-2',
        workspaceName: 'Design',
        message: mentionAll,
      ),
      isTrue,
    );
    expect(store.unreadCount, 2);
    expect(store.items().first.kind, 'chat_mention');
    expect(store.items().first.title, 'Art Rumagit mentioned @all in Design');

    await store.markRead('mention:m-1');
    expect(store.unreadCount, 1);

    // Persisted read state survives a fresh store reload.
    final reloaded = MentionNotificationStore(session);
    await reloaded.ensureLoaded();
    reloaded.ingestMessage(
      workspaceId: 'ws-1',
      workspaceName: 'COORA',
      message: mentionMe,
    );
    reloaded.ingestMessage(
      workspaceId: 'ws-2',
      workspaceName: 'Design',
      message: mentionAll,
    );
    expect(reloaded.unreadCount, 1);

    await reloaded.markWorkspaceRead('ws-2');
    expect(reloaded.unreadCount, 0);

    // Editing away the mention removes the notification cleanly.
    reloaded.ingestMessage(
      workspaceId: 'ws-2',
      workspaceName: 'Design',
      message: mentionAll.copyWith(content: 'Rapat malam ini jam 8'),
    );
    expect(reloaded.items().length, 1);

    reloaded.removeMessage('m-1');
    expect(reloaded.items(), isEmpty);
  });

  test('memberMentionHandle prioritizes username with underscores and syncMembersWithSessionUser updates active member', () {
    final withUsername = Member(
      userId: 'u1',
      displayName: 'Anggra',
      email: 'anggra@gmail.com',
      role: 'owner',
      username: 'anggra_krishna',
    );
    expect(memberMentionHandle(withUsername), 'anggra_krishna');
    expect(
      memberMentionHandles(withUsername),
      containsAll(['anggra_krishna', 'anggra']),
    );

    final cooraAccount = Member(
      userId: 'u2',
      displayName: 'Art Rumagit',
      email: 'art_dev@coora.invalid',
      role: 'member',
    );
    expect(memberMentionHandle(cooraAccount), 'art_dev');
    expect(
      memberMentionHandles(cooraAccount),
      containsAll(['art_dev', 'art.rumagit']),
    );

    final parsedAlias = Member.fromJson({
      'user_id': 'u3',
      'display_name': 'Abilian',
      'email': 'abilian@example.com',
      'role': 'member',
      'user_name': 'abilian_99',
    });
    expect(parsedAlias.username, 'abilian_99');
    expect(memberMentionHandle(parsedAlias), 'abilian_99');

    final staleMe = Member(
      userId: 'u-me',
      displayName: 'Anggra',
      email: 'anggra@gmail.com',
      role: 'owner',
    );
    final updatedSession = User(
      id: 'u-me',
      email: 'anggra@gmail.com',
      displayName: 'Anggra Krishna',
      username: 'anggra_krishna',
      avatarUrl: 'https://cdn.coora.tech/me.png',
    );
    final synced = syncMembersWithSessionUser(
      [staleMe, cooraAccount],
      updatedSession,
    );
    expect(synced[0].displayName, 'Anggra Krishna');
    expect(synced[0].username, 'anggra_krishna');
    expect(memberMentionHandle(synced[0]), 'anggra_krishna');
    expect(synced[1].username, '');

    final uHandles = userMentionHandles(updatedSession);
    expect(uHandles, containsAll(['anggra_krishna', 'anggra.krishna']));
    expect(
      detectUserMentionInMessage(
        ChatMessage(
          id: 'm-und',
          senderId: 'u2',
          senderName: 'Art Rumagit',
          content: 'Halo @anggra_krishna tolong cek',
          createdAt: DateTime(2026, 11, 26, 20, 0),
        ),
        myUserId: 'u-me',
        myHandles: uHandles,
      ),
      MentionKind.self,
    );
  });

  test('receiptFor is read only when every other member read past the message', () {
    final at = DateTime.utc(2026, 11, 27, 10);
    final members = ['me', 'a', 'b'];
    expect(
      receiptFor(messageAt: at, me: 'me', memberIds: members, reads: {}),
      ReceiptState.sent,
    );
    expect(
      receiptFor(
        messageAt: at,
        me: 'me',
        memberIds: members,
        reads: {'a': at.add(const Duration(seconds: 5))},
      ),
      ReceiptState.sent,
    );
    expect(
      receiptFor(
        messageAt: at,
        me: 'me',
        memberIds: members,
        reads: {
          'a': at.add(const Duration(seconds: 5)),
          'b': at,
        },
      ),
      ReceiptState.readByAll,
    );
    expect(
      parseChatReads([
        {'user_id': 'a', 'last_read_at': '2026-11-27T10:00:05Z'},
        {'user_id': '', 'last_read_at': 'x'},
      ]).keys,
      ['a'],
    );
  });
}
