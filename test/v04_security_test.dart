import 'dart:convert';
import 'dart:typed_data';

import 'package:coora/core/api.dart';
import 'package:coora/core/home_store.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/notification_chime.dart';
import 'package:coora/core/pkce.dart';
import 'package:coora/core/session.dart';
import 'package:coora/core/web_push_types.dart';
import 'package:coora/features/calendar/schedule_layout.dart';
import 'package:coora/features/chat/chat_attachments.dart';
import 'package:coora/features/files/files_keepalive.dart';
import 'package:coora/features/voice/voice_music.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('PKCE S256 matches RFC 7636 vector and generatePkceVerifier produces valid output', () {
    const vector = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
    expect(
      computePkceChallengeS256(vector),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );

    final verifier = generatePkceVerifier();
    expect(verifier.length, 43);
    expect(verifier.contains('='), isFalse);
    expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(verifier), isTrue);
    expect(computePkceChallengeS256(verifier).contains('='), isFalse);
  });

  test('googleLoginStartUrl includes PKCE S256 challenge parameters', () {
    final url = googleLoginStartUrl(
      redirectTo: 'https://www.coora.tech/auth/callback',
      codeChallenge: 'challenge-123',
    );
    final uri = Uri.parse(url);
    expect(uri.path, '/api/v1/auth/google/start');
    expect(uri.queryParameters['redirect_to'], 'https://www.coora.tech/auth/callback');
    expect(uri.queryParameters['code_challenge'], 'challenge-123');
    expect(uri.queryParameters['code_challenge_method'], 'S256');
  });

  test('HttpApi.exchange sends code_verifier when provided', () async {
    late http.Request captured;
    final client = MockClient((req) async {
      captured = req;
      return http.Response(
        jsonEncode({
          'data': {
            'access_token': 'acc-pkce',
            'refresh_token': 'ref-pkce',
            'user': {
              'id': 'u-pkce',
              'email': 'pkce@coora.tech',
              'display_name': 'PKCE User',
            },
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = HttpApi(
      token: () => null,
      onRefresh: () async => null,
      client: client,
    );
    final res = await api.exchange('code-abc', codeVerifier: 'verifier-xyz');
    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/auth/google/exchange');
    expect(jsonDecode(captured.body), {
      'code': 'code-abc',
      'code_verifier': 'verifier-xyz',
    });
    expect(res.accessToken, 'acc-pkce');
  });

  test('HttpApi.googleAuthUrl posts /google/oauth/ticket and resolves start_url', () async {
    late http.Request captured;
    final client = MockClient((req) async {
      captured = req;
      return http.Response(
        jsonEncode({
          'data': {
            'ticket': 't-google-1',
            'start_url': '/api/v1/google/oauth/start?ticket=t-google-1',
            'expires_in': 120,
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = HttpApi(
      token: () => 'acc-1',
      onRefresh: () async => null,
      client: client,
    );
    final url = await api.googleAuthUrl();
    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/google/oauth/ticket');
    expect(captured.headers['Authorization'], 'Bearer acc-1');
    expect(
      url,
      Uri.parse(apiBase)
          .resolve('/api/v1/google/oauth/start?ticket=t-google-1')
          .toString(),
    );
  });

  test('HttpApi.wsTicket posts /auth/ws-ticket and returns one-time ticket', () async {
    late http.Request captured;
    final client = MockClient((req) async {
      captured = req;
      return http.Response(
        jsonEncode({
          'data': {'ticket': 'ws-tick-99', 'expires_in': 30},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = HttpApi(
      token: () => 'acc-ws',
      onRefresh: () async => null,
      client: client,
    );
    final ticket = await api.wsTicket();
    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/auth/ws-ticket');
    expect(captured.headers['Authorization'], 'Bearer acc-ws');
    expect(ticket, 'ws-tick-99');
  });

  test('HttpApi.deleteAccount sends confirm_email and Session clears all coora.* keys', () async {
    SharedPreferences.setMockInitialValues({
      'coora.pref.dark_mode': true,
      'coora.pending_invite': 'inv-secret',
    });
    final prefs = await SharedPreferences.getInstance();
    late http.Request captured;
    final client = MockClient((req) async {
      captured = req;
      if (req.url.path == '/api/v1/auth/login') {
        return http.Response(
          jsonEncode({
            'data': {
              'access_token': 'acc-del',
              'refresh_token': 'ref-del',
              'user': {
                'id': 'u-1',
                'email': 'del@coora.id',
                'display_name': 'Del User',
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.url.path == '/api/v1/auth/me' && req.method == 'DELETE') {
        return http.Response('{"data":{"deleted":true}}', 200);
      }
      return http.Response('not found', 404);
    });

    late Session session;
    final api = HttpApi(
      token: () => session.accessToken,
      onRefresh: () async => null,
      client: client,
    );
    session = Session(prefs, api: api);
    await session.signIn('deluser', 'secret');
    expect(session.pendingInvite, 'inv-secret');

    await session.deleteAccount();
    expect(captured.method, 'DELETE');
    expect(captured.url.path, '/api/v1/auth/me');
    expect(jsonDecode(captured.body), {'confirm_email': 'del@coora.id'});
    expect(session.isSignedIn, isFalse);
    expect(session.pendingInvite, isNull);
    expect(
      prefs.getKeys().where((k) => k.startsWith('coora.')),
      isEmpty,
    );
  });

  test('Session.signOut clears pending_invite and Session.load survives corrupted user JSON', () async {
    SharedPreferences.setMockInitialValues({
      'coora.access': 'acc-bad',
      'coora.refresh': 'ref-bad',
      'coora.user': '{corrupt-json',
    });
    final corruptSession = await Session.load();
    expect(corruptSession.isSignedIn, isFalse);
    expect(corruptSession.accessToken, isNull);

    SharedPreferences.setMockInitialValues({
      'coora.access': 'acc-ok',
      'coora.refresh': 'ref-ok',
      'coora.user': jsonEncode({'id': 'u1', 'email': 'u1@coora.id', 'display_name': 'U1'}),
      'coora.pending_invite': 'tok-123',
    });
    final prefs = await SharedPreferences.getInstance();
    final api = HttpApi(
      token: () => 'acc-ok',
      onRefresh: () async => null,
      client: MockClient((_) async => http.Response('{"data":{"logged_out":true}}', 200)),
    );
    final session = await Session.load(api: api);
    expect(session.isSignedIn, isTrue);
    expect(session.pendingInvite, 'tok-123');
    await session.signOut();
    expect(session.isSignedIn, isFalse);
    expect(prefs.containsKey('coora.pending_invite'), isFalse);
  });

  test('HttpApi.sendAttachmentMessage sends multipart upload and ChatMessage parses flat & nested attachments', () async {
    late http.BaseRequest captured;
    final client = MockClient.streaming((req, stream) async {
      captured = req;
      final bodyBytes = await stream.toBytes();
      final bodyText = utf8.decode(bodyBytes, allowMalformed: true);
      expect(bodyText, contains('name="file"'));
      expect(bodyText, contains('filename="photo.jpg"'));
      expect(bodyText, contains('Halo caption'));
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            jsonEncode({
              'data': {
                'id': 'msg-1',
                'sender_id': 'u-1',
                'sender_name': 'Anggra',
                'message_type': 'image',
                'content': 'Halo caption',
                'attachment_id': 'att-1',
                'attachment_url': '/api/v1/workspaces/ws-1/attachments/att-1',
                'attachment_name': 'photo.jpg',
                'attachment_mime': 'image/jpeg',
                'attachment_size': 1234,
                'created_at': '2026-11-26T05:00:00Z',
              },
            }),
          ),
        ),
        201,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = HttpApi(
      token: () => 'acc-1',
      onRefresh: () async => null,
      client: client,
    );
    final msg = await api.sendAttachmentMessage(
      'ws-1',
      bytes: Uint8List.fromList([1, 2, 3, 4]),
      fileName: 'photo.jpg',
      mimeType: 'image/jpeg',
      caption: 'Halo caption',
    );
    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/workspaces/ws-1/messages/attachment');
    expect(captured.headers['Authorization'], 'Bearer acc-1');
    expect(msg.messageType, 'image');
    expect(msg.attachment?.id, 'att-1');
    expect(msg.attachment?.kind, 'image');
    expect(msg.attachment?.fileName, 'photo.jpg');
    expect(msg.attachment?.sizeBytes, 1234);

    final nestedVoice = ChatMessage.fromJson({
      'id': 'msg-2',
      'sender_id': 'u-2',
      'sender_name': 'Bagus',
      'message_type': 'voice_note',
      'content': '',
      'voice_note': {
        'id': 'vn-7',
        'file_url': '/api/v1/workspaces/ws-1/voice-notes/vn-7',
        'mime_type': 'audio/webm',
        'size_bytes': 4096,
        'duration_seconds': 18,
      },
      'created_at': '2026-11-26T05:01:00Z',
    });
    expect(nestedVoice.attachment?.id, 'vn-7');
    expect(nestedVoice.attachment?.kind, 'audio');
    expect(nestedVoice.attachment?.isVoiceNote, isTrue);
    expect(nestedVoice.attachment?.durationSeconds, 18);
  });

  test('isAllowedGoogleEmbedUrl and isAllowedExternalUrl enforce strict scheme and host allowlists', () {
    expect(isAllowedGoogleEmbedUrl('https://docs.google.com/document/d/abc/edit'), isTrue);
    expect(isAllowedGoogleEmbedUrl('https://drive.google.com/file/d/abc/preview'), isTrue);
    expect(isAllowedGoogleEmbedUrl('http://docs.google.com/document/d/abc/edit'), isFalse);
    expect(isAllowedGoogleEmbedUrl('https://docs.google.com.evil.com/doc'), isFalse);
    expect(isAllowedGoogleEmbedUrl('javascript:alert(1)'), isFalse);
    expect(isAllowedGoogleEmbedUrl('https://evil.example/frame'), isFalse);

    expect(isAllowedExternalUrl('https://keep.google.com/'), isTrue);
    expect(isAllowedExternalUrl('http://localhost:3000'), isTrue);
    expect(isAllowedExternalUrl('javascript:alert(1)'), isFalse);
    expect(isAllowedExternalUrl('data:text/html,<script>1</script>'), isFalse);
    expect(isAllowedExternalUrl(''), isFalse);
  });

  test('KeepAliveWorkspaceStore.clear empties ids and notifies listeners', () {
    final store = KeepAliveWorkspaceStore(maxWorkspaces: 4);
    var calls = 0;
    store.addListener(() => calls++);
    store.touch('w1');
    store.touch('w2');
    expect(store.ids, ['w1', 'w2']);
    expect(calls, 2);

    store.clear();
    expect(store.ids, isEmpty);
    expect(calls, 3);
  });

  test('VoiceJamState anchors live elapsed time to localAnchorMs to prevent clock skew', () {
    const track = VoiceTrack(
      id: 'dQw4w9WgXcQ',
      title: 'Test Track',
      sourceUrl: 'https://youtu.be/dQw4w9WgXcQ',
      embedUrl: 'https://www.youtube.com/embed/dQw4w9WgXcQ',
    );
    final now = DateTime.fromMillisecondsSinceEpoch(1700000100000);

    // Even if remote updatedAtMs is 60s ahead due to OS clock skew, localAnchorMs drives playback time.
    final skewedState = VoiceJamState(
      track: track,
      playing: true,
      positionSec: 10,
      exactPositionSec: 10.0,
      updatedAtMs: now.millisecondsSinceEpoch + 60000,
      localAnchorMs: now.millisecondsSinceEpoch - 3500,
    );
    expect(skewedState.currentPositionExactSec(now: now), closeTo(13.5, 1e-6));
    expect(skewedState.currentPositionSec(now: now), 13);

    // Legacy localAnchorMs == 0 falls back cleanly to updatedAtMs.
    final legacyState = VoiceJamState(
      track: track,
      playing: true,
      positionSec: 20,
      updatedAtMs: now.millisecondsSinceEpoch - 5000,
    );
    expect(legacyState.currentPositionExactSec(now: now), closeTo(25.0, 1e-6));
    expect(legacyState.currentPositionSec(now: now), 25);

    // Paused state stays frozen at exactPositionSec.
    final pausedState = skewedState.copyWith(playing: false);
    expect(pausedState.currentPositionExactSec(now: now), closeTo(10.0, 1e-6));
  });

  test('VoiceJamSync and jam.sync packet round-trip cleanly', () {
    final encoded = encodeJamPacket(
      'jam.sync',
      sync: const VoiceJamSync(
        trackId: 'dQw4w9WgXcQ',
        playing: true,
        exactPositionSec: 42.75,
        revision: 7,
        hostId: 'u-dj',
        updatedAtMs: 1700000000000,
      ),
    );
    final pkt = parseJamPacket(encoded);
    expect(pkt, isNotNull);
    expect(pkt!.type, 'jam.sync');
    expect(pkt.sync, isNotNull);
    expect(pkt.sync!.trackId, 'dQw4w9WgXcQ');
    expect(pkt.sync!.playing, isTrue);
    expect(pkt.sync!.exactPositionSec, 42.75);
    expect(pkt.sync!.revision, 7);
    expect(pkt.sync!.hostId, 'u-dj');
    expect(pkt.sync!.updatedAtMs, 1700000000000);
  });

  test('shouldSeekForJamDrift respects threshold and negative drift boundaries', () {
    expect(
      shouldSeekForJamDrift(localSec: 10.0, targetSec: 11.49, thresholdSec: 1.5),
      isFalse,
    );
    expect(
      shouldSeekForJamDrift(localSec: 10.0, targetSec: 11.5, thresholdSec: 1.5),
      isTrue,
    );
    expect(
      shouldSeekForJamDrift(localSec: 10.0, targetSec: 11.5, thresholdSec: 1.6),
      isFalse,
    );
    expect(
      shouldSeekForJamDrift(localSec: 10.0, targetSec: 11.7, thresholdSec: 1.6),
      isTrue,
    );
    expect(
      shouldSeekForJamDrift(localSec: 12.0, targetSec: 10.0, thresholdSec: 1.6),
      isTrue,
    );
  });

  test('Prefs.notifSound and Prefs.notifChat default true and persist via Prefs.load', () async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
    expect(Prefs.notifSound.value, isTrue);
    expect(Prefs.notifChat.value, isTrue);

    Prefs.setNotifSound(false);
    Prefs.setNotifChat(false);
    Prefs.notifSound.value = true;
    Prefs.notifChat.value = true;

    await Prefs.load();
    expect(Prefs.notifSound.value, isFalse);
    expect(Prefs.notifChat.value, isFalse);

    Prefs.setNotifSound(true);
    Prefs.setNotifChat(true);
  });

  test('HomeStore.notifyNotificationArrived increments epoch, notifies listeners, and resets on clear', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final api = HttpApi(
      token: () => null,
      onRefresh: () async => null,
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    final home = HomeStore(Session(prefs, api: api));
    var notifications = 0;
    home.addListener(() => notifications++);

    expect(home.notificationEpoch, 0);
    home.notifyNotificationArrived();
    expect(home.notificationEpoch, 1);
    expect(notifications, 1);

    home.notifyNotificationArrived();
    expect(home.notificationEpoch, 2);
    expect(notifications, 2);

    home.clear();
    expect(home.notificationEpoch, 0);
    expect(notifications, 3);
    home.dispose();
  });

  test('buildNotificationChimeWavBytes generates valid audible 22050 Hz mono PCM WAV', () {
    final wav = buildNotificationChimeWavBytes();
    expect(wav.length, 44 + 9261 * 2);
    expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
    expect(ascii.decode(wav.sublist(8, 12)), 'WAVE');
    expect(ascii.decode(wav.sublist(12, 16)), 'fmt ');
    expect(ascii.decode(wav.sublist(36, 40)), 'data');

    final bd = ByteData.sublistView(wav);
    final riffSize = bd.getUint32(4, Endian.little);
    final fmtSize = bd.getUint32(16, Endian.little);
    final audioFmt = bd.getUint16(20, Endian.little);
    final channels = bd.getUint16(22, Endian.little);
    final sampleRate = bd.getUint32(24, Endian.little);
    final byteRate = bd.getUint32(28, Endian.little);
    final blockAlign = bd.getUint16(32, Endian.little);
    final bitsPerSample = bd.getUint16(34, Endian.little);
    final dataSize = bd.getUint32(40, Endian.little);

    expect(fmtSize, 16);
    expect(audioFmt, 1);
    expect(channels, 1);
    expect(sampleRate, 22050);
    expect(byteRate, 44100);
    expect(blockAlign, 2);
    expect(bitsPerSample, 16);
    expect(dataSize, wav.length - 44);
    expect(riffSize, 36 + dataSize);

    var peak = 0;
    for (var offset = 44; offset < wav.length; offset += 2) {
      final sample = bd.getInt16(offset, Endian.little).abs();
      if (sample > peak) peak = sample;
    }
    expect(peak, greaterThanOrEqualTo(8000));
  });

  test('HttpApi availability endpoints parse and serialize FR-19 slots correctly', () async {
    final requests = <({String method, String path, String body})>[];
    final client = MockClient((req) async {
      requests.add((method: req.method, path: req.url.path, body: req.body));
      if (req.method == 'GET' &&
          req.url.path == '/api/v1/workspaces/ws-1/availabilities') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'av-1',
                'workspace_id': 'ws-1',
                'user_id': 'u-1',
                'user_name': 'Anggra',
                'slot_start': '2026-11-27T12:00:00Z',
                'slot_end': '2026-11-27T14:00:00Z',
                'status': 'available',
                'created_at': '2026-11-26T10:00:00Z',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.method == 'POST' &&
          req.url.path == '/api/v1/workspaces/ws-1/availabilities') {
        return http.Response(
          jsonEncode({
            'data': {
              'id': 'av-2',
              'workspace_id': 'ws-1',
              'user_id': 'u-2',
              'user_name': 'Andika',
              'slot_start': '2026-11-27T13:00:00Z',
              'slot_end': '2026-11-27T15:00:00Z',
              'status': 'maybe',
              'created_at': '2026-11-26T10:05:00Z',
            },
          }),
          201,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.method == 'DELETE' &&
          req.url.path == '/api/v1/workspaces/ws-1/availabilities/av-2') {
        return http.Response('{"data":{"deleted":true}}', 200);
      }
      return http.Response('not found', 404);
    });

    final api = HttpApi(
      token: () => 'acc-av',
      onRefresh: () async => null,
      client: client,
    );

    final list = await api.availabilities('ws-1');
    expect(list.length, 1);
    expect(list.first.id, 'av-1');
    expect(list.first.userName, 'Anggra');
    expect(list.first.isAvailable, isTrue);

    final start = DateTime.utc(2026, 11, 27, 13);
    final end = DateTime.utc(2026, 11, 27, 15);
    final created = await api.createAvailability(
      'ws-1',
      slotStart: start,
      slotEnd: end,
      status: 'maybe',
    );
    expect(created.id, 'av-2');
    expect(created.isMaybe, isTrue);
    expect(jsonDecode(requests[1].body), {
      'slot_start': '2026-11-27T13:00:00.000Z',
      'slot_end': '2026-11-27T15:00:00.000Z',
      'status': 'maybe',
    });

    await api.deleteAvailability('ws-1', 'av-2');
    expect(requests[2].method, 'DELETE');
    expect(requests[2].path, '/api/v1/workspaces/ws-1/availabilities/av-2');
  });

  test('computeAgreedAvailabilitySlots and evaluateScheduleConsensus rank overlap and conflicts', () {
    DateTime t(int hour) => DateTime(2026, 11, 27, hour);
    final slots = [
      Availability(
        id: '1',
        workspaceId: 'w',
        userId: 'u1',
        slotStart: t(10),
        slotEnd: t(13),
        status: 'available',
      ),
      Availability(
        id: '2',
        workspaceId: 'w',
        userId: 'u2',
        slotStart: t(11),
        slotEnd: t(14),
        status: 'available',
      ),
      Availability(
        id: '3',
        workspaceId: 'w',
        userId: 'u3',
        slotStart: t(11),
        slotEnd: t(12),
        status: 'maybe',
      ),
      Availability(
        id: '4',
        workspaceId: 'w',
        userId: 'u3',
        slotStart: t(12),
        slotEnd: t(13),
        status: 'unavailable',
      ),
    ];

    final agreed = computeAgreedAvailabilitySlots(slots);
    expect(agreed.length, 4);
    expect(agreed.first.start, t(11));
    expect(agreed.first.end, t(12));
    expect(agreed.first.availableUserIds, ['u1', 'u2']);
    expect(agreed.first.maybeUserIds, ['u3']);
    expect(agreed.first.unavailableUserIds, isEmpty);

    final cGood = evaluateScheduleConsensus(t(11), t(12), slots);
    expect(cGood, (available: 2, maybe: 1, unavailable: 0));

    final cConflict = evaluateScheduleConsensus(t(12), t(13), slots);
    expect(cConflict, (available: 2, maybe: 0, unavailable: 1));
  });

  test('fileEmbedUrl normalizes Google Forms URLs to /viewform?embedded=true', () {
    final editOnlyForm = GoogleFile(
      id: 'form-1',
      title: 'Kuesioner Tim',
      type: 'form',
      webViewUrl: 'https://docs.google.com/forms/d/abc123XYZ/edit',
      embedUrl: 'https://docs.google.com/forms/d/abc123XYZ/edit',
      previewUrl: '',
    );
    expect(
      fileEmbedUrl(editOnlyForm, preview: false),
      'https://docs.google.com/forms/d/abc123XYZ/viewform?embedded=true',
    );
    expect(fileEmbedSlotKey(editOnlyForm, preview: false), 'form-1:preview');

    final publicForm = GoogleFile(
      id: 'form-2',
      title: 'Form Responden',
      type: 'form',
      webViewUrl: 'https://docs.google.com/forms/d/e/1FAIpQLSdDemo/viewform',
      embedUrl: '',
      previewUrl: '',
    );
    expect(
      fileEmbedUrl(publicForm, preview: false),
      'https://docs.google.com/forms/d/e/1FAIpQLSdDemo/viewform?embedded=true',
    );
  });

  test('ChatServerAttachment parses fallback size keys and fileCardSubtitle never shows 0 B', () {
    final zeroTopWithNestedSize = ChatServerAttachment.fromMessageJson({
      'id': 'msg-size-1',
      'message_type': 'document',
      'attachment_id': 'att-size-1',
      'attachment_name': 'Tugas Mandiri II.pdf',
      'attachment_size': 0,
      'attachment': {
        'id': 'att-size-1',
        'file_size': 245760,
        'file_url': '/api/v1/workspaces/w1/attachments/att-size-1',
      },
    });
    expect(zeroTopWithNestedSize, isNotNull);
    expect(zeroTopWithNestedSize!.sizeBytes, 245760);

    final topLevelFileSize = ChatServerAttachment.fromMessageJson({
      'id': 'msg-size-2',
      'message_type': 'document',
      'attachment_id': 'att-size-2',
      'file_name': 'Laporan.docx',
      'file_size': '10240',
      'attachment_url': '/api/v1/workspaces/w1/attachments/att-size-2',
    });
    expect(topLevelFileSize, isNotNull);
    expect(topLevelFileSize!.sizeBytes, 10240);

    final unknownSizePdf = const ChatAttachment(
      kind: ChatAttachmentKind.file,
      name: 'Tugas Mandiri II.pdf',
      mimeType: 'application/pdf',
      sizeBytes: 0,
      remoteUrl: '/api/v1/workspaces/w1/attachments/att-zero',
    );
    final unknownLabel = fileCardSubtitle(unknownSizePdf);
    expect(unknownLabel, isNot('0 B'));
    expect(unknownLabel, contains('PDF'));

    expect(
      fileCardSubtitle(unknownSizePdf, resolvedSizeBytes: 2048),
      '2.0 KB',
    );

    final localBytesOnly = ChatAttachment(
      kind: ChatAttachmentKind.file,
      name: 'catatan.txt',
      mimeType: 'text/plain',
      sizeBytes: 0,
      bytes: Uint8List(1536),
    );
    expect(fileCardSubtitle(localBytesOnly), '1.5 KB');
  });

  test('resampleWaveformPeaks preserves dynamic peaks and fallbackWaveformBars is organic', () {
    final resampled = resampleWaveformPeaks([
      0.0,
      0.05,
      0.1,
      0.85,
      0.2,
      0.95,
      0.15,
      0.02,
    ], targetCount: 36);
    expect(resampled.length, 36);
    for (final v in resampled) {
      expect(v, inInclusiveRange(0.12, 1.0));
    }
    final minVal = resampled.reduce((a, b) => a < b ? a : b);
    final maxVal = resampled.reduce((a, b) => a > b ? a : b);
    expect(maxVal - minVal, greaterThan(0.5));

    final downsampled = resampleWaveformPeaks(
      List<double>.generate(120, (i) => i % 10 == 0 ? 0.9 : 0.1),
      targetCount: 24,
    );
    expect(downsampled.length, 24);

    final a = fallbackWaveformBars('/api/v1/workspaces/w1/voice-notes/vn-1');
    final b = fallbackWaveformBars('/api/v1/workspaces/w1/voice-notes/vn-2');
    expect(a.length, 36);
    expect(a, equals(fallbackWaveformBars('/api/v1/workspaces/w1/voice-notes/vn-1')));
    expect(a, isNot(equals(b)));
    expect(a.toSet().length, greaterThan(10));
  });

  test('normalizeWorkspaceRouteTarget maps /workspaces/:id push URLs to /w/:id routes', () {
    expect(normalizeWorkspaceRouteTarget('ws-123'), '/w/ws-123');
    expect(
      normalizeWorkspaceRouteTarget('ws-123', section: 'chat'),
      '/w/ws-123/chat',
    );
    expect(
      normalizeWorkspaceRouteTarget('ws-123', section: 'tasks', query: 't=42'),
      '/w/ws-123/tasks?t=42',
    );
  });
}
