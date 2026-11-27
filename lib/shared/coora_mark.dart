import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Tanda semut Coora (27 Nov 2026, dari sketsa Anggra).
///
/// Geometri sama persis dengan `coora-workspace/coora-logo/build.py`:
/// semua ukuran turun dari tebal garis [_w] dan celah [_g]. Ubah di sana
/// dulu, lalu samakan angka di sini.
class CooraMark extends StatelessWidget {
  const CooraMark({
    super.key,
    this.height = 32,
    required this.color,
    this.accent = CooraMark.amber,
  });

  /// Warna sinyal: hanya untuk ujung antena.
  static const amber = Color(0xFFFFB84D);

  /// Lebar tanda dibagi tingginya.
  static double get aspect => _Geo.width / _Geo.height;

  final double height;
  final Color color;

  /// Isi sama dengan [color] untuk versi satu warna.
  final Color accent;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: height * aspect,
    height: height,
    child: CustomPaint(painter: _MarkPainter(color, accent)),
  );
}

const double _w = 24, _g = 12; // tebal garis, celah
const double _rh = 34, _rt = 24; // kepala, toraks
const double _gx = 50, _gy = 56; // gaster
const double _ra = 34, _a0 = 22, _sweep = 100; // antena
const _legs = [(52.0, 24.0), (124.0, 24.0)]; // (sudut dari atas, panjang)
const double _kr = 15; // ujung antena
const double _bandR = 84, _bandY = 18; // garis ruas gaster

double _rad(double deg) => deg * math.pi / 180;

/// Titik pada jarak [r] dan sudut [a] (derajat dari atas, searah jarum jam).
Offset _p(double r, double a, [Offset c = Offset.zero]) =>
    c + Offset(r * math.sin(_rad(a)), -r * math.cos(_rad(a)));

abstract final class _Geo {
  static const thorax = Offset(0, _rh + _g + _rt);
  static const gaster = Offset(0, _rh + _g + _rt + _rt + _g + _gy);
  static const r0 = _rh + _g + _w / 2; // jari-jari pangkal antena
  static const rl = _rt + _g + _w / 2; // jari-jari pangkal kaki

  static Offset get antennaBase => _p(r0, _a0);
  static Offset get tip {
    final b = antennaBase;
    final a = _rad(180 + _sweep);
    return Offset(b.dx + _ra + _ra * math.cos(a), b.dy + _ra * math.sin(a));
  }

  static double get top => tip.dy - _kr;
  static double get bottom => gaster.dy + _gy + 6;
  static double get half => tip.dx + _kr;
  static double get width => 2 * half;
  static double get height => bottom - top;
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color, this.accent);
  final Color color, accent;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.height / _Geo.height;
    canvas
      ..save()
      ..scale(k)
      ..translate(_Geo.half, -_Geo.top);

    final fill = Paint()..color = color;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _w
      ..strokeCap = StrokeCap.round;

    canvas.saveLayer(
      Rect.fromLTRB(-_Geo.half, _Geo.top, _Geo.half, _Geo.bottom),
      Paint(),
    );
    // antena: busur dari kepala, naik lalu mekar keluar
    final b = _Geo.antennaBase;
    canvas
      ..drawArc(
        Rect.fromCircle(center: Offset(b.dx + _ra, b.dy), radius: _ra),
        math.pi,
        _rad(_sweep),
        false,
        line,
      )
      ..drawArc(
        Rect.fromCircle(center: Offset(-b.dx - _ra, b.dy), radius: _ra),
        _rad(360 - _sweep),
        _rad(_sweep),
        false,
        line,
      );
    for (final (a, len) in _legs) {
      for (final s in const [-1.0, 1.0]) {
        canvas.drawLine(
          _p(_Geo.rl, a * s, _Geo.thorax),
          _p(_Geo.rl + len, a * s, _Geo.thorax),
          line,
        );
      }
    }
    canvas
      ..drawCircle(Offset.zero, _rh, fill)
      ..drawCircle(_Geo.thorax, _rt, fill)
      ..drawPath(_drop(), fill)
      // garis ruas dipotong dari gaster
      ..drawArc(
        Rect.fromCircle(
          center: Offset(0, _Geo.gaster.dy + _bandR - _bandY),
          radius: _bandR,
        ),
        _rad(228),
        _rad(84),
        false,
        Paint()
          ..blendMode = BlendMode.clear
          ..style = PaintingStyle.stroke
          ..strokeWidth = _g
          ..strokeCap = StrokeCap.round,
      )
      ..restore();

    final t = _Geo.tip;
    final knob = Paint()..color = accent;
    canvas
      ..drawCircle(t, _kr, knob)
      ..drawCircle(Offset(-t.dx, t.dy), _kr, knob)
      ..restore();
  }

  /// Gaster tetes: atas bulat, bawah meruncing halus.
  Path _drop() {
    final cy = _Geo.gaster.dy, t = cy - _gy, b = cy + _gy + 6;
    return Path()
      ..moveTo(0, t)
      ..cubicTo(28, t, _gx, cy - 30, _gx, cy - 2)
      ..cubicTo(_gx, cy + 30, 24, b - 8, 0, b)
      ..cubicTo(-24, b - 8, -_gx, cy + 30, -_gx, cy - 2)
      ..cubicTo(-_gx, cy - 30, -28, t, 0, t)
      ..close();
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.color != color || old.accent != accent;
}
