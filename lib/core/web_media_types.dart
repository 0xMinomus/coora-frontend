import 'dart:math' as math;
import 'dart:typed_data';

class PickedFileData {
  const PickedFileData({
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    this.dataUrl = '',
    this.bytes,
  });

  final String name;
  final String mimeType;
  final int sizeBytes;
  final String dataUrl;
  final Uint8List? bytes;
}

class PickedRawImage {
  const PickedRawImage({
    required this.name,
    required this.dataUrl,
    required this.bytes,
    required this.width,
    required this.height,
  });

  final String name;
  final String dataUrl;
  final Uint8List bytes;
  final int width;
  final int height;
}

class RecordedAudioData {
  const RecordedAudioData({
    required this.mimeType,
    required this.sizeBytes,
    required this.durationSeconds,
    this.dataUrl = '',
    this.bytes,
    this.fileName = 'voice-note.webm',
  });

  final String mimeType;
  final int sizeBytes;
  final int durationSeconds;
  final String dataUrl;
  final Uint8List? bytes;
  final String fileName;
}

typedef AudioClipStateCallback =
    void Function(bool playing, double progress, double durationSeconds);

typedef AudioLevelCallback = void Function(double level);

/// Menghitung kotak crop persegi pada koordinat piksel sumber dari viewport pratinjau persegi.
({double x, double y, double size}) computeSquareCropRect({
  required int imageWidth,
  required int imageHeight,
  required double viewportSize,
  required double scale,
  required double offsetX,
  required double offsetY,
}) {
  if (imageWidth <= 0 || imageHeight <= 0 || viewportSize <= 0) {
    return (x: 0, y: 0, size: 1);
  }
  final safeScale = scale < 1.0 ? 1.0 : scale;
  final minSide = math.min(imageWidth, imageHeight).toDouble();
  final baseScale = viewportSize / minSide;
  final effScale = baseScale * safeScale;
  final dispW = imageWidth * effScale;
  final dispH = imageHeight * effScale;
  final maxOffX = math.max(0.0, (dispW - viewportSize) / 2);
  final maxOffY = math.max(0.0, (dispH - viewportSize) / 2);
  final clampedX = offsetX.clamp(-maxOffX, maxOffX);
  final clampedY = offsetY.clamp(-maxOffY, maxOffY);
  final imgLeft = (viewportSize - dispW) / 2 + clampedX;
  final imgTop = (viewportSize - dispH) / 2 + clampedY;
  final cropSize = (viewportSize / effScale).clamp(1.0, minSide);
  final cropX = (-imgLeft / effScale).clamp(
    0.0,
    math.max(0.0, imageWidth - cropSize),
  );
  final cropY = (-imgTop / effScale).clamp(
    0.0,
    math.max(0.0, imageHeight - cropSize),
  );
  return (
    x: cropX.toDouble(),
    y: cropY.toDouble(),
    size: cropSize.toDouble(),
  );
}
