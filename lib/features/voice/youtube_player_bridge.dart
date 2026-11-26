import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../core/i18n.dart';

typedef YouTubePlaylistHandler = void Function(
  String playlistId,
  List<String> videoIds,
  String activeVideoId,
  String activeTitle,
  String activeAuthor,
);

typedef YouTubeMetadataHandler = void Function(
  String videoId,
  String title,
  String author,
);

typedef YouTubeEndedHandler = void Function(String videoId);
typedef YouTubePlayerStateHandler = void Function(int state);

@JS('CooraMusic.mount')
external JSPromise<JSAny?> _jsMount(
  JSAny hostEl,
  JSString videoId,
  JSString playlistId,
  JSNumber startSeconds,
  JSBoolean autoplay,
  JSBoolean mute,
  JSFunction onPlaylistLoaded,
  JSFunction onTrackMetadata,
  JSFunction onTrackEnded,
  JSFunction onPlayerStateChange,
);

@JS('CooraMusic.load')
external JSPromise<JSAny?> _jsLoad(
  JSString videoId,
  JSString playlistId,
  JSNumber startSeconds,
  JSBoolean autoplay,
  JSBoolean mute,
);

@JS('CooraMusic.setPlaying')
external void _jsSetPlaying(JSBoolean playing);

@JS('CooraMusic.setMuted')
external void _jsSetMuted(JSBoolean muted);

@JS('CooraMusic.setVolume')
external void _jsSetVolume(JSNumber volume);

@JS('CooraMusic.seekTo')
external void _jsSeekTo(JSNumber seconds);

@JS('CooraMusic.getCurrentTime')
external JSNumber _jsGetCurrentTime();

@JS('CooraMusic.getPlayerState')
external JSNumber _jsGetPlayerState();

@JS('CooraMusic.getCurrentVideoId')
external JSString _jsGetCurrentVideoId();

@JS('CooraMusic.unmount')
external void _jsUnmount();

/// Pembungkus resmi YouTube IFrame Player API untuk pemutar & pembacaan antrean playlist.
abstract final class YouTubePlayerBridge {
  static Future<void>? _loader;
  static bool _loaded = false;

  static Future<void> _ensureLoaded() async {
    if (_loaded) return;
    await (_loader ??= _loadScript(
      'vendor/coora_music.js?v=${DateTime.now().millisecondsSinceEpoch}',
    ).then((_) {
      _loaded = true;
    }).catchError((e) {
      _loader = null;
      throw e;
    }));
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

  static Future<void> mount(
    web.HTMLElement host, {
    required String videoId,
    required String playlistId,
    required num startSeconds,
    required bool autoplay,
    required bool mute,
    required YouTubePlaylistHandler onPlaylistLoaded,
    required YouTubeMetadataHandler onTrackMetadata,
    required YouTubeEndedHandler onTrackEnded,
    YouTubePlayerStateHandler? onPlayerStateChange,
  }) async {
    await _ensureLoaded();
    await _jsMount(
      host,
      videoId.toJS,
      playlistId.toJS,
      startSeconds.toDouble().toJS,
      autoplay.toJS,
      mute.toJS,
      ((
        JSString pid,
        JSString rawIdsJson,
        JSString activeId,
        JSString activeTitle,
        JSString activeAuthor,
      ) {
        try {
          final decoded = jsonDecode(rawIdsJson.toDart);
          final ids = decoded is List
              ? [for (final item in decoded) if (item is String) item]
              : const <String>[];
          onPlaylistLoaded(
            pid.toDart,
            ids,
            activeId.toDart,
            activeTitle.toDart,
            activeAuthor.toDart,
          );
        } catch (_) {}
      }).toJS,
      ((JSString vid, JSString title, JSString author) {
        onTrackMetadata(vid.toDart, title.toDart, author.toDart);
      }).toJS,
      ((JSString vid) {
        onTrackEnded(vid.toDart);
      }).toJS,
      ((JSNumber state) {
        onPlayerStateChange?.call(state.toDartInt);
      }).toJS,
    ).toDart;
  }

  static Future<void> load({
    required String videoId,
    required String playlistId,
    required num startSeconds,
    required bool autoplay,
    required bool mute,
  }) async {
    if (!_loaded) return;
    await _jsLoad(
      videoId.toJS,
      playlistId.toJS,
      startSeconds.toDouble().toJS,
      autoplay.toJS,
      mute.toJS,
    ).toDart;
  }

  static void setPlaying(bool playing) {
    if (!_loaded) return;
    _jsSetPlaying(playing.toJS);
  }

  static void setMuted(bool muted) {
    if (!_loaded) return;
    _jsSetMuted(muted.toJS);
  }

  /// Volume pemutar 0-100; disimpan di JS dan dipasang ulang saat pemutar
  /// baru siap.
  static void setVolume(int volume) {
    if (!_loaded) return;
    _jsSetVolume(volume.clamp(0, 100).toDouble().toJS);
  }

  static void seekTo(num seconds) {
    if (!_loaded) return;
    _jsSeekTo(seconds.toDouble().toJS);
  }

  static double? currentTimeSec() {
    if (!_loaded) return null;
    try {
      final t = _jsGetCurrentTime().toDartDouble;
      if (!t.isFinite || t < 0) return null;
      return t;
    } catch (_) {
      return null;
    }
  }

  static int playerState() {
    if (!_loaded) return -1;
    try {
      return _jsGetPlayerState().toDartInt;
    } catch (_) {
      return -1;
    }
  }

  static String currentVideoId() =>
      _loaded ? _jsGetCurrentVideoId().toDart : '';

  static void unmount() {
    if (!_loaded) return;
    _jsUnmount();
  }
}
