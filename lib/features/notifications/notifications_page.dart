import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../shared/ui.dart';

/// F-19: pusat notifikasi lintas workspace.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  NotificationPage? _page;
  bool _unreadOnly = false;
  bool _loading = false;
  Object? _error;
  MentionNotificationStore? _mentions;
  HomeStore? _home;
  int _lastHomeEpoch = 0;
  int? _lastHomeUnread;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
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
    return SingleChildScrollView(
      padding: pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                TextLink(
                  tr('Tandai semua dibaca', 'Mark all as read'),
                  onTap: _readAll,
                ),
            ],
          ),
          const SizedBox(height: S.s4),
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
        ],
      ),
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
        Container(
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: S.s4),
          decoration: BoxDecoration(
            color: C.surface,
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
      ],
    ];
  }
}
