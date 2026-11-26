import 'package:material_ui/material_ui.dart';

/// Logo "G" Google resmi (warna dan bentuk dari aset branding Google Sign-In),
/// digambar langsung tanpa paket SVG. Dipakai di tombol "Lanjutkan dengan
/// Google"; pedoman Google menaruh G berwarna di atas latar putih.
class GoogleGLogo extends StatelessWidget {
  const GoogleGLogo({super.key, this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: const _GPainter()),
  );
}

/// G di dalam kotak putih bersudut, untuk tombol berwarna (kobalt).
class GoogleGBadge extends StatelessWidget {
  const GoogleGBadge({super.key, this.size = 24});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: const Color(0xFFFFFFFF),
      borderRadius: BorderRadius.circular(size * .22),
    ),
    child: GoogleGLogo(size: size * .68),
  );
}

class _GPainter extends CustomPainter {
  const _GPainter();

  static const _parts = <(int, String)>[
    (
      0xFFEA4335,
      'M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z',
    ),
    (
      0xFF4285F4,
      'M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z',
    ),
    (
      0xFFFBBC05,
      'M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z',
    ),
    (
      0xFF34A853,
      'M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z',
    ),
  ];

  static final _paths = [for (final p in _parts) _parse(p.$2)];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);
    for (var i = 0; i < _parts.length; i++) {
      canvas.drawPath(
        _paths[i],
        Paint()
          ..color = Color(_parts[i].$1)
          ..isAntiAlias = true,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;

  /// Parser minimal untuk perintah yang dipakai path di atas:
  /// M, L, H, V, C, S, Z (huruf besar absolut, huruf kecil relatif).
  static Path _parse(String d) {
    final tokens = RegExp(
      r'[MmLlHhVvCcSsZz]|-?(?:\d+\.?\d*|\.\d+)',
    ).allMatches(d).map((m) => m.group(0)!).toList();
    final path = Path();
    var i = 0;
    var cmd = 'M';
    var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0;
    double? lcx, lcy; // titik kontrol kubik terakhir, untuk S
    bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
    double n() => double.parse(tokens[i++]);
    while (i < tokens.length) {
      if (isCmd(tokens[i])) cmd = tokens[i++];
      final rel = cmd == cmd.toLowerCase();
      switch (cmd.toUpperCase()) {
        case 'M':
          final nx = n(), ny = n();
          x = rel ? x + nx : nx;
          y = rel ? y + ny : ny;
          sx = x;
          sy = y;
          path.moveTo(x, y);
          cmd = rel ? 'l' : 'L';
          lcx = null;
        case 'L':
          final nx = n(), ny = n();
          x = rel ? x + nx : nx;
          y = rel ? y + ny : ny;
          path.lineTo(x, y);
          lcx = null;
        case 'H':
          final nx = n();
          x = rel ? x + nx : nx;
          path.lineTo(x, y);
          lcx = null;
        case 'V':
          final ny = n();
          y = rel ? y + ny : ny;
          path.lineTo(x, y);
          lcx = null;
        case 'C':
          var x1 = n(), y1 = n(), x2 = n(), y2 = n(), ex = n(), ey = n();
          if (rel) {
            x1 += x;
            y1 += y;
            x2 += x;
            y2 += y;
            ex += x;
            ey += y;
          }
          path.cubicTo(x1, y1, x2, y2, ex, ey);
          lcx = x2;
          lcy = y2;
          x = ex;
          y = ey;
        case 'S':
          var x2 = n(), y2 = n(), ex = n(), ey = n();
          if (rel) {
            x2 += x;
            y2 += y;
            ex += x;
            ey += y;
          }
          final x1 = lcx == null ? x : 2 * x - lcx;
          final y1 = lcy == null ? y : 2 * y - lcy;
          path.cubicTo(x1, y1, x2, y2, ex, ey);
          lcx = x2;
          lcy = y2;
          x = ex;
          y = ey;
        case 'Z':
          path.close();
          x = sx;
          y = sy;
          lcx = null;
      }
    }
    return path;
  }
}
