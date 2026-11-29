import 'dart:typed_data';

import 'web_media_types.dart';

void saveSessionStorage(String key, String value) {}

String? takeSessionStorage(String key) => null;

void replaceBrowserPath(String path) {}

void assignBrowserLocation(String url) {}

String currentBrowserPath() => '/';

void setAuthCookie(bool signedIn) {}

bool openExternalTabWeb(String url) => false;

String createBlobUrl(Uint8List bytes, String mimeType) => '';

void revokeBlobUrl(String url) {}

void downloadBytes(Uint8List bytes, String mimeType, String fileName) {}

Future<PickedRawImage?> pickRawImageData() async => null;

Future<String> cropImageDataUrl(
  String sourceDataUrl, {
  required double cropX,
  required double cropY,
  required double cropSize,
  int outputSize = 256,
  double quality = 0.84,
}) async => sourceDataUrl;

Future<String?> pickCroppedImageDataUrl({
  int size = 256,
  double quality = 0.82,
}) async => null;

Future<PickedFileData?> pickChatImageData({
  int maxBytes = 10 * 1024 * 1024,
}) async => null;

Future<PickedFileData?> pickChatFileData({
  int maxBytes = 10 * 1024 * 1024,
}) async => null;

void downloadDataUrl(String dataUrl, String fileName) {}

Future<({List<double> peaks, double durationSeconds})?> decodeAudioWaveform(
  Uint8List bytes, {
  int barCount = 36,
}) async => null;

void installNotificationSoundUnlocker() {}

void playNotificationSound({bool force = false}) {}

bool isPageForeground() => true;

class VoiceNoteRecorder {
  Future<void> start({AudioLevelCallback? onLevel}) async {
    throw UnsupportedError('Voice note recording is only supported on web.');
  }

  Future<RecordedAudioData?> stop() async => null;

  void cancel() {}

  void dispose() {}
}

class WebAudioClipController {
  WebAudioClipController({
    required this.src,
    required this.onStateChanged,
    this.onError,
    this.fallbackDurationSeconds = 0,
  });

  final String src;
  final AudioClipStateCallback onStateChanged;
  final void Function()? onError;
  final double fallbackDurationSeconds;

  void setFallbackDuration(double seconds) {}

  Future<void> toggle() async {}

  void pause() {}

  void setPlaybackRate(double rate) {}

  void seek(double ratio) {}

  void dispose() {}
}
