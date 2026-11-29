import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/web_push.dart';
import '../../shared/ui.dart';

/// F-19: pusat notifikasi lintas workspace.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  static const _kPushEndpoint = 'coora.push.endpoint';
  static const _kPushLocalOnly = 'coora.push.local_only';

  NotificationPage? _page;
  bool _unreadOnly = false;
  bool _loading = false;
  Object? _error;
  MentionNotificationStore? _mentions;
  HomeStore? _home;
  int _lastHomeEpoch = 0;
  int? _lastHomeUnread;
  bool _pushSupported = false;
  bool _pushEnabled = false;
  bool _pushLocalOnly = false;
  bool _pushBusy = false;
  bool _pushTestBusy = false;
  String _pushPermission = 'default';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _loadPushState();
    });
  }

  Future<void> _loadPushState() async {
    final supported = isWebPushSupported();
    final perm = webPushPermissionState();
    final p = await SharedPreferences.getInstance();
    var existing = await getExistingPushSubscription();
    if (!demoMode && supported && perm == 'granted' && existing == null && mounted) {
      try {
        final scope = AppScope.of(context);
        final key = await scope.session.api.pushVapidPublicKey();
        if (key.isNotEmpty) {
          final synced = await syncWebPushIfGranted(key);
          if (synced != null) {
            await scope.session.api.subscribePush(
              endpoint: synced.endpoint,
              p256dh: synced.p256dh,
              auth: synced.auth,
            );
            existing = synced;
          }
        }
      } catch (_) {}
    }
    if (existing != null) {
      await p.setString(_kPushEndpoint, existing.endpoint);
      await p.remove(_kPushLocalOnly);
    }
    final localOnly = existing == null && (p.getBool(_kPushLocalOnly) ?? false);
    if (!mounted) return;
    setState(() {
      _pushSupported = supported || perm != 'unsupported';
      _pushPermission = perm;
      _pushLocalOnly = perm == 'granted' && localOnly;
      _pushEnabled = perm == 'granted' && (existing != null || localOnly);
    });
  }

  Future<void> _enablePush() async {
    if (_pushBusy) return;
    final scope = AppScope.of(context);
    if (demoMode) {
      setState(() {
        _pushEnabled = true;
        _pushLocalOnly = false;
        _pushPermission = 'granted';
      });
      toast(
        context,
        tr(
          'Push notifikasi diaktifkan (mode uji).',
          'Push notifications enabled (demo).',
        ),
      );
      return;
    }
    // Minta izin tepat di dalam klik user sebelum await jaringan agar tidak diblokir Safari/Firefox.
    final permFuture = requestOsNotificationPermission();
    setState(() => _pushBusy = true);
    try {
      final perm = await permFuture;
      if (!mounted) return;
      setState(() => _pushPermission = perm);
      if (perm == 'denied') {
        toast(
          context,
          tr(
            'Izin notifikasi browser ditolak. Aktifkan lewat ikon gembok di address bar.',
            'Browser notification permission denied. Enable it from browser site settings.',
          ),
        );
        return;
      }
      if (perm != 'granted') {
        toast(
          context,
          tr(
            'Izin notifikasi belum diberikan di browser.',
            'Browser notification permission was not granted.',
          ),
        );
        return;
      }

      final p = await SharedPreferences.getInstance();
      var vapidKey = '';
      try {
        vapidKey = await scope.session.api.pushVapidPublicKey();
      } catch (_) {}

      if (vapidKey.isNotEmpty && isWebPushSupported()) {
        try {
          final sub = await subscribeWebPush(vapidKey);
          await scope.session.api.subscribePush(
            endpoint: sub.endpoint,
            p256dh: sub.p256dh,
            auth: sub.auth,
          );
          await p.setString(_kPushEndpoint, sub.endpoint);
          await p.remove(_kPushLocalOnly);
          if (mounted) {
            setState(() {
              _pushEnabled = true;
              _pushLocalOnly = false;
              _pushPermission = webPushPermissionState();
            });
            toast(
              context,
              tr(
                'Push notifikasi perangkat diaktifkan.',
                'Device push notifications enabled.',
              ),
            );
          }
          return;
        } on ApiError {
          rethrow;
        } on StateError catch (e) {
          if (e.message.startsWith('push_permission_')) rethrow;
        } catch (_) {}
      }

      await p.setBool(_kPushLocalOnly, true);
      if (mounted) {
        setState(() {
          _pushEnabled = true;
          _pushLocalOnly = true;
          _pushPermission = webPushPermissionState();
        });
        toast(
          context,
          tr(
            'Notifikasi OS diaktifkan saat tab Coora terbuka (layanan push latar belakang browser ini tidak tersedia).',
            'OS notifications enabled while Coora is open (background push service unavailable in this browser).',
          ),
        );
      }
    } on ApiError catch (e) {
      if (mounted) toast(context, errorText(e));
    } on StateError catch (e) {
      if (mounted) {
        setState(() => _pushPermission = webPushPermissionState());
        toast(
          context,
          e.message.startsWith('push_permission_')
              ? tr(
                  'Izin notifikasi browser ditolak. Aktifkan lewat ikon gembok di address bar.',
                  'Browser notification permission denied. Enable it from browser site settings.',
                )
              : tr(
                  'Gagal mengaktifkan push notifikasi di browser ini.',
                  'Could not enable push notifications in this browser.',
                ),
        );
      }
    } catch (_) {
      if (mounted) {
        toast(
          context,
          tr(
            'Gagal mengaktifkan push notifikasi di browser ini.',
            'Could not enable push notifications in this browser.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pushBusy = false);
    }
  }

  Future<void> _testPush() async {
    if (_pushTestBusy) return;
    final scope = AppScope.of(context);
    setState(() => _pushTestBusy = true);
    try {
      var sentServer = false;
      if (!demoMode && !_pushLocalOnly) {
        try {
          await scope.session.api.testPush();
          sentServer = true;
        } catch (_) {}
      }
      var shownLocal = false;
      if (!sentServer) {
        shownLocal = await showOsNotification(
          title: 'Coora',
          body: tr(
            'Push notifikasi aktif di perangkat ini.',
            'Push notifications are active on this device.',
          ),
          tag: 'coora-test',
          url: '/notifications',
        );
      }
      if (mounted) {
        toast(
          context,
          (sentServer || shownLocal)
              ? tr(
                  'Notifikasi uji dikirim ke perangkat ini.',
                  'Test notification sent to this device.',
                )
              : tr(
                  'Izin notifikasi OS belum aktif di browser atau pengaturan sistem.',
                  'OS notification permission is not active in browser or system settings.',
                ),
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _pushTestBusy = false);
    }
  }

  Widget? _buildPushBanner(BuildContext context) {
    if (!_pushSupported && !demoMode) return null;
    if (_pushEnabled) {
      return Container(
        margin: const EdgeInsets.only(bottom: S.s4),
        padding: const EdgeInsets.symmetric(horizontal: S.s4, vertical: S.s3),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(S.rMd),
          border: Border.all(color: C.border),
        ),
        child: Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: C.success,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: S.s2),
            Expanded(
              child: Text(
                _pushLocalOnly
                    ? tr(
                        'Notifikasi OS aktif (saat tab Coora terbuka)',
                        'OS notifications active (while Coora is open)',
                      )
                    : tr(
                        'Push notifikasi perangkat aktif',
                        'Device push notifications active',
                      ),
                style: T.smallStrong.copyWith(color: C.text),
              ),
            ),
            TextLink(
              _pushTestBusy ? tr('Mengirim...', 'Sending...') : tr('Tes', 'Test'),
              onTap: _pushTestBusy ? () {} : _testPush,
            ),
            const SizedBox(width: S.s3),
            TextLink(
              tr('Atur', 'Settings'),
              onTap: () => context.go('/settings'),
            ),
          ],
        ),
      );
    }
    if (_pushPermission == 'denied') {
      return Container(
        margin: const EdgeInsets.only(bottom: S.s4),
        padding: const EdgeInsets.symmetric(horizontal: S.s4, vertical: S.s3),
        decoration: BoxDecoration(
          color: C.subtle,
          borderRadius: BorderRadius.circular(S.rMd),
          border: Border.all(color: C.border),
        ),
        child: Row(
          children: [
            Icon(Icons.notifications_off_outlined, size: 18, color: C.textSecondary),
            const SizedBox(width: S.s3),
            Expanded(
              child: Text(
                tr(
                  'Izin notifikasi diblokir browser. Izinkan notifikasi untuk situs ini di pengaturan browser.',
                  'Notifications are blocked by your browser. Allow notifications in browser site settings.',
                ),
                style: T.small,
              ),
            ),
            const SizedBox(width: S.s2),
            TextLink(
              tr('Atur', 'Settings'),
              onTap: () => context.go('/settings'),
            ),
          ],
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: S.s4),
      padding: const EdgeInsets.all(S.s4),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rMd),
        border: Border.all(color: C.border),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: C.accentSubtle,
              borderRadius: BorderRadius.circular(S.rSm),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.notifications_active_outlined,
              size: 20,
              color: C.primary,
            ),
          ),
          const SizedBox(width: S.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Aktifkan push notifikasi', 'Enable push notifications'),
                  style: T.bodyStrong,
                ),
                Text(
                  tr(
                    'Terima pemberitahuan chat, mention, dan tugas di perangkat walau tab diminimize atau ditutup.',
                    'Get chat, mention, and task alerts on your device even when the tab is minimized or closed.',
                  ),
                  style: T.small,
                ),
              ],
            ),
          ),
          const SizedBox(width: S.s3),
          Btn(
            _pushBusy
                ? tr('Mengaktifkan...', 'Enabling...')
                : tr('Aktifkan', 'Enable'),
            kind: BtnKind.primary,
            busy: _pushBusy,
            onPressed: _pushBusy ? null : _enablePush,
          ),
        ],
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    if (_mentions != scope.mentions) {
      _mentions?.removeListener(_onMentionsChanged);
      _mentions = scope.mentions;
      scope.mentions.addListener(_onMentionsChanged);
    }
    if (_home != scope.home) {
      _home?.removeListener(_onHomeChanged);
      _home = scope.home;
      _lastHomeEpoch = scope.home.notificationEpoch;
      _lastHomeUnread = scope.home.data?.unread;
      scope.home.addListener(_onHomeChanged);
    }
  }

  void _onMentionsChanged() {
    if (mounted) setState(() {});
  }

  void _onHomeChanged() {
    final home = _home;
    if (!mounted || home == null) return;
    final epoch = home.notificationEpoch;
    final unread = home.data?.unread;
    final epochChanged = epoch != _lastHomeEpoch;
    final unreadIncreased =
        unread != null && _lastHomeUnread != null && unread > _lastHomeUnread!;
    _lastHomeEpoch = epoch;
    if (unread != null) _lastHomeUnread = unread;
    if ((epochChanged || unreadIncreased) && !_loading) {
      _load().ignore();
    }
  }

  @override
  void dispose() {
    _mentions?.removeListener(_onMentionsChanged);
    _home?.removeListener(_onHomeChanged);
    super.dispose();
  }

  Future<void> _load() async {
    _loading = true;
    final scope = AppScope.of(context);
    try {
      await scope.mentions
          .syncFromWorkspaces(
            scope.home.data?.workspaces ?? const [],
            force: true,
          )
          .catchError((_) {});
      final p = await scope.session.api.notifications(unreadOnly: _unreadOnly);
      _lastHomeUnread = p.unread;
      if (mounted) {
        setState(() {
          _page = p;
          _error = null;
        });
      }
      scope.home.refresh().ignore();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      _loading = false;
    }
  }

  Future<void> _readAll() async {
    final scope = AppScope.of(context);
    try {
      await Future.wait([
        scope.session.api.markAllRead(),
        scope.mentions.markAllRead(),
      ]);
      scope.home.markAllNotificationsReadLocal();
      await _load();
      await scope.home.refresh();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _open(AppNotification n) async {
    final scope = AppScope.of(context);
    if (n.kind == 'chat_mention') {
      await scope.mentions.markRead(n.id);
      if (mounted) context.go('/w/${n.workspaceId}/chat');
      return;
    }
    if (!n.isRead) {
      try {
        await scope.session.api.markRead(n.id);
        scope.home.markNotificationReadLocal();
      } on ApiError {
        // Tetap buka tujuan walau status baca gagal disimpan.
      }
    }
    if (!mounted) return;
    scope.home.refresh().ignore();
    final q = n.taskId == null ? '' : '/tasks?t=${n.taskId}';
    context.go('/w/${n.workspaceId}$q');
  }

  IconData _icon(String kind) {
    if (kind == 'chat_mention') return Icons.alternate_email;
    if (kind.contains('blocker')) return Icons.flag_outlined;
    if (kind.contains('deadline') || kind.contains('reminder')) {
      return Icons.calendar_today_outlined;
    }
    return Icons.check;
  }

  @override
  Widget build(BuildContext context) =>
      _page == null ? _content(context) : PageEnter(child: _content(context));

  Widget _content(BuildContext context) {
    final p = _page;
    final mentions = _mentions ?? AppScope.of(context).mentions;
    if (p == null && _error == null) {
      return const DelayedReveal(child: SkeletonPage());
    }
    if (p == null) {
      return StateView(
        icon: Icons.cloud_off_outlined,
        title: tr('Gagal memuat notifikasi', 'Failed to load notifications'),
        body: errorText(_error!),
        action: Btn(tr('Coba lagi', 'Try again'), onPressed: _load),
      );
    }
    final mentionItems = mentions.items(unreadOnly: _unreadOnly);
    final serverMentionKeys = {
      for (final s in p.items)
        if (s.kind == 'chat_mention') '${s.workspaceId}|${s.body}',
    };
    final extraMentions = [
      for (final m in mentionItems)
        if (!serverMentionKeys.contains('${m.workspaceId}|${m.body}')) m,
    ];
    final mergedItems = [...extraMentions, ...p.items]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final extraUnreadMentions = mentions
        .items(unreadOnly: true)
        .where((m) => !serverMentionKeys.contains('${m.workspaceId}|${m.body}'))
        .length;
    final totalUnread = p.unread + extraUnreadMentions;
    final children = <Widget>[
      Semantics(
        header: true,
        child: Text(tr('Notifikasi', 'Notifications'), style: T.title),
      ),
      const SizedBox(height: S.s2),
      Row(
        children: [
          Expanded(
            child: Text(
              totalUnread == 0
                  ? tr('Semua sudah dibaca.', 'All caught up.')
                  : tr(
                      '$totalUnread belum dibaca dari semua workspace.',
                      '$totalUnread unread across all workspaces.',
                    ),
              style: T.body.copyWith(color: C.textSecondary, fontSize: 16),
            ),
          ),
          if (totalUnread > 0)
            // TextLink punya padding 6 px untuk area hover; digeser agar
            // teksnya rata dengan tepi kanan kartu di bawahnya.
            Transform.translate(
              offset: const Offset(6, 0),
              child: TextLink(
                tr('Tandai semua dibaca', 'Mark all as read'),
                onTap: _readAll,
              ),
            ),
        ],
      ),
      const SizedBox(height: S.s4),
      ?_buildPushBanner(context),
      Align(
        alignment: Alignment.centerLeft,
        child: SegmentedTabs(
          labels: [
            tr('Semua', 'All'),
            tr('Belum dibaca', 'Unread'),
          ],
          counts: [null, totalUnread],
          selected: _unreadOnly ? 1 : 0,
          onSelect: (i) {
            setState(() => _unreadOnly = i == 1);
            _load();
          },
        ),
      ),
      const SizedBox(height: S.s4),
      if (mergedItems.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: S.s7),
          child: StateView(
            icon: Icons.notifications_none,
            title: _unreadOnly
                ? tr('Semua sudah dibaca', 'All caught up')
                : tr('Belum ada notifikasi', 'No notifications yet'),
            body: tr(
              'Notifikasi tentang tugas, jadwal, mention, dan masalah akan muncul di sini.',
              'Updates on tasks, schedules, mentions, and problems will appear here.',
            ),
            action: Btn(
              tr('Kembali ke Beranda', 'Back to Home'),
              onPressed: () => context.go('/'),
            ),
          ),
        )
      else
        ..._grouped(mergedItems),
    ];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: pagePadding(context),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, i) => children[i],
              childCount: children.length,
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _grouped(List<AppNotification> items) {
    final sorted = List.of(items)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final groups = <String, List<AppNotification>>{};
    for (final n in sorted) {
      final d = daysFromToday(n.createdAt);
      final label = d == 0
          ? tr('Hari ini', 'Today')
          : (d == -1 ? tr('Kemarin', 'Yesterday') : longDate(n.createdAt));
      groups.putIfAbsent(label, () => []).add(n);
    }
    return [
      for (final entry in groups.entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: S.s2, bottom: S.s2),
          child: Text(
            entry.key,
            style: T.smallStrong.copyWith(color: C.textSecondary),
          ),
        ),
        RepaintBoundary(
          child: Container(
            clipBehavior: Clip.antiAlias,
            margin: const EdgeInsets.only(bottom: S.s4),
            decoration: BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(S.rLg),
            ),
            // Garis di lapisan depan: warna item belum dibaca tidak menimpanya.
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(S.rLg),
              border: Border.all(color: C.border),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (final n in entry.value)
                    ListTile(
                      tileColor: n.isRead ? null : C.accentSubtle,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: S.s4,
                        vertical: 4,
                      ),
                      leading: Icon(
                        _icon(n.kind),
                        color: n.kind == 'chat_mention'
                            ? C.primary
                            : (n.kind.contains('blocker') ? C.warning : C.icon),
                      ),
                      title: Text(n.title, style: T.bodyStrong),
                      subtitle: Text(
                        '${n.body}\n${relativeTime(n.createdAt)}',
                        style: T.small,
                      ),
                      isThreeLine: true,
                      trailing: n.isRead
                          ? null
                          : Semantics(
                              label: tr('Belum dibaca', 'Unread'),
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: C.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                      onTap: () => _open(n),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    ];
  }
}
