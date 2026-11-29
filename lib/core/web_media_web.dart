import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'notification_chime.dart';
import 'web_media_types.dart';

void saveSessionStorage(String key, String value) {
  try {
    web.window.sessionStorage.setItem(key, value);
  } catch (_) {}
}

String? takeSessionStorage(String key) {
  try {
    final val = web.window.sessionStorage.getItem(key);
    web.window.sessionStorage.removeItem(key);
    return val;
  } catch (_) {
    return null;
  }
}

void replaceBrowserPath(String path) {
  try {
    web.window.history.replaceState(null, '', path);
  } catch (_) {}
}

void assignBrowserLocation(String url) {
  try {
    web.window.location.assign(url);
  } catch (_) {}
}

String currentBrowserPath() {
  try {
    return web.window.location.pathname;
  } catch (_) {
    return '/';
  }
}

void setAuthCookie(bool signedIn) {
  try {
    web.document.cookie = signedIn
        ? 'coora_auth=1; path=/; SameSite=Lax'
        : 'coora_auth=; path=/; Max-Age=0; SameSite=Lax';
  } catch (_) {}
}

bool openExternalTabWeb(String url) {
  try {
    final opened = web.window.open(url, '_blank', 'noopener,noreferrer');
    return opened != null;
  } catch (_) {
    return false;
  }
}

String createBlobUrl(Uint8List bytes, String mimeType) {
  final blob = web.Blob(
    <web.BlobPart>[bytes.toJS].toJS,
    web.BlobPropertyBag(
      type: mimeType.trim().isEmpty ? 'application/octet-stream' : mimeType.trim(),
    ),
  );
  return web.URL.createObjectURL(blob);
}

void revokeBlobUrl(String url) {
  if (!url.startsWith('blob:')) return;
  try {
    web.URL.revokeObjectURL(url);
  } catch (_) {}
}

void downloadBytes(Uint8List bytes, String mimeType, String fileName) {
  final url = createBlobUrl(bytes, mimeType);
  downloadDataUrl(url, fileName);
  Timer(const Duration(seconds: 2), () => revokeBlobUrl(url));
}

Future<Uint8List> _readBlobAsBytes(web.Blob blob) {
  final reader = web.FileReader();
  final done = Completer<Uint8List>();
  late final JSFunction onLoadJs;
  late final JSFunction onErrorJs;

  void cleanup() {
    reader.removeEventListener('load', onLoadJs);
    reader.removeEventListener('error', onErrorJs);
  }

  onLoadJs = ((web.Event _) {
    cleanup();
    final res = reader.result;
    if (res != null && res.isA<JSArrayBuffer>()) {
      done.complete((res as JSArrayBuffer).toDart.asUint8List());
    } else if (!done.isCompleted) {
      done.completeError(const FormatException('read_failed'));
    }
  }).toJS;

  onErrorJs = ((web.Event _) {
    cleanup();
    if (!done.isCompleted) {
      done.completeError(const FormatException('read_failed'));
    }
  }).toJS;

  reader.addEventListener('load', onLoadJs);
  reader.addEventListener('error', onErrorJs);
  reader.readAsArrayBuffer(blob);
  return done.future;
}

const _blockedExtensions = <String>{'svg', 'svgz', 'html', 'htm', 'xhtml'};

bool _isBlockedUploadType(String fileName, String mimeType) {
  final lowerMime = mimeType.toLowerCase();
  if (lowerMime.contains('svg') || lowerMime.contains('html')) return true;
  final dot = fileName.lastIndexOf('.');
  if (dot >= 0 && dot + 1 < fileName.length) {
    final ext = fileName.substring(dot + 1).toLowerCase();
    if (_blockedExtensions.contains(ext)) return true;
  }
  return false;
}

String _inferChatMime(String fileName, String rawMime) {
  final clean = rawMime.trim().toLowerCase();
  if (clean == 'image/jpg' || clean == 'image/pjpeg' || clean == 'image/jfif') {
    return 'image/jpeg';
  }
  if (clean.isNotEmpty) return clean;
  final dot = fileName.lastIndexOf('.');
  final ext = (dot >= 0 && dot + 1 < fileName.length)
      ? fileName.substring(dot + 1).toLowerCase()
      : '';
  return switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' || 'jfif' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'pdf' => 'application/pdf',
    'txt' => 'text/plain',
    'csv' => 'text/csv',
    'md' => 'text/markdown',
    'json' => 'application/json',
    'zip' => 'application/zip',
    'webm' => 'audio/webm',
    'ogg' => 'audio/ogg',
    'm4a' || 'mp4' => 'audio/mp4',
    'mp3' => 'audio/mpeg',
    'wav' => 'audio/wav',
    'aac' => 'audio/aac',
    'flac' => 'audio/flac',
    _ => 'application/octet-stream',
  };
}

bool _hasStandardImageMagic(Uint8List b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return true;
  }
  if (b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47) {
    return true;
  }
  if (b.length >= 6 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
    return true;
  }
  if (b.length >= 12 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return true;
  }
  return false;
}

String _audioExtensionForMime(String mimeType) {
  final m = mimeType.toLowerCase();
  if (m.contains('mp4') || m.contains('m4a')) return '.m4a';
  if (m.contains('ogg')) return '.ogg';
  if (m.contains('mpeg') || m.contains('mp3')) return '.mp3';
  if (m.contains('wav')) return '.wav';
  return '.webm';
}

Future<web.File?> _pickRawFile({required String accept}) {
  final doc = web.document;
  final input = doc.createElement('input') as web.HTMLInputElement
    ..type = 'file'
    ..accept = accept
    ..style.display = 'none';
  doc.body?.appendChild(input);

  final done = Completer<web.File?>();
  late final JSFunction onChangeJs;
  late final JSFunction onCancelJs;
  late final JSFunction onFocusJs;
  Timer? focusTimer;

  void finish(web.File? file) {
    if (done.isCompleted) return;
    focusTimer?.cancel();
    input.removeEventListener('change', onChangeJs);
    input.removeEventListener('cancel', onCancelJs);
    web.window.removeEventListener('focus', onFocusJs);
    input.remove();
    done.complete(file);
  }

  onChangeJs = ((web.Event _) {
    final files = input.files;
    final file = files != null && files.length > 0 ? files.item(0) : null;
    finish(file);
  }).toJS;

  onCancelJs = ((web.Event _) => finish(null)).toJS;

  onFocusJs = ((web.Event _) {
    focusTimer?.cancel();
    focusTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!done.isCompleted) {
        final files = input.files;
        final file = files != null && files.length > 0 ? files.item(0) : null;
        finish(file);
      }
    });
  }).toJS;

  input.addEventListener('change', onChangeJs);
  input.addEventListener('cancel', onCancelJs);
  web.window.addEventListener('focus', onFocusJs);
  input.click();
  return done.future;
}

Future<String> _readBlobAsDataUrl(web.Blob blob) {
  final reader = web.FileReader();
  final done = Completer<String>();
  late final JSFunction onLoadJs;
  late final JSFunction onErrorJs;

  void cleanup() {
    reader.removeEventListener('load', onLoadJs);
    reader.removeEventListener('error', onErrorJs);
  }

  onLoadJs = ((web.Event _) {
    cleanup();
    final res = reader.result;
    if (res != null && res.isA<JSString>()) {
      done.complete((res as JSString).toDart);
    } else if (!done.isCompleted) {
      done.completeError(const FormatException('read_failed'));
    }
  }).toJS;

  onErrorJs = ((web.Event _) {
    cleanup();
    if (!done.isCompleted) {
      done.completeError(const FormatException('read_failed'));
    }
  }).toJS;

  reader.addEventListener('load', onLoadJs);
  reader.addEventListener('error', onErrorJs);
  reader.readAsDataURL(blob);
  return done.future;
}

Future<web.HTMLImageElement> _loadImageElement(String src) {
  final img = web.HTMLImageElement();
  final done = Completer<web.HTMLImageElement>();
  late final JSFunction onLoadJs;
  late final JSFunction onErrorJs;

  void cleanup() {
    img.removeEventListener('load', onLoadJs);
    img.removeEventListener('error', onErrorJs);
  }

  onLoadJs = ((web.Event _) {
    cleanup();
    if (!done.isCompleted) done.complete(img);
  }).toJS;

  onErrorJs = ((web.Event _) {
    cleanup();
    if (!done.isCompleted) {
      done.completeError(const FormatException('invalid_image'));
    }
  }).toJS;

  img.addEventListener('load', onLoadJs);
  img.addEventListener('error', onErrorJs);
  img.src = src;
  return done.future;
}

Future<PickedRawImage?> pickRawImageData() async {
  final file = await _pickRawFile(accept: 'image/*');
  if (file == null) return null;
  final rawUrl = await _readBlobAsDataUrl(file);
  final img = await _loadImageElement(rawUrl);
  final nw = img.naturalWidth;
  final nh = img.naturalHeight;
  if (nw <= 0 || nh <= 0) {
    throw const FormatException('invalid_image');
  }
  final comma = rawUrl.indexOf(',');
  final bytes = comma >= 0
      ? base64Decode(rawUrl.substring(comma + 1))
      : base64Decode(rawUrl);
  return PickedRawImage(
    name: file.name.trim().isEmpty ? 'photo.jpg' : file.name.trim(),
    dataUrl: rawUrl,
    bytes: bytes,
    width: nw,
    height: nh,
  );
}

Future<String> cropImageDataUrl(
  String sourceDataUrl, {
  required double cropX,
  required double cropY,
  required double cropSize,
  int outputSize = 256,
  double quality = 0.84,
}) async {
  final img = await _loadImageElement(sourceDataUrl);
  final nw = img.naturalWidth.toDouble();
  final nh = img.naturalHeight.toDouble();
  if (nw <= 0 || nh <= 0) {
    throw const FormatException('invalid_image');
  }
  final safeSize = cropSize.clamp(1.0, math.min(nw, nh));
  final sx = cropX.clamp(0.0, math.max(0.0, nw - safeSize));
  final sy = cropY.clamp(0.0, math.max(0.0, nh - safeSize));
  final canvas = web.HTMLCanvasElement()
    ..width = outputSize
    ..height = outputSize;
  final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
  if (ctx == null) return sourceDataUrl;
  ctx.fillStyle = '#FFFFFF'.toJS;
  ctx.fillRect(0, 0, outputSize, outputSize);
  ctx.drawImage(img, sx, sy, safeSize, safeSize, 0, 0, outputSize, outputSize);
  return canvas.toDataURL('image/jpeg', quality.toJS);
}

Future<String?> pickCroppedImageDataUrl({
  int size = 256,
  double quality = 0.82,
}) async {
  final file = await _pickRawFile(accept: 'image/*');
  if (file == null) return null;
  final rawUrl = await _readBlobAsDataUrl(file);
  final img = await _loadImageElement(rawUrl);
  final nw = img.naturalWidth;
  final nh = img.naturalHeight;
  if (nw <= 0 || nh <= 0) {
    throw const FormatException('invalid_image');
  }
  final side = math.min(nw, nh);
  final sx = (nw - side) / 2;
  final sy = (nh - side) / 2;
  final canvas = web.HTMLCanvasElement()
    ..width = size
    ..height = size;
  final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
  if (ctx == null) return rawUrl;
  ctx.fillStyle = '#FFFFFF'.toJS;
  ctx.fillRect(0, 0, size, size);
  ctx.drawImage(img, sx, sy, side, side, 0, 0, size, size);
  return canvas.toDataURL('image/jpeg', quality.toJS);
}

Future<PickedFileData?> pickChatImageData({
  int maxBytes = 10 * 1024 * 1024,
}) async {
  final file = await _pickRawFile(
    accept: 'image/png,image/jpeg,image/gif,image/webp,.jpg,.jpeg,.jfif,.png,.gif,.webp',
  );
  if (file == null) return null;
  var name = file.name.trim().isEmpty ? 'image.jpg' : file.name.trim();
  var mime = _inferChatMime(name, file.type);
  if (_isBlockedUploadType(name, mime)) {
    throw const FormatException('unsupported_file_type');
  }
  var bytes = await _readBlobAsBytes(file);
  if (mime != 'image/gif') {
    try {
      final needsNormalize =
          !_hasStandardImageMagic(bytes) || bytes.length > 1200 * 1024;
      final dataUrl = await _readBlobAsDataUrl(file);
      final img = await _loadImageElement(dataUrl);
      final nw = img.naturalWidth;
      final nh = img.naturalHeight;
      if (nw > 0 &&
          nh > 0 &&
          (needsNormalize || nw > 1920 || nh > 1920)) {
        final scale = math.min(1.0, 1920.0 / math.max(nw, nh));
        final w = math.max(1, (nw * scale).round());
        final h = math.max(1, (nh * scale).round());
        final canvas = web.HTMLCanvasElement()
          ..width = w
          ..height = h;
        final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
        if (ctx != null) {
          ctx.fillStyle = '#FFFFFF'.toJS;
          ctx.fillRect(0, 0, w, h);
          ctx.drawImage(img, 0, 0, w.toDouble(), h.toDouble());
          final encoded = canvas.toDataURL('image/jpeg', 0.86.toJS);
          final comma = encoded.indexOf(',');
          final jpegBytes = base64Decode(
            comma >= 0 ? encoded.substring(comma + 1) : encoded,
          );
          if (jpegBytes.isNotEmpty) {
            bytes = jpegBytes;
            mime = 'image/jpeg';
            final dot = name.lastIndexOf('.');
            final base = dot > 0 ? name.substring(0, dot) : name;
            name = '$base.jpg';
          }
        }
      }
    } catch (_) {
      // Fallback to original bytes when browser canvas decode fails.
    }
  }
  if (bytes.length > maxBytes) {
    throw const FormatException('file_too_large');
  }
  return PickedFileData(
    name: name,
    mimeType: mime,
    sizeBytes: bytes.length,
    bytes: bytes,
  );
}

Future<PickedFileData?> pickChatFileData({
  int maxBytes = 10 * 1024 * 1024,
}) async {
  final file = await _pickRawFile(
    accept:
        '.pdf,.docx,.xlsx,.pptx,.doc,.xls,.ppt,.zip,.txt,.csv,.md,.json,.jpg,.jpeg,.jfif,.png,.gif,.webp,image/png,image/jpeg,image/gif,image/webp,audio/*',
  );
  if (file == null) return null;
  final name = file.name.trim().isEmpty ? 'attachment' : file.name.trim();
  final mime = _inferChatMime(name, file.type);
  if (_isBlockedUploadType(name, mime)) {
    throw const FormatException('unsupported_file_type');
  }
  if (file.size > maxBytes) {
    throw const FormatException('file_too_large');
  }
  final bytes = await _readBlobAsBytes(file);
  if (bytes.length > maxBytes) {
    throw const FormatException('file_too_large');
  }
  return PickedFileData(
    name: name,
    mimeType: mime,
    sizeBytes: bytes.length,
    bytes: bytes,
  );
}

void downloadDataUrl(String dataUrl, String fileName) {
  final a = web.HTMLAnchorElement()
    ..href = dataUrl
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.appendChild(a);
  a.click();
  a.remove();
}

class VoiceNoteRecorder {
  web.MediaStream? _stream;
  web.MediaStream? _monitorStream;
  web.MediaRecorder? _recorder;
  web.AudioContext? _audioCtx;
  web.MediaStreamAudioSourceNode? _audioSrc;
  web.AnalyserNode? _analyser;
  web.GainNode? _muteGain;
  Timer? _levelTimer;
  final List<web.BlobPart> _chunks = [];
  DateTime? _startedAt;
  String _mimeType = 'audio/webm';
  Completer<RecordedAudioData?>? _stopCompleter;
  JSFunction? _onDataJs;
  JSFunction? _onStopJs;
  JSFunction? _onErrorJs;
  bool _cancelled = false;

  String _pickMimeType() {
    const candidates = [
      'audio/webm;codecs=opus',
      'audio/webm',
      'audio/mp4',
      'audio/ogg;codecs=opus',
    ];
    for (final c in candidates) {
      if (web.MediaRecorder.isTypeSupported(c)) return c;
    }
    return '';
  }

  void _startLevelMonitor(
    web.MediaStream stream,
    AudioLevelCallback onLevel, {
    bool retried = false,
  }) {
    final existingCtx = retried ? null : _audioCtx;
    if (retried) {
      _stopLevelMonitor();
    } else {
      _audioCtx = null;
      _stopLevelMonitor();
    }
    try {
      // Analyser membaca stream mic asli (bukan clone): clone track mic asli
      // di Chrome bisa menghasilkan sinyal sunyi di Web Audio, sehingga bar
      // soundwave diam padahal MediaRecorder tetap merekam.
      final activeStream = stream;
      _monitorStream = null;

      final ctx = (existingCtx != null && existingCtx.state != 'closed')
          ? existingCtx
          : web.AudioContext();
      _audioCtx = ctx;
      try {
        if (ctx.state != 'running') ctx.resume();
      } catch (_) {}
      final src = ctx.createMediaStreamSource(activeStream);
      final analyser = ctx.createAnalyser()
        ..fftSize = 512
        ..smoothingTimeConstant = 0.25;
      // Near-zero (-100 dB) inaudible sink prevents Blink from culling gain=0 branches.
      final muteGain = ctx.createGain();
      muteGain.gain.value = 0.00001;
      src.connect(analyser);
      analyser.connect(muteGain);
      muteGain.connect(ctx.destination);
      _audioSrc = src;
      _analyser = analyser;
      _muteGain = muteGain;

      final floatBuf = Float32List(analyser.fftSize).toJS;
      final timeBuf = Uint8List(analyser.fftSize).toJS;
      final freqBuf = Uint8List(analyser.frequencyBinCount).toJS;
      var runningPeak = 0.025;
      var silentReads = 0;
      _levelTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
        final node = _analyser;
        final audioCtx = _audioCtx;
        if (node == null || _cancelled) return;
        try {
          if (audioCtx != null && audioCtx.state != 'running') {
            audioCtx.resume();
          }
          var rms = 0.0;
          var peak = 0.0;
          var readFloat = false;
          try {
            node.getFloatTimeDomainData(floatBuf);
            final fData = floatBuf.toDart;
            if (fData.isNotEmpty) {
              var sumSq = 0.0;
              for (var i = 0; i < fData.length; i++) {
                final s = fData[i];
                final a = s.abs();
                if (a > peak) peak = a;
                sumSq += s * s;
              }
              rms = math.sqrt(sumSq / fData.length);
              readFloat = true;
            }
          } catch (_) {}
          if (!readFloat) {
            node.getByteTimeDomainData(timeBuf);
            final data = timeBuf.toDart;
            if (data.isNotEmpty) {
              var sumSq = 0.0;
              for (var i = 0; i < data.length; i++) {
                final norm = (data[i] - 128) / 128.0;
                final a = norm.abs();
                if (a > peak) peak = a;
                sumSq += norm * norm;
              }
              rms = math.sqrt(sumSq / data.length);
            }
          }
          // Mic asli selalu punya noise floor; nol mutlak berturut-turut
          // berarti graph Web Audio tidak menerima sinyal. Bangun ulang sekali.
          if (peak == 0.0) {
            silentReads++;
            if (silentReads == 30 && !retried && !_cancelled) {
              final s = _stream;
              if (s != null) {
                scheduleMicrotask(
                  () => _startLevelMonitor(s, onLevel, retried: true),
                );
                return;
              }
            }
          } else {
            silentReads = 0;
          }
          var energy = math.max(rms * 1.6, peak * 0.85);
          if (energy <= 0.001) {
            node.getByteFrequencyData(freqBuf);
            final fBins = freqBuf.toDart;
            var fPeak = 0;
            for (var i = 0; i < fBins.length; i++) {
              if (fBins[i] > fPeak) fPeak = fBins[i];
            }
            if (fPeak > 3) energy = (fPeak / 255.0) * 0.25;
          }
          // Adaptive running peak keeps quiet laptop mics just as responsive as loud mics.
          runningPeak = math.max(0.014, math.max(energy, runningPeak * 0.96));
          final level = energy < 0.001
              ? 0.05
              : (0.12 +
                        0.88 *
                            math.pow(
                              (energy / runningPeak).clamp(0.0, 1.0),
                              0.58,
                            ))
                    .clamp(0.05, 1.0);
          onLevel(level);
        } catch (_) {}
      });
    } catch (_) {
      try {
        existingCtx?.close();
      } catch (_) {}
      var tick = 0;
      _levelTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
        if (_cancelled) return;
        tick++;
        onLevel(0.22 + 0.18 * math.sin(tick * 0.7).abs());
      });
    }
  }

  void _stopLevelMonitor() {
    _levelTimer?.cancel();
    _levelTimer = null;
    try {
      _audioSrc?.disconnect();
    } catch (_) {}
    try {
      _analyser?.disconnect();
    } catch (_) {}
    try {
      _muteGain?.disconnect();
    } catch (_) {}
    try {
      _audioCtx?.close();
    } catch (_) {}
    final mon = _monitorStream;
    _monitorStream = null;
    if (mon != null) {
      for (final t in mon.getTracks().toDart) {
        try {
          t.stop();
        } catch (_) {}
      }
    }
    _audioSrc = null;
    _analyser = null;
    _muteGain = null;
    _audioCtx = null;
  }

  Future<void> start({AudioLevelCallback? onLevel}) async {
    cancel();
    _cancelled = false;
    _chunks.clear();
    // Create and unlock AudioContext inside user gesture before awaiting getUserMedia.
    if (onLevel != null) {
      try {
        final ctx = web.AudioContext();
        if (ctx.state != 'running') ctx.resume();
        _audioCtx = ctx;
      } catch (_) {}
    }
    final web.MediaStream stream;
    try {
      stream = await web.window.navigator.mediaDevices
          .getUserMedia(web.MediaStreamConstraints(audio: true.toJS))
          .toDart;
    } catch (_) {
      _stopLevelMonitor();
      rethrow;
    }
    _stream = stream;
    if (onLevel != null) {
      _startLevelMonitor(stream, onLevel);
    }
    final preferred = _pickMimeType();
    final recorder = preferred.isNotEmpty
        ? web.MediaRecorder(
            stream,
            web.MediaRecorderOptions(
              mimeType: preferred,
              audioBitsPerSecond: 32000,
            ),
          )
        : web.MediaRecorder(
            stream,
            web.MediaRecorderOptions(audioBitsPerSecond: 32000),
          );
    _recorder = recorder;
    _mimeType = recorder.mimeType.trim().isNotEmpty
        ? recorder.mimeType.trim()
        : (preferred.isNotEmpty ? preferred : 'audio/webm');

    _onDataJs = ((web.Event e) {
      final blobEvent = e as web.BlobEvent;
      if (blobEvent.data.size > 0) {
        _chunks.add(blobEvent.data);
      }
    }).toJS;

    _onStopJs = ((web.Event _) async {
      final comp = _stopCompleter;
      _stopCompleter = null;
      _stopStreamTracks();
      if (_cancelled || comp == null) return;
      if (_chunks.isEmpty) {
        if (!comp.isCompleted) comp.complete(null);
        return;
      }
      final rawMime = _mimeType.split(';').first.trim();
      final mime = rawMime.isEmpty ? 'audio/webm' : rawMime;
      final blob = web.Blob(_chunks.toJS, web.BlobPropertyBag(type: mime));
      try {
        const maxVoiceBytes = 5 * 1024 * 1024;
        if (blob.size > maxVoiceBytes) {
          throw const FormatException('file_too_large');
        }
        final bytes = await _readBlobAsBytes(blob);
        if (bytes.length > maxVoiceBytes) {
          throw const FormatException('file_too_large');
        }
        final elapsed = _startedAt == null
            ? 1
            : math.max(1, DateTime.now().difference(_startedAt!).inSeconds);
        if (!comp.isCompleted) {
          comp.complete(
            RecordedAudioData(
              mimeType: mime,
              sizeBytes: bytes.length,
              durationSeconds: elapsed,
              bytes: bytes,
              fileName: 'voice-note${_audioExtensionForMime(mime)}',
            ),
          );
        }
      } catch (err) {
        if (!comp.isCompleted) comp.completeError(err);
      } finally {
        _detachRecorderListeners();
      }
    }).toJS;

    _onErrorJs = ((web.Event _) {
      final comp = _stopCompleter;
      _stopCompleter = null;
      _stopStreamTracks();
      _detachRecorderListeners();
      if (comp != null && !comp.isCompleted) {
        comp.completeError(const FormatException('recording_failed'));
      }
    }).toJS;

    recorder.addEventListener('dataavailable', _onDataJs!);
    recorder.addEventListener('stop', _onStopJs!);
    recorder.addEventListener('error', _onErrorJs!);
    _startedAt = DateTime.now();
    recorder.start(250);
  }

  Future<RecordedAudioData?> stop() async {
    final rec = _recorder;
    if (rec == null || rec.state == 'inactive') {
      _stopStreamTracks();
      _detachRecorderListeners();
      return null;
    }
    final comp = _stopCompleter = Completer<RecordedAudioData?>();
    rec.stop();
    return comp.future;
  }

  void cancel() {
    _cancelled = true;
    final rec = _recorder;
    if (rec != null && rec.state != 'inactive') {
      try {
        rec.stop();
      } catch (_) {}
    }
    _stopStreamTracks();
    _detachRecorderListeners();
    _chunks.clear();
    final comp = _stopCompleter;
    _stopCompleter = null;
    if (comp != null && !comp.isCompleted) comp.complete(null);
  }

  void _stopStreamTracks() {
    _stopLevelMonitor();
    final s = _stream;
    _stream = null;
    if (s == null) return;
    for (final t in s.getTracks().toDart) {
      try {
        t.stop();
      } catch (_) {}
    }
  }

  void _detachRecorderListeners() {
    final rec = _recorder;
    _recorder = null;
    if (rec == null) return;
    if (_onDataJs != null) rec.removeEventListener('dataavailable', _onDataJs!);
    if (_onStopJs != null) rec.removeEventListener('stop', _onStopJs!);
    if (_onErrorJs != null) rec.removeEventListener('error', _onErrorJs!);
    _onDataJs = null;
    _onStopJs = null;
    _onErrorJs = null;
  }

  void dispose() => cancel();
}

Future<({List<double> peaks, double durationSeconds})?> decodeAudioWaveform(
  Uint8List bytes, {
  int barCount = 36,
}) async {
  if (bytes.isEmpty || barCount <= 0) return null;
  web.AudioContext? ctx;
  try {
    ctx = web.AudioContext();
    // Copy and slice ArrayBuffer so decodeAudioData never detaches the caller's view.
    final jsU8 = Uint8List.fromList(bytes).toJS;
    final jsObj = jsU8 as JSObject;
    final rawBuf = jsObj.getProperty<JSObject>('buffer'.toJS);
    final byteOffset =
        (jsObj.getProperty<JSAny?>('byteOffset'.toJS)?.dartify() as num?)
            ?.toInt() ??
        0;
    final byteLen =
        (jsObj.getProperty<JSAny?>('byteLength'.toJS)?.dartify() as num?)
            ?.toInt() ??
        bytes.length;
    final sliced = rawBuf.callMethod<JSArrayBuffer>(
      'slice'.toJS,
      byteOffset.toJS,
      (byteOffset + byteLen).toJS,
    );
    final audioBuf = await ctx.decodeAudioData(sliced).toDart;
    final chan = audioBuf.getChannelData(0).toDart;
    final dur = audioBuf.duration.isFinite && audioBuf.duration > 0
        ? audioBuf.duration
        : 0.0;
    if (chan.isEmpty) return null;
    final rawBins = List<double>.filled(barCount, 0.0);
    var maxBin = 0.0;
    for (var b = 0; b < barCount; b++) {
      final start = (b * chan.length) ~/ barCount;
      final end = math.max(start + 1, ((b + 1) * chan.length) ~/ barCount);
      final step = math.max(1, (end - start) ~/ 256);
      var sumSq = 0.0;
      var count = 0;
      var peak = 0.0;
      for (var i = start; i < end && i < chan.length; i += step) {
        final v = chan[i].abs();
        if (v > peak) peak = v;
        sumSq += v * v;
        count++;
      }
      final rms = count > 0 ? math.sqrt(sumSq / count) : 0.0;
      final energy = rms * 0.65 + peak * 0.35;
      rawBins[b] = energy;
      if (energy > maxBin) maxBin = energy;
    }
    final peaks = List<double>.generate(barCount, (i) {
      if (maxBin <= 0.001) return 0.14;
      final norm = (rawBins[i] / maxBin).clamp(0.0, 1.0);
      return (0.12 + 0.88 * math.pow(norm, 0.72)).clamp(0.12, 1.0);
    });
    return (peaks: peaks, durationSeconds: dur);
  } catch (_) {
    return null;
  } finally {
    try {
      ctx?.close();
    } catch (_) {}
  }
}

class WebAudioClipController {
  WebAudioClipController({
    required this.src,
    required this.onStateChanged,
    this.onError,
    this.fallbackDurationSeconds = 0,
  }) : _fallbackDuration = fallbackDurationSeconds;

  final String src;
  final AudioClipStateCallback onStateChanged;
  final void Function()? onError;
  final double fallbackDurationSeconds;

  web.HTMLAudioElement? _audio;
  Timer? _progressTimer;
  JSFunction? _onTimeJs;
  JSFunction? _onMetaJs;
  JSFunction? _onPlayJs;
  JSFunction? _onPauseJs;
  JSFunction? _onEndedJs;
  JSFunction? _onErrJs;
  bool _disposed = false;
  double _playbackRate = 1.0;
  double _fallbackDuration;

  void setFallbackDuration(double seconds) {
    if (seconds.isFinite && seconds > 0) {
      _fallbackDuration = seconds;
    }
  }

  double _effectiveDuration(web.HTMLAudioElement audio) {
    final dur = audio.duration;
    if (dur.isFinite && dur > 0) return dur;
    return _fallbackDuration > 0 ? _fallbackDuration : 0.0;
  }

  void _stopProgressTimer() {
    _progressTimer?.cancel();
    _progressTimer = null;
  }

  web.HTMLAudioElement _ensureAudio() {
    if (_audio != null) return _audio!;
    final audio = web.HTMLAudioElement()
      ..preload = 'metadata'
      ..playbackRate = _playbackRate
      ..src = src;

    void emit() {
      if (_disposed) return;
      final validDur = _effectiveDuration(audio);
      final cur = audio.currentTime.isFinite ? audio.currentTime : 0.0;
      final progress = validDur > 0 ? (cur / validDur).clamp(0.0, 1.0) : 0.0;
      onStateChanged(!audio.paused && !audio.ended, progress, validDur);
    }

    _onTimeJs = ((web.Event _) => emit()).toJS;
    _onMetaJs = ((web.Event _) => emit()).toJS;
    _onPlayJs = ((web.Event _) {
      _stopProgressTimer();
      _progressTimer = Timer.periodic(
        const Duration(milliseconds: 60),
        (_) => emit(),
      );
      emit();
    }).toJS;
    _onPauseJs = ((web.Event _) {
      _stopProgressTimer();
      emit();
    }).toJS;
    _onEndedJs = ((web.Event _) {
      _stopProgressTimer();
      if (_disposed) return;
      final validDur = _effectiveDuration(audio);
      onStateChanged(false, 0.0, validDur);
    }).toJS;
    _onErrJs = ((web.Event _) {
      _stopProgressTimer();
      if (!_disposed) onError?.call();
    }).toJS;

    audio.addEventListener('timeupdate', _onTimeJs!);
    audio.addEventListener('loadedmetadata', _onMetaJs!);
    audio.addEventListener('play', _onPlayJs!);
    audio.addEventListener('pause', _onPauseJs!);
    audio.addEventListener('ended', _onEndedJs!);
    audio.addEventListener('error', _onErrJs!);
    _audio = audio;
    return audio;
  }

  Future<void> toggle() async {
    final audio = _ensureAudio();
    if (audio.paused || audio.ended) {
      if (audio.ended) audio.currentTime = 0;
      try {
        await audio.play().toDart;
      } catch (_) {
        if (!_disposed) onError?.call();
      }
    } else {
      audio.pause();
    }
  }

  void pause() {
    _stopProgressTimer();
    _audio?.pause();
  }

  void setPlaybackRate(double rate) {
    _playbackRate = rate;
    _audio?.playbackRate = rate;
  }

  void seek(double ratio) {
    final audio = _audio;
    if (audio == null) return;
    final dur = _effectiveDuration(audio);
    if (dur > 0) {
      final clamped = ratio.clamp(0.0, 1.0);
      audio.currentTime = dur * clamped;
      if (!_disposed) {
        onStateChanged(!audio.paused && !audio.ended, clamped, dur);
      }
    }
  }

  void dispose() {
    _disposed = true;
    _stopProgressTimer();
    final audio = _audio;
    _audio = null;
    if (audio == null) return;
    try {
      audio.pause();
    } catch (_) {}
    if (_onTimeJs != null) audio.removeEventListener('timeupdate', _onTimeJs!);
    if (_onMetaJs != null) {
      audio.removeEventListener('loadedmetadata', _onMetaJs!);
    }
    if (_onPlayJs != null) audio.removeEventListener('play', _onPlayJs!);
    if (_onPauseJs != null) audio.removeEventListener('pause', _onPauseJs!);
    if (_onEndedJs != null) audio.removeEventListener('ended', _onEndedJs!);
    if (_onErrJs != null) audio.removeEventListener('error', _onErrJs!);
    audio.src = '';
  }
}

String? _notifWavUrl;
web.HTMLAudioElement? _notifAudioEl;
bool _notifHtmlAudioUnlocked = false;
bool _notifHtmlAudioUnlocking = false;
int _notifPlaySeq = 0;
web.AudioContext? _notifAudioCtx;
bool _notifUnlockerInstalled = false;
int _lastNotifSoundAtMs = 0;

bool isPageForeground() {
  try {
    return web.document.visibilityState == 'visible' && web.document.hasFocus();
  } catch (_) {
    return true;
  }
}

web.HTMLAudioElement _ensureNotifAudioEl() {
  final existing = _notifAudioEl;
  if (existing != null) return existing;
  final url = _notifWavUrl ??=
      createBlobUrl(buildNotificationChimeWavBytes(), 'audio/wav');
  final el = web.HTMLAudioElement()
    ..preload = 'auto'
    ..volume = 0.92
    ..src = url;
  _notifAudioEl = el;
  return el;
}

void installNotificationSoundUnlocker() {
  if (_notifUnlockerInstalled) return;
  _notifUnlockerInstalled = true;
  void unlock(web.Event _) {
    try {
      if (!_notifHtmlAudioUnlocked && !_notifHtmlAudioUnlocking) {
        final el = _ensureNotifAudioEl();
        if (el.paused) {
          final mySeq = ++_notifPlaySeq;
          _notifHtmlAudioUnlocking = true;
          el.muted = true;
          el.volume = 0.0;
          unawaited(
            el.play().toDart.then(
              (_) {
                if (_notifPlaySeq == mySeq) {
                  try {
                    el.pause();
                    el.currentTime = 0.0;
                  } catch (_) {}
                  el.muted = false;
                  el.volume = 0.92;
                  _notifHtmlAudioUnlocking = false;
                }
                _notifHtmlAudioUnlocked = true;
              },
              onError: (_) {
                if (_notifPlaySeq == mySeq) {
                  el.muted = false;
                  el.volume = 0.92;
                  _notifHtmlAudioUnlocking = false;
                }
              },
            ),
          );
        }
      }
    } catch (_) {
      _notifHtmlAudioUnlocking = false;
    }

    try {
      final ctx = _notifAudioCtx ??= web.AudioContext();
      if (ctx.state != 'running') {
        unawaited(ctx.resume().toDart.then((_) {}, onError: (_) {}));
        try {
          final buf = ctx.createBuffer(1, 1, 22050);
          final src = ctx.createBufferSource();
          src.buffer = buf;
          src.connect(ctx.destination);
          src.start(0);
        } catch (_) {}
      }
    } catch (_) {}
  }

  final jsUnlock = unlock.toJS;
  final capture = true.toJS;
  web.window.addEventListener('click', jsUnlock, capture);
  web.window.addEventListener('mousedown', jsUnlock, capture);
  web.window.addEventListener('pointerdown', jsUnlock, capture);
  web.window.addEventListener('touchend', jsUnlock, capture);
  web.window.addEventListener('keydown', jsUnlock, capture);

  web.document.addEventListener(
    'visibilitychange',
    ((web.Event _) {
      try {
        final ctx = _notifAudioCtx;
        if (web.document.visibilityState == 'visible' &&
            ctx != null &&
            ctx.state != 'running') {
          unawaited(ctx.resume().toDart.then((_) {}, onError: (_) {}));
        }
      } catch (_) {}
    }).toJS,
  );
}

void playNotificationSound({bool force = false}) {
  final nowMs = DateTime.now().millisecondsSinceEpoch;
  if (!force && nowMs - _lastNotifSoundAtMs < 900) return;
  _lastNotifSoundAtMs = nowMs;
  try {
    ++_notifPlaySeq;
    _notifHtmlAudioUnlocking = false;
    final el = _ensureNotifAudioEl();
    el.muted = false;
    el.volume = 0.92;
    try {
      el.pause();
      el.currentTime = 0.0;
    } catch (_) {}
    unawaited(
      el.play().toDart.then(
        (_) {
          _notifHtmlAudioUnlocked = true;
        },
        onError: (_) => _playNotificationViaWebAudio(nowMs),
      ),
    );
  } catch (_) {
    _playNotificationViaWebAudio(nowMs);
  }
}

void _playNotificationViaWebAudio(int startedAt) {
  try {
    final ctx = _notifAudioCtx ??= web.AudioContext();
    if (ctx.state != 'running') {
      unawaited(
        ctx.resume().toDart.then(
          (_) {
            if (ctx.state == 'running' &&
                DateTime.now().millisecondsSinceEpoch - startedAt < 1500) {
              _playNotifChime(ctx);
            }
          },
          onError: (_) {},
        ),
      );
      return;
    }
    _playNotifChime(ctx);
  } catch (_) {}
}

void _playNotifChime(web.AudioContext ctx) {
  final t0 = ctx.currentTime + 0.01;
  _scheduleNotifTone(ctx, freq: 880.0, start: t0, duration: 0.19, peak: 0.26);
  _scheduleNotifTone(ctx, freq: 1760.0, start: t0, duration: 0.17, peak: 0.08);
  _scheduleNotifTone(
    ctx,
    freq: 1318.51,
    start: t0 + 0.10,
    duration: 0.30,
    peak: 0.32,
  );
  _scheduleNotifTone(
    ctx,
    freq: 2637.02,
    start: t0 + 0.10,
    duration: 0.26,
    peak: 0.08,
  );
}

void _scheduleNotifTone(
  web.AudioContext ctx, {
  required double freq,
  required double start,
  required double duration,
  required double peak,
}) {
  final osc = ctx.createOscillator();
  final gain = ctx.createGain();
  osc.type = 'sine';
  osc.frequency.setValueAtTime(freq, start);
  gain.gain.setValueAtTime(0.0001, start);
  gain.gain.linearRampToValueAtTime(peak, start + 0.015);
  gain.gain.exponentialRampToValueAtTime(0.0001, start + duration);
  osc.connect(gain);
  gain.connect(ctx.destination);
  osc.start(start);
  osc.stop(start + duration + 0.01);
}
