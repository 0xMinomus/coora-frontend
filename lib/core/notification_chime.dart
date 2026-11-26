import 'dart:math' as math;
import 'dart:typed_data';

/// Menghasilkan audio chime 16-bit PCM WAV (22050 Hz mono) untuk fallback
/// <audio> lintas browser termasuk Safari/Chrome di macOS.
Uint8List buildNotificationChimeWavBytes() {
  const sampleRate = 22050;
  const durationSec = 0.42;
  final numSamples = (sampleRate * durationSec).round(); // 9261 samples
  final dataBytes = numSamples * 2;
  final bytes = Uint8List(44 + dataBytes);
  final bd = ByteData.view(bytes.buffer);

  // Header RIFF/WAVE
  bytes[0] = 0x52; // R
  bytes[1] = 0x49; // I
  bytes[2] = 0x46; // F
  bytes[3] = 0x46; // F
  bd.setUint32(4, 36 + dataBytes, Endian.little);
  bytes[8] = 0x57; // W
  bytes[9] = 0x41; // A
  bytes[10] = 0x56; // V
  bytes[11] = 0x45; // E

  // Subchunk "fmt "
  bytes[12] = 0x66; // f
  bytes[13] = 0x6d; // m
  bytes[14] = 0x74; // t
  bytes[15] = 0x20; // ' '
  bd.setUint32(16, 16, Endian.little); // PCM header size
  bd.setUint16(20, 1, Endian.little); // AudioFormat = 1 (PCM)
  bd.setUint16(22, 1, Endian.little); // NumChannels = 1 (Mono)
  bd.setUint32(24, sampleRate, Endian.little);
  bd.setUint32(28, sampleRate * 2, Endian.little); // ByteRate
  bd.setUint16(32, 2, Endian.little); // BlockAlign
  bd.setUint16(34, 16, Endian.little); // BitsPerSample

  // Subchunk "data"
  bytes[36] = 0x64; // d
  bytes[37] = 0x61; // a
  bytes[38] = 0x74; // t
  bytes[39] = 0x61; // a
  bd.setUint32(40, dataBytes, Endian.little);

  const twoPi = 2.0 * math.pi;
  for (var i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    var mix = 0.0;

    // Nada 1: A5 (880 Hz) + harmonik ke-2 (1760 Hz) pada 0.00..0.19s
    if (t >= 0.0 && t <= 0.19) {
      final attack = t < 0.008 ? (t / 0.008) : 1.0;
      final decay = math.exp(-15.0 * math.max(0.0, t - 0.008));
      final tail = t > 0.178 ? ((0.19 - t) / 0.012).clamp(0.0, 1.0) : 1.0;
      final env = attack * decay * tail;
      final wave =
          math.sin(twoPi * 880.0 * t) + 0.30 * math.sin(twoPi * 1760.0 * t);
      mix += wave * 0.36 * env;
    }

    // Nada 2: E6 (1318.51 Hz) + harmonik ke-2 (2637.02 Hz) pada 0.10..0.40s
    if (t >= 0.10 && t <= 0.40) {
      final u = t - 0.10;
      final attack = u < 0.008 ? (u / 0.008) : 1.0;
      final decay = math.exp(-11.0 * math.max(0.0, u - 0.008));
      final tail = u > 0.288 ? ((0.30 - u) / 0.012).clamp(0.0, 1.0) : 1.0;
      final env = attack * decay * tail;
      final wave =
          math.sin(twoPi * 1318.51 * u) + 0.25 * math.sin(twoPi * 2637.02 * u);
      mix += wave * 0.42 * env;
    }

    final clamped = mix.clamp(-0.95, 0.95);
    final pcm = (clamped * 32767.0).round().clamp(-32768, 32767);
    bd.setInt16(44 + i * 2, pcm, Endian.little);
  }

  return bytes;
}
