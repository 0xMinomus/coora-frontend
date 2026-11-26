import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../core/i18n.dart';
import '../../core/models_collab.dart';

typedef VoiceDataHandler = void Function(
  String topic,
  String payload,
  String senderId,
  String senderName,
);

@JS('CooraVoice.connect')
external JSPromise<JSAny?> _jsConnect(
  JSString url,
  JSString token,
  JSFunction onReconnecting,
  JSFunction onReconnected,
  JSFunction onDisconnected,
  JSFunction onChanged,
  JSFunction onAudioPlaybackChanged,
  JSFunction onDataReceived,
  JSString leaveUrl,
  JSString authToken,
);

@JS('CooraVoice.publishData')
external JSPromise<JSBoolean> _jsPublishData(JSString topic, JSString payload);

@JS('CooraVoice.setMicEnabled')
external JSPromise<JSAny?> _jsSetMicEnabled(JSBoolean enabled);

@JS('CooraVoice.ensureMicAlive')
external JSPromise<JSBoolean> _jsEnsureMicAlive();

@JS('CooraVoice.startAudio')
external JSPromise<JSAny?> _jsStartAudio();

@JS('CooraVoice.canPlaybackAudio')
external JSBoolean _jsCanPlaybackAudio();

@JS('CooraVoice.hasLocal')
external JSBoolean _jsHasLocal();

@JS('CooraVoice.getPeersJson')
external JSString _jsGetPeersJson(JSString myName, JSBoolean micOn);

@JS('CooraVoice.disconnect')
external JSPromise<JSAny?> _jsDisconnect();

/// Pembungkus LiveKit JS SDK agar script WebRTC hanya dimuat saat voice dipakai.
class LiveKitSession {
  LiveKitSession._();

  static Future<void>? _loader;

  static Future<void> _ensureLoaded() => _loader ??= _loadAll().catchError((e) {
    _loader = null;
    throw e;
  });

  static Future<void> _loadAll() async {
    await _loadScript('vendor/livekit-client.umd.js');
    await _loadScript(
      'vendor/coora_voice.js?v=${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  static Future<void> _loadScript(String relativePath) {
    final resolved = Uri.parse(
      web.document.baseURI,
    ).resolve(relativePath).toString();
    final completer = Completer<void>();
    final script = web.HTMLScriptElement()
      ..src = resolved
      ..async = false;
    script.onload = ((web.Event _) {
      if (!completer.isCompleted) completer.complete();
    }).toJS;
    script.onerror = ((web.Event _) {
      script.remove();
      if (!completer.isCompleted) {
        completer.completeError(
          StateError(
            tr('Gagal memuat $relativePath', 'Failed to load $relativePath'),
          ),
        );
      }
    }).toJS;
    final parent = web.document.head ?? web.document.body;
    if (parent == null) {
      return Future.error(
        StateError(tr('Dokumen HTML belum siap.', 'HTML document is not ready.')),
      );
    }
    parent.append(script);
    return completer.future;
  }

  static Future<LiveKitSession> connect(
    String url,
    String token, {
    required void Function() onReconnecting,
    required void Function() onReconnected,
    required void Function() onDisconnected,
    required void Function() onChanged,
    required void Function() onAudioPlaybackChanged,
    VoiceDataHandler? onDataReceived,
    String leaveUrl = '',
    String authToken = '',
  }) async {
    await _ensureLoaded();
    await _jsConnect(
      url.toJS,
      token.toJS,
      onReconnecting.toJS,
      onReconnected.toJS,
      onDisconnected.toJS,
      onChanged.toJS,
      onAudioPlaybackChanged.toJS,
      ((JSString topic, JSString payload, JSString senderId, JSString senderName) {
        onDataReceived?.call(
          topic.toDart,
          payload.toDart,
          senderId.toDart,
          senderName.toDart,
        );
      }).toJS,
      leaveUrl.toJS,
      authToken.toJS,
    ).toDart;
    return LiveKitSession._();
  }

  List<VoicePeer> peers(String? myName, bool micOn) =>
      parseVoicePeersJson(_jsGetPeersJson((myName ?? '').toJS, micOn.toJS).toDart);

  bool get hasLocal => _jsHasLocal().toDart;

  bool get canPlaybackAudio => _jsCanPlaybackAudio().toDart;

  Future<void> setMicEnabled(bool enabled) async {
    await _jsSetMicEnabled(enabled.toJS).toDart;
  }

  Future<bool> ensureMicAlive() async {
    try {
      return (await _jsEnsureMicAlive().toDart).toDart;
    } catch (_) {
      return false;
    }
  }

  Future<void> startAudio() async {
    await _jsStartAudio().toDart;
  }

  Future<bool> publishData(String topic, String payload) async =>
      (await _jsPublishData(topic.toJS, payload.toJS).toDart).toDart;

  Future<void> dispose() async {
    await _jsDisconnect().toDart;
  }
}
