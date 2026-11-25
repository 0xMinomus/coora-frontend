import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';

import 'app/router.dart';
import 'app/scope.dart';
import 'app/theme.dart';
import 'core/realtime.dart';
import 'core/session.dart';
import 'features/voice/voice_controller.dart';
import 'shared/ui.dart';

Future<void> main() async {
  // Harus sebelum binding: rute awal dibaca saat binding dibuat, dan link
  // undangan serta callback Google bergantung padanya.
  usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  // Flutter web menggambar ke canvas; pohon semantik dibangun terpisah dari
  // frame pertama supaya keduanya tidak menjadi satu tugas panjang di HP.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    Timer(const Duration(milliseconds: 600), () {
      SemanticsBinding.instance.ensureSemantics();
    });
  });
  InputMode.install();
  await Prefs.load();
  final session = await Session.load();
  runApp(CooraApp(session: session));
}

class CooraApp extends StatefulWidget {
  const CooraApp({super.key, required this.session});
  final Session session;

  @override
  State<CooraApp> createState() => _CooraAppState();
}

class _CooraAppState extends State<CooraApp> {
  late final _router = buildRouter(widget.session);
  late final _home = HomeStore(widget.session);
  late final _realtime = Realtime(widget.session);
  late final _voice = VoiceController(widget.session);

  @override
  Widget build(BuildContext context) => AppScope(
    session: widget.session,
    home: _home,
    realtime: _realtime,
    voice: _voice,
    child: MaterialApp.router(
      title: 'Coora',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      routerConfig: _router,
      // Preferensi "Kurangi animasi" ikut mematikan transisi di semua layar.
      builder: (context, child) => ValueListenableBuilder(
        valueListenable: Prefs.reduceMotion,
        builder: (context, reduce, _) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
              disableAnimations: mq.disableAnimations || reduce,
            ),
            child: child!,
          );
        },
      ),
    ),
  );
}
