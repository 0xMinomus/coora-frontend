import 'package:coora/app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _visibleLuminance(Color c) {
  // Warna tampil di atas latar sidebar.
  return Color.alphaBlend(c, C.canvas).computeLuminance();
}

void main() {
  test('menu aktif memudar tanpa menjadi lebih gelap', () {
    final from = _visibleLuminance(C.accentSubtle);
    final to = _visibleLuminance(C.clear);
    final floor = (from < to ? from : to) - 0.002;
    for (var i = 0; i <= 20; i++) {
      final mid = Color.lerp(C.accentSubtle, C.clear, i / 20)!;
      expect(_visibleLuminance(mid), greaterThanOrEqualTo(floor));
    }
  });
}
