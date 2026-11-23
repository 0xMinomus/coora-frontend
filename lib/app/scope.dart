import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../core/realtime.dart';
import '../core/session.dart';
import '../features/voice/voice_controller.dart';

/// Data Beranda dipakai bersama oleh sidebar dan halaman.
class HomeStore extends ChangeNotifier {
  HomeStore(this.session);
  final Session session;
  HomeData? data;
  Object? error;

  Future<HomeData> refresh() async {
    try {
      final d = await session.api.home();
      data = d;
      error = null;
      notifyListeners();
      return d;
    } catch (e) {
      error = e;
      notifyListeners();
      rethrow;
    }
  }

  void clear() {
    data = null;
    error = null;
    notifyListeners();
  }
}

class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.session,
    required this.home,
    required this.realtime,
    required this.voice,
    required super.child,
  });
  final Session session;
  final HomeStore home;
  final Realtime realtime;
  final VoiceController voice;

  static AppScope of(BuildContext c) =>
      c.getInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope old) => false;
}
