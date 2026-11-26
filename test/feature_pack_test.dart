import 'dart:convert';

import 'package:coora/core/api.dart';
import 'package:coora/core/mention_notifications.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/online_presence.dart';
import 'package:coora/core/session.dart';
import 'package:coora/core/web_media_types.dart';
import 'package:coora/features/chat/chat_attachments.dart';
import 'package:coora/features/chat/chat_mentions.dart';
import 'package:coora/features/files/file_widgets.dart';
import 'package:coora/features/voice/voice_music.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Workspace avatar metadata & models', () {
    test('encodeWorkspaceMeta and decodeWorkspaceMeta round-trip cleanly', () {
      const sampleAvatar = 'data:image/jpeg;base64,/9j/4AAQSkZJRg==';
      final encoded = encodeWorkspaceMeta('  Kelompok TI B  ', sampleAvatar);
      expect(encoded, 'Kelompok TI B\n[avatar:$sampleAvatar]');

      final decoded = decodeWorkspaceMeta(encoded);
      expect(decoded.description, 'Kelompok TI B');
      expect(decoded.avatarUrl, sampleAvatar);

      final cleared = encodeWorkspaceMeta(encoded, '');
      expect(cleared, 'Kelompok TI B');
      expect(decodeWorkspaceMeta(cleared).avatarUrl, isEmpty);
    });

    test('Workspace, WorkspaceSummary, InvitePreview, and Member parse avatars', () {
      const sampleAvatar = 'data:image/jpeg;base64,AAAA';
      final ws = Workspace.fromJson({
        'id': 'w1',
        'name': 'COORA',
        'description': 'Tim produk\n[avatar:$sampleAvatar]',
        'created_by': 'u1',
        'my_role': 'owner',
      });
      expect(ws.description, 'Tim produk');
      expect(ws.avatarUrl, sampleAvatar);

      final sum = WorkspaceSummary.fromJson({
        'id': 'w1',
        'name': 'COORA',
        'description': '[avatar:$sampleAvatar]',
      });
      expect(sum.avatarUrl, sampleAvatar);

      final preview = InvitePreview.fromJson({
        'status': 'valid',
        'valid': true,
        'workspace_name': 'COORA',
        'workspace_description': 'Riset UI\n[avatar:$sampleAvatar]',
      });
      expect(preview.description, 'Riset UI');
      expect(preview.avatarUrl, sampleAvatar);

      final member = Member.fromJson({
        'user_id': 'u1',
        'display_name': 'Anggra',
        'email': 'anggra@example.com',
        'role': 'owner',
        'avatar_url': sampleAvatar,
      });
      expect(member.avatarUrl, sampleAvatar);
    });
  });

  group('Google Workspace files helpers', () {
    test('GoogleFile typeLabel maps Docs, Sheets, Slides, Forms, and Keep', () {
      expect(
        GoogleFile(id: '1', title: 'A', type: 'doc', webViewUrl: '').typeLabel,
        'Google Docs',
      );
      expect(
        GoogleFile(id: '2', title: 'B', type: 'sheet', webViewUrl: '').typeLabel,
        'Google Sheets',
      );
      expect(
        GoogleFile(id: '3', title: 'C', type: 'slide', webViewUrl: '').typeLabel,
        'Google Slides',
      );
      expect(
        GoogleFile(id: '4', title: 'D', type: 'form', webViewUrl: '').typeLabel,
        'Google Forms',
      );
      expect(
        GoogleFile(id: '5', title: 'E', type: 'keep', webViewUrl: '').typeLabel,
        'Google Keep',
      );
    });

    test('parseExtraGoogleWorkspaceUrl detects Forms and Keep links', () {
      final formEdit = parseExtraGoogleWorkspaceUrl(
        'https://docs.google.com/forms/d/1AbCDefGhIJkLM/edit',
        fallbackTitle: 'Survey UX',
      );
      expect(formEdit, isNotNull);
      expect(formEdit!.type, 'form');
      expect(formEdit.title, 'Survey UX');
      expect(
        formEdit.previewUrl,
        'https://docs.google.com/forms/d/1AbCDefGhIJkLM/viewform?embedded=true',
      );

      final formPublic = parseExtraGoogleWorkspaceUrl(
        'https://docs.google.com/forms/d/e/1FAIpQLSeExample/viewform',
      );
      expect(formPublic, isNotNull);
      expect(formPublic!.type, 'form');
      expect(formPublic.embedUrl, isEmpty);
      expect(
        formPublic.previewUrl,
        'https://docs.google.com/forms/d/e/1FAIpQLSeExample/viewform?embedded=true',
      );

      final shortForm = parseExtraGoogleWorkspaceUrl(
        'https://forms.gle/abc123XYZ',
      );
      expect(shortForm, isNotNull);
      expect(shortForm!.type, 'form');

      final keep = parseExtraGoogleWorkspaceUrl(
        'https://keep.google.com/#NOTE/note123',
        fallbackTitle: 'Sprint Ideas',
      );
      expect(keep, isNotNull);
      expect(keep!.type, 'keep');
      expect(keep.title, 'Sprint Ideas');
      expect(keep.embedUrl, isEmpty);

      expect(
        parseExtraGoogleWorkspaceUrl('https://docs.google.com/document/d/abc/edit'),
        isNull,
      );
    });

    test('sortWorkspaceFiles keeps pinned items at top in original order', () {
      final files = [
        GoogleFile(id: 'f1', title: 'Doc 1', type: 'doc', webViewUrl: ''),
        GoogleFile(id: 'f2', title: 'Sheet 2', type: 'sheet', webViewUrl: ''),
        GoogleFile(id: 'f3', title: 'Keep 3', type: 'keep', webViewUrl: ''),
        GoogleFile(id: 'f4', title: 'Form 4', type: 'form', webViewUrl: ''),
      ];
      final sorted = sortWorkspaceFiles(files, {'f4', 'f2'});
      expect(sorted.map((f) => f.id).toList(), ['f2', 'f4', 'f1', 'f3']);
    });
  });

  group('YouTube Music URL parser', () {
    test('parses music.youtube.com, youtube.com, youtu.be, and playlists', () {
      final ytMusic = parseYouTubeMusicInput(
        'https://music.youtube.com/watch?v=jfKfPfyJRdk',
        customTitle: 'Study Lofi',
      );
      expect(ytMusic, isNotNull);
      expect(ytMusic!.id, 'jfKfPfyJRdk');
      expect(ytMusic.title, 'Study Lofi');
      expect(
        ytMusic.embedUrl,
        'https://www.youtube.com/embed/jfKfPfyJRdk?autoplay=1&rel=0',
      );

      final shortUrl = parseYouTubeMusicInput('https://youtu.be/4xDzrJKXOOY');
      expect(shortUrl, isNotNull);
      expect(shortUrl!.id, '4xDzrJKXOOY');

      final playlist = parseYouTubeMusicInput(
        'https://music.youtube.com/playlist?list=PL1234567890',
      );
      expect(playlist, isNotNull);
      expect(playlist!.isPlaylist, isTrue);
      expect(
        playlist.embedUrl,
        'https://www.youtube.com/embed/videoseries?list=PL1234567890&autoplay=1&rel=0',
      );

      expect(parseYouTubeMusicInput('https://example.com/watch?v=jfKfPfyJRdk'), isNull);
    });

    test('youtubeMusicSearchUrl encodes song title search queries cleanly', () {
      expect(youtubeMusicSearchUrl('   '), isNull);
      expect(
        youtubeMusicSearchUrl('nadin amizah bertaut'),
        'https://music.youtube.com/search?q=nadin+amizah+bertaut',
      );
    });

    test('recordRecentTrack starts empty, dedupes newest-first, and enforces cap', () {
      final t1 = VoiceTrack(
        id: 'aaaaaaaaaaa',
        title: 'Track 1',
        sourceUrl: 'https://music.youtube.com/watch?v=aaaaaaaaaaa',
        embedUrl: 'https://www.youtube.com/embed/aaaaaaaaaaa?autoplay=1&rel=0',
      );
      final t2 = VoiceTrack(
        id: 'bbbbbbbbbbb',
        title: 'Track 2',
        sourceUrl: 'https://music.youtube.com/watch?v=bbbbbbbbbbb',
        embedUrl: 'https://www.youtube.com/embed/bbbbbbbbbbb?autoplay=1&rel=0',
      );
      final t3 = VoiceTrack(
        id: 'ccccccccccc',
        title: 'Track 3',
        sourceUrl: 'https://music.youtube.com/watch?v=ccccccccccc',
        embedUrl: 'https://www.youtube.com/embed/ccccccccccc?autoplay=1&rel=0',
      );

      var recent = <VoiceTrack>[];
      expect(recent, isEmpty);

      recent = recordRecentTrack(recent, t1, maxItems: 2);
      recent = recordRecentTrack(recent, t2, maxItems: 2);
      expect(recent.map((e) => e.id).toList(), ['bbbbbbbbbbb', 'aaaaaaaaaaa']);

      recent = recordRecentTrack(recent, t1, maxItems: 2);
      expect(recent.map((e) => e.id).toList(), ['aaaaaaaaaaa', 'bbbbbbbbbbb']);

      recent = recordRecentTrack(recent, t3, maxItems: 2);
      expect(recent.map((e) => e.id).toList(), ['ccccccccccc', 'aaaaaaaaaaa']);
    });

    test('VoiceJamState computes elapsed position when playing and pauses cleanly', () {
      final track = parseYouTubeMusicInput(
        'https://music.youtube.com/watch?v=jfKfPfyJRdk',
      )!;
      final t0 = DateTime.utc(2026, 11, 25, 10, 0, 0);
      final playing = VoiceJamState(
        track: track,
        queue: [track],
        playing: true,
        positionSec: 12,
        updatedAtMs: t0.millisecondsSinceEpoch,
        hostId: 'u1',
        hostName: 'Anggra',
        revision: 1,
      );
      expect(
        playing.currentPositionSec(now: t0.add(const Duration(seconds: 9, milliseconds: 800))),
        21,
      );
      expect(
        playing.currentPositionSec(now: t0.subtract(const Duration(seconds: 3))),
        12,
      );

      final paused = playing.copyWith(playing: false, positionSec: 25);
      expect(
        paused.currentPositionSec(now: t0.add(const Duration(seconds: 30))),
        25,
      );
    });

    test('encodeJamPacket & parseJamPacket round-trip state, request, and stop packets', () {
      final track = parseYouTubeMusicInput(
        'https://music.youtube.com/watch?v=jfKfPfyJRdk',
        customTitle: 'Focus Beat',
      )!;
      final state = VoiceJamState(
        track: track,
        queue: [track],
        playing: true,
        positionSec: 42,
        updatedAtMs: 1700000000000,
        hostId: 'u1',
        hostName: 'Anggra',
        revision: 3,
      );

      final statePkt = parseJamPacket(encodeJamPacket('jam.state', state: state));
      expect(statePkt, isNotNull);
      expect(statePkt!.type, 'jam.state');
      expect(statePkt.state?.track?.title, 'Focus Beat');
      expect(statePkt.state?.positionSec, 42);
      expect(statePkt.state?.hostName, 'Anggra');
      expect(statePkt.state?.revision, 3);

      final reqPkt = parseJamPacket(encodeJamPacket('jam.request'));
      expect(reqPkt, isNotNull);
      expect(reqPkt!.type, 'jam.request');
      expect(reqPkt.state, isNull);

      final stopPkt = parseJamPacket(encodeJamPacket('jam.stop'));
      expect(stopPkt, isNotNull);
      expect(stopPkt!.type, 'jam.stop');

      expect(parseJamPacket('not-json'), isNull);
      expect(parseJamPacket('{"type":"jam.unknown"}'), isNull);
      expect(parseJamPacket('{"type":"jam.state"}'), isNull);
    });

    test('buildSyncedEmbedUrl adds enablejsapi, start offset, mute, and origin safely', () {
      final video = parseYouTubeMusicInput(
        'https://music.youtube.com/watch?v=jfKfPfyJRdk',
      )!;
      final synced = Uri.parse(
        buildSyncedEmbedUrl(
          video,
          startSeconds: 65,
          autoplay: true,
          mute: true,
          origin: 'https://www.coora.tech',
        ),
      );
      expect(synced.queryParameters['enablejsapi'], '1');
      expect(synced.queryParameters['rel'], '0');
      expect(synced.queryParameters['autoplay'], '1');
      expect(synced.queryParameters['mute'], '1');
      expect(synced.queryParameters['start'], '65');
      expect(synced.queryParameters['origin'], 'https://www.coora.tech');

      final playlist = parseYouTubeMusicInput(
        'https://music.youtube.com/playlist?list=PL1234567890',
      )!;
      final syncedList = Uri.parse(
        buildSyncedEmbedUrl(
          playlist,
          startSeconds: 30,
          autoplay: false,
          mute: false,
        ),
      );
      expect(syncedList.queryParameters['enablejsapi'], '1');
      expect(syncedList.queryParameters['autoplay'], '0');
      expect(syncedList.queryParameters['mute'], '0');
      expect(syncedList.queryParameters.containsKey('start'), isFalse);
    });

    test('parses playlistId, hasPlaylist, isPurePlaylist, and builds oEmbed URLs', () {
      final single = parseYouTubeMusicInput('https://youtu.be/jfKfPfyJRdk')!;
      expect(single.playlistId, '');
      expect(single.hasPlaylist, isFalse);
      expect(single.isPurePlaylist, isFalse);
      expect(
        youtubeOEmbedUrl(single),
        'https://www.youtube.com/oembed?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DjfKfPfyJRdk&format=json',
      );

      final purePlaylist = parseYouTubeMusicInput(
        'https://music.youtube.com/playlist?list=PL4fGSI1pDJn6puJdseH2Rt9sMvt9E2M4i',
      )!;
      expect(purePlaylist.playlistId, 'PL4fGSI1pDJn6puJdseH2Rt9sMvt9E2M4i');
      expect(purePlaylist.hasPlaylist, isTrue);
      expect(purePlaylist.isPurePlaylist, isTrue);
      expect(
        youtubeOEmbedUrl(purePlaylist),
        'https://www.youtube.com/oembed?url=https%3A%2F%2Fwww.youtube.com%2Fplaylist%3Flist%3DPL4fGSI1pDJn6puJdseH2Rt9sMvt9E2M4i&format=json',
      );

      final watchInList = parseYouTubeMusicInput(
        'https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=PL4fGSI1pDJn6puJdseH2Rt9sMvt9E2M4i',
      )!;
      expect(watchInList.id, 'dQw4w9WgXcQ');
      expect(watchInList.playlistId, 'PL4fGSI1pDJn6puJdseH2Rt9sMvt9E2M4i');
      expect(watchInList.hasPlaylist, isTrue);
      expect(watchInList.isPurePlaylist, isFalse);
      expect(sameVoiceTrack(watchInList, voiceTrackFromVideoId('dQw4w9WgXcQ')), isTrue);
      expect(sameVoiceTrack(purePlaylist, voiceTrackFromVideoId('dQw4w9WgXcQ')), isFalse);
    });

    test('parseYouTubeOEmbedTitle formats titles cleanly and handles html fallback & entities', () {
      expect(
        parseYouTubeOEmbedTitle({
          'title': 'Never Gonna Give You Up',
          'author_name': 'Rick Astley - Topic',
        }),
        'Never Gonna Give You Up — Rick Astley',
      );
      expect(
        parseYouTubeOEmbedTitle({
          'title': 'Rick Astley - Never Gonna Give You Up (Official Video)',
          'author_name': 'Rick Astley',
        }),
        'Rick Astley - Never Gonna Give You Up (Official Video)',
      );
      expect(
        parseYouTubeOEmbedTitle({
          'author_name': 'Lofi Girl',
          'html':
              '<iframe src="https://www.youtube.com/embed/jfKfPfyJRdk" title="Tom &amp; Jerry &#39;Chill&#x27; &quot;Mix&quot;"></iframe>',
        }),
        'Tom & Jerry \'Chill\' "Mix" — Lofi Girl',
      );
      expect(isFallbackTrackTitle(''), isTrue);
      expect(isFallbackTrackTitle('YouTube Music'), isTrue);
      expect(isFallbackTrackTitle('YouTube Music Playlist'), isTrue);
      expect(isFallbackTrackTitle('YouTube Music (jfKfPfyJRdk)'), isTrue);
      expect(isFallbackTrackTitle('Never Gonna Give You Up'), isFalse);
    });

    test('expandPlaylistInQueue replaces playlist in-place, dedupes, preserves titles, and caps size', () {
      final beforeTrack = voiceTrackFromVideoId('11111111111', title: 'Intro Song');
      final dupExisting = voiceTrackFromVideoId('bbbbbbbbbbb', title: 'Track B Custom');
      final purePlaylist = parseYouTubeMusicInput(
        'https://music.youtube.com/playlist?list=PL1234567890',
      )!;
      final afterTrack = voiceTrackFromVideoId('99999999999', title: 'Outro Song');

      final expanded = expandPlaylistInQueue(
        [beforeTrack, purePlaylist, afterTrack, dupExisting],
        purePlaylist,
        ['aaaaaaaaaaa', 'bbbbbbbbbbb', 'invalid-id', 'aaaaaaaaaaa', 'ccccccccccc'],
        activeVideoId: 'bbbbbbbbbbb',
        maxTracks: 10,
      );

      expect(expanded.activeTrack.id, 'bbbbbbbbbbb');
      expect(expanded.activeTrack.title, 'Track B Custom');
      expect(
        expanded.queue.map((t) => t.id).toList(),
        ['11111111111', 'aaaaaaaaaaa', 'bbbbbbbbbbb', 'ccccccccccc', '99999999999'],
      );

      final watchInList = parseYouTubeMusicInput(
        'https://www.youtube.com/watch?v=eeeeeeeeeee&list=PL9876543210',
      )!;
      final capped = expandPlaylistInQueue(
        [watchInList],
        watchInList,
        ['ddddddddddd', 'fffffffffff', 'ggggggggggg'],
        activeVideoId: 'eeeeeeeeeee',
        activeTitle: 'Picked Track E',
        maxTracks: 2,
      );
      expect(capped.expandedTracks.length, 2);
      expect(capped.activeTrack.id, 'eeeeeeeeeee');
      expect(capped.activeTrack.title, 'Picked Track E');
      expect(capped.queue.map((t) => t.id).toList(), ['ddddddddddd', 'eeeeeeeeeee']);
    });
  });

  group('Chat attachments & mention safety', () {
    test('encodes and parses image, audio, and file payloads even with ]] in filename', () {
      const att = ChatAttachment(
        kind: ChatAttachmentKind.file,
        name: 'notes[v2]].pdf',
        mimeType: 'application/pdf',
        sizeBytes: 2048,
        dataUrl: 'data:application/pdf;base64,JVBERi0=',
      );
      final encoded = encodeChatAttachment(att, caption: 'Tolong cek @anggra ya');
      final parsed = parseChatAttachment(encoded);
      expect(parsed.attachment, isNotNull);
      expect(parsed.attachment!.kind, ChatAttachmentKind.file);
      expect(parsed.attachment!.name, 'notes[v2]].pdf');
      expect(parsed.caption, 'Tolong cek @anggra ya');
      expect(chatMessagePreviewText(encoded), 'notes[v2]].pdf: Tolong cek @anggra ya');

      const vn = ChatAttachment(
        kind: ChatAttachmentKind.audio,
        name: 'voice-note.webm',
        mimeType: 'audio/webm',
        sizeBytes: 4096,
        durationSeconds: 14,
        dataUrl: 'data:audio/webm;base64,GkXf',
      );
      final vnEncoded = encodeChatAttachment(vn);
      expect(chatMessagePreviewText(vnEncoded), contains('0:14'));
    });

    test('detectUserMentionInMessage inspects caption only, not base64 payload', () {
      final msgNoCaption = ChatMessage(
        id: 'm1',
        senderId: 'u2',
        senderName: 'Art',
        content: encodeChatAttachment(
          const ChatAttachment(
            kind: ChatAttachmentKind.image,
            name: '@all.png',
            mimeType: 'image/jpeg',
            sizeBytes: 100,
            dataUrl: 'data:image/jpeg;base64,AAAA@all',
          ),
        ),
        createdAt: DateTime.now(),
      );
      expect(
        detectUserMentionInMessage(
          msgNoCaption,
          myUserId: 'u1',
          myHandles: {'anggra'},
        ),
        isNull,
      );

      final msgWithCaption = ChatMessage(
        id: 'm2',
        senderId: 'u2',
        senderName: 'Art',
        content: encodeChatAttachment(
          const ChatAttachment(
            kind: ChatAttachmentKind.image,
            name: 'foto.jpg',
            mimeType: 'image/jpeg',
            sizeBytes: 100,
            dataUrl: 'data:image/jpeg;base64,AAAA',
          ),
          caption: 'cek desain ini @anggra',
        ),
        createdAt: DateTime.now(),
      );
      expect(
        detectUserMentionInMessage(
          msgWithCaption,
          myUserId: 'u1',
          myHandles: {'anggra'},
        ),
        MentionKind.self,
      );
    });
  });

  group('File logo & avatar widgets', () {
    testWidgets('GoogleFileLogo and Avatar/WorkspaceMark fallback render cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                GoogleFileLogo(type: 'doc'),
                GoogleFileLogo(type: 'sheet'),
                GoogleFileLogo(type: 'slide'),
                GoogleFileLogo(type: 'form'),
                GoogleFileLogo(type: 'keep'),
                Avatar('Anggra Krishna', url: ''),
                WorkspaceMark('COORA', url: ''),
              ],
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('google-logo-doc')), findsOneWidget);
      expect(find.byKey(const ValueKey('google-logo-sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('google-logo-slide')), findsOneWidget);
      expect(find.byKey(const ValueKey('google-logo-form')), findsOneWidget);
      expect(find.byKey(const ValueKey('google-logo-keep')), findsOneWidget);
      expect(find.text('AK'), findsOneWidget);
      expect(find.text('C'), findsOneWidget);
    });
  });

  group('Username cooldown, OnlinePresenceStore, image crop & emoji picker', () {
    test('username cooldown & workspace uniqueness helpers enforce 7d limit', () {
      final t0 = DateTime.utc(2026, 11, 20, 12);
      expect(
        usernameCooldownRemaining(t0, now: DateTime.utc(2026, 11, 22, 12)),
        const Duration(days: 5),
      );
      expect(
        usernameCooldownRemaining(t0, now: DateTime.utc(2026, 11, 27, 12)),
        isNull,
      );
      expect(
        formatUsernameCooldown(const Duration(days: 3, hours: 4)),
        anyOf('3 hari 4 jam', '3d 4h'),
      );

      final members = [
        Member(
          userId: 'u1',
          displayName: 'Anggra',
          email: 'anggra@coora.id',
          role: 'owner',
          username: 'anggra.k',
        ),
        Member(
          userId: 'u2',
          displayName: 'Art',
          email: 'art_dev@coora.id',
          role: 'member',
        ),
      ];
      expect(
        isUsernameTakenByOther('anggra.k', myUserId: 'u1', members: members),
        isFalse,
      );
      expect(
        isUsernameTakenByOther('art_dev', myUserId: 'u1', members: members),
        isTrue,
      );
      expect(
        isUsernameTakenByOther('anggra.k', myUserId: 'u2', members: members),
        isTrue,
      );
    });

    test('OnlinePresenceStore tracks ws.connected, presence.updated, and clear', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final session = Session(prefs);
      session.user = User(id: 'u1', email: 'u1@coora.id', displayName: 'Anggra');

      final store = OnlinePresenceStore(session);
      expect(store.isOnline('w1', 'u1'), isTrue);
      expect(store.isOnline('w1', 'u2'), isFalse);

      expect(
        store.applyRealtimeEvent('w1', 'ws.connected', {
          'online_user_ids': ['u1', 'u2'],
        }),
        isTrue,
      );
      expect(store.isOnline('w1', 'u2'), isTrue);
      expect(store.onlineCount('w1', ['u1', 'u2', 'u3']), 2);

      expect(
        store.applyRealtimeEvent('w1', 'presence.updated', {
          'online_user_ids': ['u3'],
        }),
        isTrue,
      );
      expect(store.isOnline('w1', 'u2'), isFalse);
      expect(store.isOnline('w1', 'u3'), isTrue);

      store.clear();
      expect(store.isOnline('w1', 'u3'), isFalse);
    });

    test('computeSquareCropRect handles zoom and pan bounds safely', () {
      final centered = computeSquareCropRect(
        imageWidth: 1000,
        imageHeight: 500,
        viewportSize: 200,
        scale: 1.0,
        offsetX: 0,
        offsetY: 0,
      );
      expect(centered.x, closeTo(250.0, 0.01));
      expect(centered.y, closeTo(0.0, 0.01));
      expect(centered.size, closeTo(500.0, 0.01));

      final zoomed = computeSquareCropRect(
        imageWidth: 800,
        imageHeight: 800,
        viewportSize: 200,
        scale: 2.0,
        offsetX: 500,
        offsetY: -500,
      );
      expect(zoomed.x, closeTo(0.0, 0.01));
      expect(zoomed.y, closeTo(400.0, 0.01));
      expect(zoomed.size, closeTo(400.0, 0.01));
    });

    test('kChatEmojiCategories provides 7 standard categories with iconKeys', () {
      expect(kChatEmojiCategories.length, 7);
      expect(
        kChatEmojiCategories.map((c) => c.iconKey).toSet().length,
        7,
      );
      for (final c in kChatEmojiCategories) {
        expect(c.emojis, isNotEmpty);
        expect(c.label, isNotEmpty);
      }
    });

    test('Session.updateAvatar stores data URL locally on 400 and enforces 7d username cooldown', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final client = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final av = body['avatar_url'] as String?;
        if (av != null && av.startsWith('data:')) {
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'validation_failed',
                'message': 'avatar_url must be an http(s) URL',
              },
            }),
            400,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({
            'data': {
              'id': 'u1',
              'email': 'u1@coora.id',
              'display_name': body['display_name'] ?? 'Anggra',
              'username': body['username'] ?? 'anggra.k',
              'avatar_url': av ?? '',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final session = Session(
        prefs,
        api: HttpApi(
          token: () => 'tok',
          onRefresh: () async => null,
          client: client,
        ),
      );
      session.user = User(id: 'u1', email: 'u1@coora.id', displayName: 'Anggra');

      const dataUri = 'data:image/jpeg;base64,/9j/4AAQ';
      final synced = await session.updateAvatar(dataUri);
      expect(synced, isFalse);
      expect(session.user?.avatarUrl, dataUri);

      await session.completeProfile(
        displayName: 'Anggra Krishna',
        username: 'anggra.k',
      );
      expect(session.user?.username, 'anggra.k');
      expect(session.usernameCooldownLeft, isNotNull);

      expect(
        () => session.completeProfile(
          displayName: 'Anggra Krishna',
          username: 'anggra.new',
        ),
        throwsA(
          isA<ApiError>().having((e) => e.code, 'code', 'username_cooldown'),
        ),
      );
    });

    test('Session.updateAvatar("") clears persisted/server photo across Session.load', () async {
      SharedPreferences.setMockInitialValues({
        'coora.access': 'tok',
        'coora.user': jsonEncode({
          'id': 'u1',
          'email': 'u1@coora.id',
          'display_name': 'Anggra',
          'avatar_url': 'https://lh3.googleusercontent.com/avatar.jpg',
        }),
      });
      final api = HttpApi(
        token: () => 'tok',
        onRefresh: () async => null,
        client: MockClient((_) async => http.Response(
          jsonEncode({
            'data': {
              'id': 'u1',
              'email': 'u1@coora.id',
              'display_name': 'Anggra',
              // Simulasikan server masih mengembalikan foto Google lama.
              'avatar_url': 'https://lh3.googleusercontent.com/avatar.jpg',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        )),
      );
      final loaded = await Session.load(api: api);
      expect(loaded.user?.avatarUrl, 'https://lh3.googleusercontent.com/avatar.jpg');

      await loaded.updateAvatar('');
      expect(loaded.user?.avatarUrl, isEmpty);

      final reloaded = await Session.load(api: api);
      expect(reloaded.user?.avatarUrl, isEmpty);
    });
  });
}
