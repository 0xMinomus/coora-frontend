import 'package:coora/app/theme.dart';
import 'package:coora/core/demo_api.dart';
import 'package:coora/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  test('Schedule color defaults to biru and parses custom palette', () {
    final s = Schedule.fromJson({
      'id': 's1',
      'title': 'Rapat',
      'starts_at': '2026-11-23T10:00:00Z',
      'ends_at': '2026-11-23T11:00:00Z',
    });
    expect(s.color, 'biru');
    expect(ScheduleColors.of('hijau').border, const Color(0xFF469080));
  });

  test('DemoApi resetDemo(empty: true) produces clean empty state', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final api = DemoApi(prefs);
    expect((await api.home()).workspaces, isNotEmpty);

    await api.resetDemo(empty: true);
    final emptyHome = await api.home();
    expect(emptyHome.hasWorkspace, isFalse);
    expect(emptyHome.workspaces, isEmpty);
    expect(emptyHome.myTasks, isEmpty);
  });
}
