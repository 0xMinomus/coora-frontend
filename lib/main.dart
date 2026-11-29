import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';

import 'app/router.dart';
import 'app/scope.dart';
import 'app/theme.dart';
import 'core/page_cache.dart';
import 'core/realtime.dart';
import 'core/session.dart';
import 'core/web_media.dart';
import 'core/web_push.dart';
import 'features/files/files_keepalive.dart';
import 'features/voice/voice_controller.dart';
import 'features/voice/voice_presence.dart';
import 'shared/ui.dart';

Future<void> main() async {
  // Harus sebelum binding: rute awal dibaca saat binding dibuat, dan link
  // undangan serta callback Google bergantung padanya.
  usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  InputMode.install();
  installNotificationSoundUnlocker();
  await Prefs.load();
  final session = await Session.load();
  if (shouldScheduleDeferredSemantics(defaultTargetPlatform)) {
    // Aktifkan pohon semantik saat navigasi Tab atau audit pasif di landing tamu.
    _scheduleDeferredSemantics(
      enablePassiveTimer:
          !session.isSignedIn && isGuestLandingPath(currentBrowserPath()),
    );
  }
  if (session.isSignedIn) {
    unawaited(session.refreshProfile());
  }
  runApp(CooraApp(session: session));
}

/// Menentukan apakah path browser saat ini adalah halaman landing tamu (`/` atau `/welcome`).
bool isGuestLandingPath(String path) {
  var normalized = path.trim();
  while (normalized.length > 1 && normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized == '/' || normalized == '/welcome';
}

/// Pada iOS, macOS WebKit, dan Android Chrome, memaksa pohon semantik di awal
/// mengganggu input teks/IME; biarkan aktif sesuai permintaan screen reader.
bool shouldScheduleDeferredSemantics(TargetPlatform platform) =>
    platform != TargetPlatform.iOS &&
    platform != TargetPlatform.macOS &&
    platform != TargetPlatform.android;

/// Hanya aktifkan pohon semantik lewat keyboard saat pengguna menekan Tab di desktop.
bool shouldActivateSemanticsOnKey(KeyEvent event, TargetPlatform platform) =>
    platform != TargetPlatform.android &&
    event is KeyDownEvent &&
    event.logicalKey == LogicalKeyboardKey.tab;

void _scheduleDeferredSemantics({required bool enablePassiveTimer}) {
  if (!shouldScheduleDeferredSemantics(defaultTargetPlatform)) return;
  var activated = false;
  Timer? fallbackTimer;
  void Function(PointerEvent)? pointerRoute;
  bool Function(KeyEvent)? keyHandler;

  void removePointerRoute() {
    final route = pointerRoute;
    if (route == null) return;
    pointerRoute = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(route);
  }

  void removeKeyHandler() {
    final handler = keyHandler;
    if (handler == null) return;
    keyHandler = null;
    HardwareKeyboard.instance.removeHandler(handler);
  }

  void activate() {
    if (activated) return;
    activated = true;
    fallbackTimer?.cancel();
    fallbackTimer = null;
    removePointerRoute();
    removeKeyHandler();
    SemanticsBinding.instance.ensureSemantics();
  }

  // Jangan paksa pohon semantik dari sentuhan layar maupun klik/scroll
  // desktop nyata: membangun ratusan node DOM <flt-semantics> menjatuhkan FPS.
  // Screen reader tetap bisa mengaktifkan semantik lewat placeholder atau Tab,
  // dan timer 6500ms hanya berjalan di landing tamu untuk audit pasif (Lighthouse).
  pointerRoute = (PointerEvent event) {
    if (event.kind == PointerDeviceKind.touch ||
        event is PointerDownEvent ||
        event is PointerScrollEvent) {
      fallbackTimer?.cancel();
      fallbackTimer = null;
      removePointerRoute();
      removeKeyHandler();
    }
  };
  keyHandler = (KeyEvent event) {
    if (shouldActivateSemanticsOnKey(event, defaultTargetPlatform)) {
      activate();
    }
    return false;
  };

  GestureBinding.instance.pointerRouter.addGlobalRoute(pointerRoute!);
  HardwareKeyboard.instance.addHandler(keyHandler!);
  if (enablePassiveTimer) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (activated || pointerRoute == null) return;
      fallbackTimer = Timer(const Duration(milliseconds: 6500), activate);
    });
  }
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
  late final _voicePresence = VoicePresenceStore(
    widget.session,
    activeCallWorkspaceId: () => _voice.inCall ? _voice.workspaceId : null,
    activeCallPeers: () => _voice.peers,
  );
  late final _onlinePresence = OnlinePresenceStore(widget.session);
  late final _mentions = MentionNotificationStore(widget.session);
  late final _fileWorkspaces = KeepAliveWorkspaceStore();
  late bool _wasSignedIn = widget.session.isSignedIn;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
    _mentions.ensureLoaded();
    _voice.onPresenceDirty = (wid) {
      _voicePresence.fetch(wid).then((_) {}, onError: (_) {});
      _home.scheduleRefresh();
    };
    _voice.onPeersChanged = _voicePresence.notifyVoiceChanged;
  }

  void _onSessionChanged() {
    final signedIn = widget.session.isSignedIn;
    if (_wasSignedIn && !signedIn) {
      _wasSignedIn = false;
      _home.clear();
      unawaited(_voice.leave());
      _realtime.closeAll();
      _onlinePresence.clear();
      _voicePresence.clear();
      _mentions.clear();
      _fileWorkspaces.clear();
      pageCache.clear();
      unawaited(unsubscribeWebPush());
    } else if (!_wasSignedIn && signedIn) {
      _wasSignedIn = true;
      _mentions.ensureLoaded();
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    _voice.onPresenceDirty = null;
    _voice.onPeersChanged = null;
    _realtime.closeAll();
    _fileWorkspaces.dispose();
    _home.dispose();
    _mentions.dispose();
    _onlinePresence.dispose();
    _voicePresence.dispose();
    _voice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    session: widget.session,
    home: _home,
    realtime: _realtime,
    voice: _voice,
    voicePresence: _voicePresence,
    onlinePresence: _onlinePresence,
    mentions: _mentions,
    fileWorkspaces: _fileWorkspaces,
    child: ListenableBuilder(
      listenable: Listenable.merge([Prefs.darkMode, Prefs.language]),
      builder: (context, _) {
        final dark = Prefs.darkMode.value;
        final lang = Prefs.language.value;
        C.dark = dark;
        L10n.lang = lang;
        return MaterialApp.router(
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
                child: KeyedSubtree(
                  key: ValueKey('app-$dark-$lang'),
                  child: child!,
                ),
              );
            },
          ),
        );
      },
    ),
  );
}
