import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../core/demo_api.dart';
import '../core/models.dart';
import '../core/models_collab.dart';
import '../core/page_cache.dart';
import '../core/realtime.dart';
import '../core/session.dart';
import '../core/web_media.dart';
import '../core/web_push.dart';
import '../features/files/files_keepalive.dart';
import '../features/files/files_page.dart';
import '../features/voice/voice_controller.dart';
import '../features/voice/voice_presence.dart';
import '../features/workspace/dialogs.dart';
import '../features/workspace/leave_workspace.dart';
import 'ui.dart';
import 'workspace_tile.dart';

export 'workspace_tile.dart';

const _railWidth = 64.0;
const _gutter = 12.0;

/// Kerangka aplikasi: satu navigasi di kiri, fitur workspace jadi submenunya.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  final _scaffold = GlobalKey<ScaffoldState>();
  KeepAliveWorkspaceStore? _fileWorkspaces;
  final _wsSubs = <String, StreamSubscription<RealtimeEvent>>{};
  HomeStore? _home;
  MentionNotificationStore? _mentions;
  VoicePresenceStore? _voicePresence;
  OnlinePresenceStore? _onlinePresence;
  VoiceController? _voice;
  Realtime? _realtime;
  Timer? _voiceSyncTimer;
  bool _searchOpen = false;
  bool _resizing = false;
  bool _calSyncQueued = false;
  final _alertedNotifIds = <String>{};
  int? _lastServerUnread;
  DateTime _lastDirectAlertAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _pushSyncedUserId;

  bool _rememberAlertedId(String id) {
    if (_alertedNotifIds.contains(id)) return false;
    if (_alertedNotifIds.length >= 200) {
      _alertedNotifIds.remove(_alertedNotifIds.first);
    }
    _alertedNotifIds.add(id);
    return true;
  }

  void _alertNotification({
    String? id,
    String? title,
    required String message,
    String? osBody,
    String? url,
  }) {
    if (id != null && id.isNotEmpty && !_rememberAlertedId(id)) return;
    _lastDirectAlertAt = DateTime.now();
    if (Prefs.notifSound.value) {
      playNotificationSound();
    }
    if (!isPageForeground() && webPushPermissionState() == 'granted') {
      unawaited(
        showOsNotification(
          title: (title != null && title.trim().isNotEmpty)
              ? title.trim()
              : 'Coora',
          body: (osBody != null && osBody.trim().isNotEmpty)
              ? osBody.trim()
              : message,
          tag: id != null && id.isNotEmpty ? 'coora-$id' : 'coora-notification',
          url: (url != null && url.isNotEmpty) ? url : '/notifications',
        ),
      );
    }
    if (mounted && message.trim().isNotEmpty) {
      toast(context, message);
    }
  }

  Future<void> _syncPushSubscriptionIfGranted(Session session) async {
    final uid = session.user?.id ?? '';
    if (demoMode || !session.isSignedIn || uid.isEmpty) return;
    if (_pushSyncedUserId == uid) return;
    _pushSyncedUserId = uid;
    if (!isWebPushSupported() || webPushPermissionState() != 'granted') return;
    try {
      final vapidKey = await session.api.pushVapidPublicKey();
      if (vapidKey.isEmpty) return;
      final sub = await syncWebPushIfGranted(vapidKey);
      if (sub != null) {
        await session.api.subscribePush(
          endpoint: sub.endpoint,
          p256dh: sub.p256dh,
          auth: sub.auth,
        );
      }
    } catch (_) {}
  }

  void _syncFileWorkspace(String location) {
    final id = activeFilesWorkspaceId(location);
    if (id != null) _fileWorkspaces?.touch(id);
  }

  String? _activeChatWorkspaceId(String location) {
    final seg = Uri.parse(location).pathSegments.where((s) => s.isNotEmpty).toList();
    if (seg.length == 3 && seg[0] == 'w' && seg[2] == 'chat') return seg[1];
    return null;
  }

  void _syncChatMentionsSeen() {
    final wid = _activeChatWorkspaceId(widget.location);
    if (wid != null) {
      _mentions?.markWorkspaceRead(wid);
    }
  }

  void _onHomeChanged() {
    final unread = _home?.data?.unread;
    if (unread == null) {
      _lastServerUnread = null;
    } else {
      final prev = _lastServerUnread;
      _lastServerUnread = unread;
      if (prev != null && unread > prev) {
        final recentDirect =
            DateTime.now().difference(_lastDirectAlertAt) <
            const Duration(seconds: 3);
        if (!recentDirect) {
          _alertNotification(
            title: 'Coora',
            message: tr(
              'Ada notifikasi baru.',
              'You have a new notification.',
            ),
            url: '/notifications',
          );
        }
      }
    }
    _syncWorkspaceStreams();
    _scheduleCalendarSeen();
  }

  void _scheduleCalendarSeen() {
    if (_calSyncQueued || !mounted) return;
    _calSyncQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _calSyncQueued = false;
      if (mounted) _syncCalendarSeen();
    });
  }

  void _syncCalendarSeen() {
    final home = _home;
    final data = home?.data;
    if (home == null || data == null) return;
    final uri = Uri.parse(widget.location);
    if (uri.path == '/calendar' || uri.path == '/kalender') {
      home.markCalendarSeen(count: _todayCount(data));
      return;
    }
    final seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (seg.length == 3 &&
        seg[0] == 'w' &&
        (seg[2] == 'calendar' || seg[2] == 'kalender')) {
      final wid = seg[1];
      home.markCalendarSeen(
        workspaceId: wid,
        count: _todayCount(data, workspaceId: wid),
      );
    }
  }

  void _syncActiveVoicePresence() {
    final home = _home;
    final presence = _voicePresence;
    final voice = _voice;
    if (home == null || presence == null) return;
    final workspaces = home.data?.workspaces ?? const <WorkspaceSummary>[];
    for (final w in workspaces) {
      final hasCached = presence.participantsOf(w.id).isNotEmpty;
      if (w.activeVoice <= 0 && !hasCached) continue;
      if (voice != null && voice.inCall && voice.workspaceId == w.id) {
        continue;
      }
      presence
          .fetchIfStale(w.id, maxAge: const Duration(seconds: 10))
          .then((_) {
            if (!mounted) return;
            final liveCount = presence.participantsOf(w.id).length;
            if (liveCount != w.activeVoice) {
              home.scheduleRefresh();
            }
          }, onError: (_) {});
    }
  }

  void _syncWorkspaceStreams() {
    final home = _home;
    final realtime = _realtime;
    final presence = _voicePresence;
    if (home == null || realtime == null || presence == null) return;
    final workspaces = home.data?.workspaces ?? const <WorkspaceSummary>[];
    if (workspaces.isNotEmpty) {
      _mentions?.syncFromWorkspaces(workspaces).then((_) {}, onError: (_) {});
    }
    final wanted = {for (final w in workspaces.take(12)) w.id};
    final removed = _wsSubs.keys.where((id) => !wanted.contains(id)).toList();
    for (final id in removed) {
      _wsSubs.remove(id)?.cancel();
    }
    for (final w in workspaces.take(12)) {
      if (w.activeVoice > 0 && presence.statusOf(w.id) == null) {
        presence.fetch(w.id).then((_) {}, onError: (_) {});
      }
      _wsSubs.putIfAbsent(w.id, () {
        final wid = w.id;
        _onlinePresence?.fetch(wid).then((_) {}, onError: (_) {});
        return realtime.watch(wid).listen((e) {
          if (e.type == 'ws.connected' || e.type == 'presence.updated') {
            _onlinePresence?.applyRealtimeEvent(wid, e.type, e.payload);
          } else if (e.type.startsWith('voice.')) {
            if (!presence.applyRealtimePayload(wid, e.type, e.payload)) {
              presence.fetch(wid).then((_) {}, onError: (_) {});
            }
            home.scheduleRefresh();
          } else if ((e.type == 'chat.message_created' ||
                  e.type == 'chat.message_updated') &&
              e.payload is Map) {
            final msg = ChatMessage.fromJson(
              Map<String, dynamic>.from(e.payload as Map),
            );
            final wsName = home.data?.workspaces
                    .where((x) => x.id == wid)
                    .firstOrNull
                    ?.name ??
                w.name;
            final viewingChat =
                _activeChatWorkspaceId(widget.location) == wid &&
                isPageForeground();
            final isNewUnread =
                _mentions?.ingestMessage(
                  workspaceId: wid,
                  workspaceName: wsName,
                  message: msg,
                  markAsRead: viewingChat,
                ) ??
                false;
            final myId = home.session.user?.id ?? '';
            if (isNewUnread && !viewingChat && mounted) {
              final notif = _mentions?.items()
                  .where((n) => n.id == 'mention:${msg.id}')
                  .firstOrNull;
              if (notif != null) {
                _alertNotification(
                  id: 'mention:${msg.id}',
                  title: tr('Mention di $wsName', 'Mention in $wsName'),
                  message: notif.title,
                  osBody: notif.body.isNotEmpty
                      ? '${notif.title} — ${notif.body}'
                      : notif.title,
                  url: '/w/$wid/chat',
                );
                home.notifyNotificationArrived();
              }
            } else if (e.type == 'chat.message_created' &&
                !viewingChat &&
                Prefs.notifChat.value &&
                msg.senderId.isNotEmpty &&
                msg.senderId != myId) {
              final preview =
                  msg.attachment != null && msg.content.trim().isEmpty
                  ? (msg.messageType == 'audio'
                        ? tr('Mengirim voice note', 'Sent a voice note')
                        : msg.messageType == 'image'
                        ? tr('Mengirim gambar', 'Sent an image')
                        : tr('Mengirim file', 'Sent a file'))
                  : msg.content.trim();
              final snippet = preview.length > 60
                  ? '${preview.substring(0, 60)}...'
                  : preview;
              final label = snippet.isNotEmpty
                  ? '${msg.senderName} ($wsName): $snippet'
                  : tr(
                      'Pesan baru dari ${msg.senderName} di $wsName',
                      'New message from ${msg.senderName} in $wsName',
                    );
              _alertNotification(
                id: 'chat:${msg.id}',
                title: '${msg.senderName} · $wsName',
                message: label,
                osBody: snippet.isNotEmpty ? snippet : label,
                url: '/w/$wid/chat',
              );
            }
          } else if (e.type == 'notification.created' ||
              e.type == 'notification.new') {
            final raw = e.payload is Map
                ? Map<String, dynamic>.from(e.payload as Map)
                : const <String, dynamic>{};
            final inner = raw['notification'] is Map
                ? Map<String, dynamic>.from(raw['notification'] as Map)
                : raw;
            final myId = home.session.user?.id ?? '';
            final targetUser =
                (inner['user_id'] ?? inner['recipient_id'] ?? '') as String? ??
                '';
            if (targetUser.isEmpty || myId.isEmpty || targetUser == myId) {
              final nid = (inner['id'] as String? ?? '').trim();
              final title = (inner['title'] as String? ?? '').trim();
              final body = (inner['body'] as String? ?? '').trim();
              final msg = title.isNotEmpty
                  ? title
                  : (body.isNotEmpty
                        ? body
                        : tr(
                            'Ada notifikasi baru.',
                            'You have a new notification.',
                          ));
              _alertNotification(
                id: nid.isNotEmpty ? 'srv:$nid' : null,
                title: title.isNotEmpty ? title : 'Coora',
                message: msg,
                osBody: body.isNotEmpty ? body : msg,
                url: '/w/$wid',
              );
              home.notifyNotificationArrived();
            }
            home.scheduleRefresh();
          } else if (e.type == 'chat.message_deleted') {
            final msgId =
                e.payload is Map ? (e.payload as Map)['id'] as String? : null;
            if (msgId != null && msgId.isNotEmpty) {
              _mentions?.removeMessage(msgId);
            }
          } else if (e.type == RealtimeEvent.reconnected) {
            presence.fetch(wid).then((_) {}, onError: (_) {});
            _onlinePresence?.fetch(wid).then((_) {}, onError: (_) {});
            invalidateWorkspaceCache(wid);
            home.scheduleRefresh();
            final list = home.data?.workspaces;
            if (list != null && list.isNotEmpty) {
              _mentions
                  ?.syncFromWorkspaces(list, force: true)
                  .then((_) {}, onError: (_) {});
            }
          } else if (e.type.startsWith('task.') ||
              e.type.startsWith('schedule.') ||
              e.type.startsWith('google.')) {
            invalidateWorkspaceCache(wid);
            home.scheduleRefresh();
          }
        });
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    if (_home != scope.home) {
      _home?.removeListener(_onHomeChanged);
      _home = scope.home;
      _lastServerUnread = _home!.data?.unread;
      _home!.addListener(_onHomeChanged);
    }
    _mentions = scope.mentions;
    _mentions!.ensureLoaded();
    _voicePresence = scope.voicePresence;
    _onlinePresence = scope.onlinePresence;
    _voice = scope.voice;
    _realtime = scope.realtime;
    _fileWorkspaces = scope.fileWorkspaces;
    _syncFileWorkspace(widget.location);
    _syncChatMentionsSeen();
    unawaited(_syncPushSubscriptionIfGranted(scope.session));
    if (scope.home.data == null) {
      scope.home.ensureLoaded().catchError((_) => HomeData.fromJson(const {}));
    } else {
      _syncWorkspaceStreams();
      _scheduleCalendarSeen();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    calendarCountRevision.addListener(_scheduleCalendarSeen);
    _syncFileWorkspace(widget.location);
    _voiceSyncTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!isPageForeground()) return;
      _syncActiveVoicePresence();
      final home = _home;
      if (home != null && home.session.isSignedIn) {
        home.refresh().then((_) {}, onError: (_) {});
      }
    });
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _syncChatMentionsSeen();
    unawaited(_voice?.ensureMicAlive());
    _home?.scheduleRefresh();
    final workspaces = _home?.data?.workspaces;
    if (workspaces != null && workspaces.isNotEmpty) {
      _mentions
          ?.syncFromWorkspaces(workspaces, force: true)
          .then((_) {}, onError: (_) {});
    }
    final presence = _voicePresence;
    if (presence != null) {
      for (final wid in presence.trackedWorkspaceIds) {
        presence
            .fetchIfStale(wid, maxAge: const Duration(seconds: 2))
            .then((_) {}, onError: (_) {});
      }
    }
    final onlinePresence = _onlinePresence;
    if (onlinePresence != null) {
      for (final wid in _wsSubs.keys) {
        onlinePresence.fetch(wid).then((_) {}, onError: (_) {});
      }
    }
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location) {
      _syncFileWorkspace(widget.location);
      _syncCalendarSeen();
      _syncChatMentionsSeen();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    calendarCountRevision.removeListener(_scheduleCalendarSeen);
    _voiceSyncTimer?.cancel();
    _home?.removeListener(_onHomeChanged);
    for (final sub in _wsSubs.values) {
      sub.cancel();
    }
    _wsSubs.clear();
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  // Dipasang di level keyboard agar tetap jalan saat tidak ada elemen fokus,
  // misalnya setelah halaman dimuat atau dialog ditutup.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.keyK) {
      return false;
    }
    final keys = HardwareKeyboard.instance;
    if (!keys.isControlPressed && !keys.isMetaPressed) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    _openSearch();
    return true;
  }

  Future<void> _openSearch() async {
    if (_searchOpen) return;
    _searchOpen = true;
    if (isCompact(context)) _scaffold.currentState?.closeDrawer();
    await showSearchModal(context);
    _searchOpen = false;
  }

  void _go(String path) {
    if (isCompact(context)) _scaffold.currentState?.closeDrawer();
    context.go(path);
  }

  Future<void> _openCreateWorkspace() async {
    _scaffold.currentState?.closeDrawer();
    final id = await showCreateWorkspace(context);
    if (id != null && mounted) {
      context.go('/w/$id');
    }
  }

  Future<void> _leaveWorkspace(WorkspaceSummary w) async {
    _scaffold.currentState?.closeDrawer();
    await leaveWorkspaceFlow(
      context,
      workspaceId: w.id,
      workspaceName: w.name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final activeFilesId = activeFilesWorkspaceId(widget.location);
    final fileWorkspaces = _fileWorkspaces ?? AppScope.of(context).fileWorkspaces;

    final body = ListenableBuilder(
      listenable: Listenable.merge([
        AppScope.of(context).session,
        Prefs.darkMode,
        Prefs.language,
        fileWorkspaces,
      ]),
      builder: (context, _) {
        final dark = Prefs.darkMode.value;
        final lang = Prefs.language.value;
        return Column(
          children: [
            if (demoMode && !_productShots) const _DemoBanner(),
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: KeyedSubtree(
                  key: ValueKey('shell-$dark-$lang'),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Offstage(
                        key: const ValueKey('shell-route-child'),
                        offstage: activeFilesId != null,
                        child: TickerMode(
                          enabled: activeFilesId == null,
                          child: widget.child,
                        ),
                      ),
                      for (final wid in fileWorkspaces.ids)
                        Offstage(
                          key: ValueKey('keep-files-$wid'),
                          offstage: activeFilesId != wid,
                          child: TickerMode(
                            enabled: activeFilesId == wid,
                            child: FilesPage(
                              key: ValueKey('f-$wid'),
                              id: wid,
                              active: activeFilesId == wid,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    if (compact) {
      return ListenableBuilder(
        listenable: Listenable.merge([Prefs.darkMode, Prefs.language]),
        builder: (context, _) => Scaffold(
          key: _scaffold,
          backgroundColor: C.page,
          drawer: Drawer(
            backgroundColor: C.canvas,
            width: math.min(300.0, MediaQuery.sizeOf(context).width * 0.78),
            shape: const RoundedRectangleBorder(),
            child: SafeArea(
              child: _Sidebar(
                location: widget.location,
                onSearch: _openSearch,
                onGo: _go,
                onCreateWorkspace: _openCreateWorkspace,
                onLeaveWorkspace: _leaveWorkspace,
              ),
            ),
          ),
          appBar: AppBar(
            backgroundColor: C.surface,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            shape: Border(bottom: BorderSide(color: C.border)),
            leading: IconBtn(
              Icons.menu,
              label: tr('Buka menu', 'Open menu'),
              onTap: () => _scaffold.currentState?.openDrawer(),
            ),
            titleSpacing: 0,
            title: CooraLogo(onTap: () => _go('/')),
            actions: [
              IconBtn(
                Icons.search,
                label: tr('Cari di Coora', 'Search Coora'),
                onTap: _openSearch,
              ),
              const SizedBox(width: S.s1),
            ],
          ),
          body: SafeArea(top: false, child: SidebarSpace(width: 0, child: body)),
        ),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge([
        Prefs.sidebarHidden,
        Prefs.sidebarWidth,
        Prefs.darkMode,
        Prefs.language,
      ]),
      builder: (context, _) {
        final hidden = Prefs.sidebarHidden.value;
        final width = Prefs.sidebarWidth.value;
        final nav = hidden
            ? _Rail(
                location: widget.location,
                onSearch: _openSearch,
                onGo: _go,
                onShow: () => Prefs.setSidebarHidden(false),
              )
            : _Sidebar(
                location: widget.location,
                onSearch: _openSearch,
                onGo: _go,
                onCreateWorkspace: _openCreateWorkspace,
                onLeaveWorkspace: _leaveWorkspace,
                onHide: () => Prefs.setSidebarHidden(true),
              );
        final navWidth = hidden ? _railWidth : width;
        return Scaffold(
          backgroundColor: C.canvas,
          body: Row(
            children: [
              AnimatedContainer(
                duration: _resizing || MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                curve: kEaseOut,
                width: navWidth,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: navWidth,
                    maxWidth: navWidth,
                    child: nav,
                  ),
                ),
              ),
              _ResizeHandle(
                enabled: !hidden,
                onStart: () => setState(() => _resizing = true),
                onDrag: (dx) =>
                    Prefs.sidebarWidth.value = (Prefs.sidebarWidth.value + dx)
                        .clamp(Prefs.minSidebar, Prefs.maxSidebar),
                onEnd: () {
                  setState(() => _resizing = false);
                  Prefs.saveSidebarWidth();
                },
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    0,
                    _gutter,
                    _gutter,
                    _gutter,
                  ),
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: C.page,
                      borderRadius: BorderRadius.circular(S.rLg),
                    ),
                    child: SidebarSpace(
                      width: navWidth + _gutter * 2,
                      child: body,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Batas sidebar yang bisa ditarik untuk mengubah lebar.
class _ResizeHandle extends StatefulWidget {
  const _ResizeHandle({
    required this.enabled,
    required this.onStart,
    required this.onDrag,
    required this.onEnd,
  });
  final bool enabled;
  final VoidCallback onStart, onEnd;
  final ValueChanged<double> onDrag;

  @override
  State<_ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends State<_ResizeHandle> {
  bool _hover = false, _dragging = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox(width: _gutter);
    final lit = _hover || _dragging;
    return Semantics(
      label: tr('Ubah lebar sidebar', 'Resize sidebar'),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            setState(() => _dragging = true);
            widget.onStart();
          },
          onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onEnd();
          },
          child: SizedBox(
            width: _gutter,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: lit ? 3 : 1,
                margin: const EdgeInsets.symmetric(vertical: 24),
                decoration: BoxDecoration(
                  color: lit ? C.primary : C.clear,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Build khusus foto produk landing page (`--dart-define=COORA_SHOTS=true`):
/// banner versi uji disembunyikan agar tangkapan layar bersih.
const _productShots = bool.fromEnvironment('COORA_SHOTS');

class _DemoBanner extends StatelessWidget {
  const _DemoBanner();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final compact = isCompact(context);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? S.s3 : S.s4,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: C.warningBg,
        border: Border(bottom: BorderSide(color: C.border)),
      ),
      child: Wrap(
        spacing: S.s3,
        runSpacing: S.s1,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            tr(
              'Mode demo · Data simulasi lokal di browser ini (tanpa backend)',
              'Demo mode · Simulated local workspace in this browser (no backend)',
            ),
            style: T.smallStrong.copyWith(color: C.warning),
            textAlign: TextAlign.center,
          ),
          _BannerAction(
            label: tr('Reset demo', 'Reset demo'),
            onTap: () async {
              final api = scope.session.api;
              if (api is DemoApi) {
                await api.resetDemo();
                pageCache.clear();
                await scope.home.refresh();
              }
            },
          ),
          _BannerAction(
            label: tr('Keluar demo', 'Exit demo'),
            onTap: () => scope.session.signOut(),
          ),
        ],
      ),
    );
  }
}

class _BannerAction extends StatelessWidget {
  const _BannerAction({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    mouseCursor: SystemMouseCursors.click,
    borderRadius: BorderRadius.circular(S.rSm),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: S.s2, vertical: 2),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rSm),
        border: Border.all(color: C.warning.withValues(alpha: .4)),
      ),
      child: Text(label, style: T.smallStrong.copyWith(color: C.warning)),
    ),
  );
}

/// Jumlah jadwal mendatang/berlangsung untuk penanda kalender di sidebar.
int _todayCount(HomeData? d, {String? workspaceId}) {
  final actual = actualScheduleCount(workspaceId ?? '__all__');
  if (actual != null) return actual;
  if (d == null) return 0;
  final now = DateTime.now();
  return d.schedules
      .where(
        (s) =>
            s.endsAt.isAfter(now) &&
            (workspaceId == null || s.workspaceId == workspaceId),
      )
      .length;
}

class _Sidebar extends StatefulWidget {
  const _Sidebar({
    required this.location,
    required this.onSearch,
    required this.onGo,
    required this.onCreateWorkspace,
    required this.onLeaveWorkspace,
    this.onHide,
  });
  final String location;
  final VoidCallback onSearch;
  final ValueChanged<String> onGo;
  final VoidCallback onCreateWorkspace;
  final ValueChanged<WorkspaceSummary> onLeaveWorkspace;
  final VoidCallback? onHide;

  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  /// Workspace yang dibuka atau ditutup manual, menimpa keadaan bawaan.
  final _toggled = <String, bool>{};
  final _fetchedVoice = <String>{};
  bool _listOpen = true;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final location = widget.location;
    final seg = Uri.parse(location).pathSegments;
    final openId = seg.length >= 2 && seg[0] == 'w' ? seg[1] : null;
    final sub = seg.length >= 3 ? seg[2] : '';
    final go = widget.onGo;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: tr('Navigasi utama', 'Main navigation'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(S.s4, S.s4, S.s2, S.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 10),
              child: Row(
                children: [
                  CooraLogo(onTap: () => go('/')),
                  const Spacer(),
                  if (widget.onHide != null)
                    IconBtn(
                      Icons.keyboard_double_arrow_left,
                      label: tr('Sembunyikan sidebar', 'Hide sidebar'),
                      onTap: widget.onHide!,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _SearchTrigger(onTap: widget.onSearch),
            ),
            const SizedBox(height: S.s3),
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  scope.home,
                  scope.mentions,
                  scope.voicePresence,
                  scope.onlinePresence,
                  scope.voice,
                  scope.session,
                  calendarCountRevision,
                  Prefs.pinnedWorkspaces,
                  Prefs.workspaceOrder,
                ]),
                builder: (context, _) {
                  final data = scope.home.data;
                  final today = _todayCount(data);
                  final unseenToday = scope.home.unseenTodayCount(today);
                  final pinnedIds = Prefs.pinnedWorkspaces.value;
                  final ordered = data == null
                      ? const <WorkspaceSummary>[]
                      : orderWorkspaces(
                          data.workspaces,
                          pinned: pinnedIds,
                          order: Prefs.workspaceOrder.value,
                        );
                  final visibleIds = [for (final w in ordered) w.id];
                  return ListView(
                    padding: const EdgeInsets.only(right: 12),
                    children: [
                      _NavItem(
                        icon: Icons.home_outlined,
                        label: tr('Beranda', 'Home'),
                        active: location == '/',
                        onTap: () => go('/'),
                      ),
                      _NavItem(
                        icon: Icons.calendar_today_outlined,
                        label: tr('Kalender saya', 'My calendar'),
                        badge: unseenToday,
                        badgeLabel: tr('agenda hari ini', 'events today'),
                        active: location == '/calendar',
                        onTap: () => go('/calendar'),
                      ),
                      _NavItem(
                        icon: Icons.notifications_none,
                        label: tr('Notifikasi', 'Notifications'),
                        badge: (data?.unread ?? 0) + scope.mentions.unreadCount,
                        badgeLabel: tr('belum dibaca', 'unread'),
                        active: location == '/notifications',
                        onTap: () => go('/notifications'),
                      ),
                      _SectionToggle(
                        label: tr('Workspace', 'Workspaces'),
                        open: _listOpen,
                        onTap: () => setState(() => _listOpen = !_listOpen),
                      ),
                      _Collapse(
                        open: _listOpen,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (data == null)
                              const Padding(
                                padding: EdgeInsets.all(10),
                                child: SkeletonBar(height: 20),
                              )
                            else if (ordered.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                child: Text(
                                  tr('Belum ada workspace', 'No workspaces yet'),
                                  style: T.small,
                                ),
                              ),
                            for (final w in ordered)
                              ..._workspace(
                                context,
                                scope,
                                w,
                                data!,
                                openId,
                                sub,
                                pinned: pinnedIds.contains(w.id),
                                pinnedIds: pinnedIds,
                                visibleIds: visibleIds,
                              ),
                            _NavItem(
                              icon: Icons.add,
                              label: tr('Buat workspace', 'Create workspace'),
                              onTap: widget.onCreateWorkspace,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _VoiceBar(onOpen: (id) => go('/w/$id/voice')),
            ),
            const SizedBox(height: S.s1),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _NavItem(
                icon: Icons.settings_outlined,
                label: tr('Pengaturan', 'Settings'),
                active: location == '/settings',
                onTap: () => go('/settings'),
              ),
            ),
            const SizedBox(height: S.s1),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _ProfileCard(session: scope.session),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _workspace(
    BuildContext context,
    AppScope scope,
    WorkspaceSummary w,
    HomeData data,
    String? openId,
    String sub, {
    required bool pinned,
    required Set<String> pinnedIds,
    required List<String> visibleIds,
  }) {
    final active = w.id == openId;
    final open = _toggled[w.id] ?? active;
    if (open) {
      if (_fetchedVoice.add(w.id)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            scope.voicePresence
                .fetchIfStale(w.id)
                .then((_) {}, onError: (_) {});
          }
        });
      }
    } else {
      _fetchedVoice.remove(w.id);
    }
    final today = _todayCount(data, workspaceId: w.id);
    final unseenWsToday = scope.home.unseenTodayCount(today, workspaceId: w.id);
    final voicePeople = scope.voicePresence.participantsOf(w.id);
    final cachedFrame = pageCache['frame-${w.id}'];
    final me = scope.session.user;
    final myAvatar = me?.avatarUrl ?? '';
    final voiceAvatars = <String, String>{
      if (cachedFrame is (Workspace, List<Member>))
        for (final m in cachedFrame.$2)
          if (m.avatarUrl.isNotEmpty) m.userId: m.avatarUrl,
      if (me != null && myAvatar.isNotEmpty) me.id: myAvatar,
    };
    final voiceActive = active && sub == 'voice';
    void go(String tail) => widget.onGo('/w/${w.id}$tail');
    return [
      WorkspaceSidebarTile(
        key: ValueKey('ws-item-${w.id}'),
        w: w,
        open: open,
        pinned: pinned,
        onToggle: () => setState(() => _toggled[w.id] = !open),
        onTogglePin: () => Prefs.togglePinWorkspace(w.id),
        onLeave: () => widget.onLeaveWorkspace(w),
        canAcceptDrop: (draggedId) =>
            draggedId != w.id && pinnedIds.contains(draggedId) == pinned,
        onReorderDrop: (draggedId, targetId) => Prefs.setWorkspaceOrder(
          reorderWorkspaceIds(visibleIds, draggedId, targetId),
        ),
      ),
      _Collapse(
        key: ValueKey('ws-sub-${w.id}'),
        open: open,
        child: Container(
          margin: const EdgeInsets.only(left: 18, top: 2, bottom: 6),
          padding: const EdgeInsets.only(left: 6),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: C.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _NavItem(
                icon: Icons.space_dashboard_outlined,
                label: tr('Ringkasan', 'Overview'),
                active: active && sub.isEmpty,
                onTap: () => go(''),
              ),
              _NavItem(
                icon: Icons.chat_bubble_outline,
                label: tr('Chat', 'Chat'),
                active: active && sub == 'chat',
                onTap: () => go('/chat'),
              ),
              _NavItem(
                icon: Icons.check,
                label: tr('Tugas', 'Tasks'),
                badge: w.openBlockers,
                badgeLabel: tr('masalah terbuka', 'open problems'),
                active: active && sub == 'tasks',
                onTap: () => go('/tasks'),
              ),
              _NavItem(
                icon: Icons.calendar_today_outlined,
                label: tr('Kalender', 'Calendar'),
                dot: unseenWsToday > 0,
                badgeLabel: tr('ada agenda hari ini', 'events today'),
                active: active && sub == 'calendar',
                onTap: () => go('/calendar'),
              ),
              _NavItem(
                icon: Icons.insert_drive_file_outlined,
                label: tr('File', 'Files'),
                active: active && sub == 'files',
                onTap: () => go('/files'),
              ),
              _NavItem(
                icon: Icons.mic_none,
                label: 'Voice',
                badgeLabel: voicePeople.isEmpty
                    ? ''
                    : tr(
                        '${voicePeople.length} orang di voice',
                        '${voicePeople.length} in voice',
                      ),
                trailing: VoiceAvatarStack(
                  participants: voicePeople,
                  avatars: voiceAvatars,
                  ringColor: voiceActive ? C.accentSubtle : C.canvas,
                ),
                active: voiceActive,
                onTap: () => go('/voice'),
              ),
              _NavItem(
                icon: Icons.group_outlined,
                label: tr('Atur', 'Manage'),
                active: active && sub == 'settings',
                onTap: () => go('/settings'),
              ),
            ],
          ),
        ),
      ),
    ];
  }
}

/// Sidebar yang disembunyikan menjadi rel ikon supaya tetap bisa berpindah.
class _Rail extends StatelessWidget {
  const _Rail({
    required this.location,
    required this.onSearch,
    required this.onGo,
    required this.onShow,
  });
  final String location;
  final VoidCallback onSearch, onShow;
  final ValueChanged<String> onGo;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final home = scope.home;
    final mentions = scope.mentions;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: tr('Navigasi utama', 'Main navigation'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.s4),
        child: ListenableBuilder(
          listenable: Listenable.merge([home, mentions, calendarCountRevision]),
          builder: (context, _) {
            final data = home.data;
            Widget item(
              IconData icon,
              String label,
              String path, {
              int badge = 0,
            }) => _RailButton(
              icon: icon,
              label: badge > 0 ? tr('$label, $badge baru', '$label, $badge new') : label,
              active: location == path,
              badge: badge,
              onTap: () => onGo(path),
            );
            return Column(
              children: [
                IconBtn(
                  Icons.keyboard_double_arrow_right,
                  label: tr('Tampilkan sidebar', 'Show sidebar'),
                  onTap: onShow,
                ),
                const SizedBox(height: S.s2),
                IconBtn(
                  Icons.search,
                  label: tr('Cari di Coora', 'Search Coora'),
                  onTap: onSearch,
                ),
                const SizedBox(height: S.s2),
                item(Icons.home_outlined, tr('Beranda', 'Home'), '/'),
                item(
                  Icons.calendar_today_outlined,
                  tr('Kalender saya', 'My calendar'),
                  '/calendar',
                  badge: home.unseenTodayCount(_todayCount(data)),
                ),
                item(
                  Icons.notifications_none,
                  tr('Notifikasi', 'Notifications'),
                  '/notifications',
                  badge: (data?.unread ?? 0) + mentions.unreadCount,
                ),
                const Spacer(),
                item(
                  Icons.settings_outlined,
                  tr('Pengaturan', 'Settings'),
                  '/settings',
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.badge,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool active;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: _Hoverable(
          onTap: onTap,
          color: active ? C.accentSubtle : null,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 20, color: active ? C.accentText : C.icon),
                if (badge > 0)
                  const Positioned(top: 8, right: 8, child: _Dot()),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(
      color: C.danger,
      shape: BoxShape.circle,
      border: Border.all(color: C.canvas, width: 1.5),
    ),
  );
}

/// Buka dan tutup dari atas supaya item di bawahnya tidak melompat.
class _Collapse extends StatelessWidget {
  const _Collapse({super.key, required this.open, required this.child});
  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: kEaseOut,
      alignment: Alignment.topCenter,
      child: open ? child : const SizedBox(width: double.infinity),
    ),
  );
}

class _SectionToggle extends StatelessWidget {
  const _SectionToggle({
    required this.label,
    required this.open,
    required this.onTap,
  });
  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 4),
    child: Semantics(
      button: true,
      expanded: open,
      label: open
          ? tr('Tutup daftar $label', 'Collapse $label list')
          : tr('Buka daftar $label', 'Expand $label list'),
      excludeSemantics: true,
      onTap: onTap,
      child: _Hoverable(
        onTap: onTap,
        child: SizedBox(
          height: isCompact(context) ? 44 : 30,
          child: Row(
            children: [
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: T.smallStrong.copyWith(color: C.textSecondary),
                ),
              ),
              SidebarChevron(open: open),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    ),
  );
}


class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    this.onTap,
    this.active = false,
    this.badge = 0,
    this.dot = false,
    this.badgeLabel = '',
    this.trailing,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active, dot;
  final int badge;
  final String badgeLabel;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final fg = active ? C.accentText : C.text;
    final note = trailing != null
        ? (badgeLabel.isEmpty ? '' : ', $badgeLabel')
        : badge > 0
        ? ', $badge $badgeLabel'
        : (dot ? ', $badgeLabel' : '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        button: true,
        selected: active,
        label: '$label$note',
        excludeSemantics: true,
        onTap: onTap,
        child: _Hoverable(
          onTap: onTap,
          color: active ? C.accentSubtle : null,
          child: SizedBox(
            height: isCompact(context) ? 44 : 36,
            child: Row(
              children: [
                const SizedBox(width: 10),
                Icon(icon, size: 18, color: active ? C.accentText : C.icon),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: (active ? T.bodyStrong : T.body).copyWith(
                      color: fg,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (trailing != null)
                  trailing!
                else if (badge > 0)
                  SidebarBadge(badge)
                else if (dot)
                  const _Dot(),
                const SizedBox(width: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


class _Hoverable extends StatefulWidget {
  const _Hoverable({required this.child, this.onTap, this.color});
  final Widget child;
  final VoidCallback? onTap;
  final Color? color;

  @override
  State<_Hoverable> createState() => _HoverableState();
}

class _HoverableState extends State<_Hoverable> {
  bool _hover = false, _focus = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    return FocusableActionDetector(
      enabled: on,
      mouseCursor: on ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          decoration: BoxDecoration(
            color: widget.color ?? (_hover && on ? C.subtle : C.clear),
            borderRadius: BorderRadius.circular(S.rSm),
            border: Border.all(
              color: _focus ? C.text : Colors.transparent,
              width: 2,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Voice tetap tersambung saat pindah menu, kontrolnya ikut di sidebar.
class _VoiceBar extends StatelessWidget {
  const _VoiceBar({required this.onOpen});
  final void Function(String) onOpen;

  @override
  Widget build(BuildContext context) {
    final voice = AppScope.of(context).voice;
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        final id = voice.workspaceId;
        if (!voice.inCall || id == null) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(bottom: S.s2),
          padding: const EdgeInsets.all(S.s2),
          decoration: BoxDecoration(
            color: C.surface,
            borderRadius: BorderRadius.circular(S.rMd),
            border: Border.all(color: C.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => onOpen(id),
                  style: TextButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    foregroundColor: C.text,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        voice.phase == VoicePhase.reconnecting
                            ? tr('Menyambung ulang', 'Reconnecting')
                            : tr('Terhubung ke voice', 'Connected to voice'),
                        style: T.smallStrong,
                      ),
                      Text(
                        voice.workspaceName ?? '',
                        style: T.small.copyWith(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (voice.isJamming && voice.jam?.track != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            children: [
                              Icon(
                                Icons.music_note_rounded,
                                size: 12,
                                color: C.primary,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  'Jam: ${voice.jam!.track!.title}',
                                  style: T.small.copyWith(
                                    fontSize: 11,
                                    color: C.primaryText,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconBtn(
                voice.micOn ? Icons.mic_none : Icons.mic_off_outlined,
                label: voice.micOn
                    ? tr('Matikan mikrofon', 'Mute microphone')
                    : tr('Nyalakan mikrofon', 'Unmute microphone'),
                onTap: voice.toggleMic,
              ),
              IconBtn(
                Icons.call_end,
                label: tr('Keluar voice', 'Leave voice'),
                onTap: voice.leave,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Identitas akun yang sedang masuk. Pengaturan dan Keluar ada di halaman Pengaturan.
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final u = session.user;
      if (u == null) return const SizedBox.shrink();
      return Semantics(
        label: tr(
          'Masuk sebagai ${u.displayName}, ${u.handle}',
          'Signed in as ${u.displayName}, ${u.handle}',
        ),
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.all(S.s2),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: C.border)),
          ),
          child: Row(
            children: [
              Avatar(
                u.displayName,
                size: 32,
                url: u.avatarUrl,
                online: true,
                ringColor: C.canvas,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      u.displayName,
                      style: T.smallStrong,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            u.handle,
                            style: T.small.copyWith(fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const OnlineStatusText(online: true, fontSize: 10.5),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _SearchTrigger extends StatelessWidget {
  const _SearchTrigger({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tr('Cari di Coora, pintasan Ctrl K', 'Search Coora, shortcut Ctrl K'),
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(S.rSm),
      hoverColor: C.subtle,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(S.rSm),
          border: Border.all(color: C.border),
        ),
        child: Row(
          children: [
            Icon(Icons.search, size: 16, color: C.icon),
            const SizedBox(width: S.s2),
            Expanded(
              child: Text(
                tr('Cari di Coora', 'Search Coora'),
                style: T.small.copyWith(color: C.textPlaceholder),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: C.subtle,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: C.border),
              ),
              child: Text(
                'Ctrl K',
                style: T.small.copyWith(fontSize: 11, height: 1.1),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showSearchModal(BuildContext context) => showCooraDialog<void>(
  context,
  title: tr('Cari di Coora', 'Search Coora'),
  width: 520,
  builder: (_) => const _SearchModal(),
);

class _SearchModal extends StatefulWidget {
  const _SearchModal();
  @override
  State<_SearchModal> createState() => _SearchModalState();
}

class _SearchModalState extends State<_SearchModal> {
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_hydrateSearchIndex());
    });
  }

  Future<void> _hydrateSearchIndex() async {
    final scope = AppScope.of(context);
    if (!scope.session.isSignedIn) return;
    scope.home.refresh().ignore();
    final workspaces =
        scope.home.data?.workspaces ?? const <WorkspaceSummary>[];
    if (workspaces.isEmpty) return;
    String? activeWid;
    try {
      final seg = GoRouterState.of(context).uri.pathSegments;
      if (seg.length >= 2 && seg[0] == 'w') activeWid = seg[1];
    } catch (_) {}
    final ordered = [
      if (activeWid != null) ...workspaces.where((w) => w.id == activeWid),
      ...workspaces.where((w) => w.id != activeWid),
    ];
    final cached = cachedWorkspaceTasksMap();
    final missing = ordered.where((w) => !cached.containsKey(w.id)).take(6);
    for (final w in missing) {
      if (!mounted) return;
      try {
        final list = await scope.session.api.tasks(w.id);
        if (!mounted) return;
        cacheWorkspaceTasks(w.id, list);
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.home, taskSearchRevision]),
      builder: (context, _) {
        final q = _q.text.trim().toLowerCase();
        final d = scope.home.data;
        final wsNames = <String, String>{
          if (d != null)
            for (final w in d.workspaces) w.id: w.name,
        };
        final mergedTasks = <String, ({
          String id,
          String workspaceId,
          String workspaceName,
          String title,
          TaskStatus status,
          DateTime? dueAt,
          String? assigneeId,
        })>{};
        if (d != null) {
          for (final t in d.myTasks) {
            mergedTasks[t.id] = (
              id: t.id,
              workspaceId: t.workspaceId,
              workspaceName: t.workspaceName.isNotEmpty
                  ? t.workspaceName
                  : (wsNames[t.workspaceId] ?? ''),
              title: t.title,
              status: t.status,
              dueAt: t.dueAt,
              assigneeId: null,
            );
          }
        }
        for (final entry in cachedWorkspaceTasksMap().entries) {
          for (final t in entry.value) {
            final wid = t.workspaceId.isNotEmpty ? t.workspaceId : entry.key;
            final prev = mergedTasks[t.id];
            mergedTasks[t.id] = (
              id: t.id,
              workspaceId: wid,
              workspaceName: wsNames[wid] ?? prev?.workspaceName ?? '',
              title: t.title,
              status: t.status,
              dueAt: t.dueAt,
              assigneeId: t.assigneeId,
            );
          }
        }

        final items = <({IconData icon, String title, String meta, String path})>[
          (
            icon: Icons.home_outlined,
            title: tr('Beranda', 'Home'),
            meta: tr('Ringkasan tugas dan jadwal', 'Overview of tasks and schedules'),
            path: '/',
          ),
          (
            icon: Icons.calendar_today_outlined,
            title: tr('Kalender saya', 'My calendar'),
            meta: tr('Jadwal dari semua workspace', 'Schedules across all workspaces'),
            path: '/calendar',
          ),
          (
            icon: Icons.notifications_none,
            title: tr('Notifikasi', 'Notifications'),
            meta: tr('Pusat pemberitahuan', 'Notification center'),
            path: '/notifications',
          ),
          (
            icon: Icons.settings_outlined,
            title: tr('Pengaturan', 'Settings'),
            meta: tr('Profil, tampilan, dan notifikasi', 'Profile, appearance, and notifications'),
            path: '/settings',
          ),
          if (d != null)
            for (final w in d.workspaces)
              (
                icon: Icons.folder_outlined,
                title: w.name,
                meta: tr(
                  'Workspace, ${w.completedTasks} dari ${w.totalTasks} tugas selesai',
                  'Workspace, ${w.completedTasks} of ${enCount(w.totalTasks, 'task')} completed',
                ),
                path: '/w/${w.id}',
              ),
          for (final t in mergedTasks.values)
            (
              icon: Icons.check_circle_outline,
              title: t.title,
              meta: t.workspaceName.isNotEmpty
                  ? tr(
                      '${t.status.label} di ${t.workspaceName}',
                      '${t.status.label} in ${t.workspaceName}',
                    )
                  : t.status.label,
              path: '/w/${t.workspaceId}/tasks?t=${t.id}',
            ),
          if (d != null)
            for (final s in d.schedules)
              (
                icon: Icons.event_outlined,
                title: s.title,
                meta: tr(
                  '${dayMonth(s.startsAt)} pukul ${hhmm(s.startsAt)} di ${s.workspaceName}',
                  '${dayMonth(s.startsAt)} at ${hhmm(s.startsAt)} in ${s.workspaceName}',
                ),
                path: '/w/${s.workspaceId}/calendar',
              ),
        ];
        final hits = q.isEmpty
            ? items.take(8).toList()
            : items
                  .where(
                    (i) =>
                        i.title.toLowerCase().contains(q) ||
                        i.meta.toLowerCase().contains(q),
                  )
                  .take(10)
                  .toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _q,
              autofocus: allowAutofocus,
              style: T.body,
              decoration: InputDecoration(
                hintText: tr(
                  'Cari workspace, tugas, jadwal, atau halaman...',
                  'Search workspaces, tasks, schedules, or pages...',
                ),
                prefixIcon: Icon(Icons.search, size: 18, color: C.icon),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (hits.isNotEmpty) {
                  Navigator.of(context).pop();
                  context.go(hits.first.path);
                }
              },
            ),
            const SizedBox(height: S.s3),
            if (hits.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: S.s5),
                child: Text(
                  tr(
                    'Tidak ada hasil untuk "${_q.text.trim()}".',
                    'No results for "${_q.text.trim()}".',
                  ),
                  style: T.body.copyWith(color: C.textSecondary),
                  textAlign: TextAlign.center,
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final item in hits)
                      ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(S.rSm),
                        ),
                        leading: Icon(item.icon, size: 18, color: C.icon),
                        title: Text(item.title, style: T.bodyStrong),
                        subtitle: Text(item.meta, style: T.small),
                        onTap: () {
                          Navigator.of(context).pop();
                          context.go(item.path);
                        },
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
