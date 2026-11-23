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
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final scope = AppScope.of(context);
    try {
      final p = await scope.session.api.notifications(unreadOnly: _unreadOnly);
      if (mounted) {
        setState(() {
          _page = p;
          _error = null;
        });
      }
      scope.home.refresh().ignore();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _readAll() async {
    try {
      await AppScope.of(context).session.api.markAllRead();
      await _load();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _open(AppNotification n) async {
    final api = AppScope.of(context).session.api;
    if (!n.isRead) {
      try {
        await api.markRead(n.id);
      } on ApiError {
        // Tetap buka tujuan walau status baca gagal disimpan.
      }
    }
    if (!mounted) return;
    AppScope.of(context).home.refresh().ignore();
    final q = n.taskId == null ? '' : '/tugas?t=${n.taskId}';
    context.go('/w/${n.workspaceId}$q');
  }

  IconData _icon(String kind) {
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
    final compact = isCompact(context);
    if (p == null && _error == null) {
      return const DelayedReveal(child: SkeletonPage());
    }
    if (p == null) {
      return StateView(
        icon: Icons.cloud_off_outlined,
        title: 'Gagal memuat notifikasi',
        body: errorText(_error!),
        action: Btn('Coba lagi', onPressed: _load),
      );
    }
    return SingleChildScrollView(
      padding: EdgeInsets.all(compact ? S.s4 : S.s7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('Notifikasi', style: compact ? T.title : T.display),
          ),
          const SizedBox(height: S.s2),
          Row(
            children: [
              Expanded(
                child: Text(
                  p.unread == 0
                      ? 'Semua sudah dibaca.'
                      : '${p.unread} belum dibaca dari semua workspace.',
                  style: T.body.copyWith(color: C.textSecondary, fontSize: 16),
                ),
              ),
              if (p.unread > 0)
                TextLink('Tandai semua dibaca', onTap: _readAll),
            ],
          ),
          const SizedBox(height: S.s4),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: S.s2,
              children: [
                Btn(
                  'Semua',
                  kind: _unreadOnly ? BtnKind.ghost : BtnKind.secondary,
                  onPressed: () {
                    setState(() => _unreadOnly = false);
                    _load();
                  },
                ),
                Btn(
                  'Belum dibaca ${p.unread}',
                  kind: _unreadOnly ? BtnKind.secondary : BtnKind.ghost,
                  onPressed: () {
                    setState(() => _unreadOnly = true);
                    _load();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: S.s4),
          if (p.items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: S.s7),
              child: StateView(
                icon: Icons.notifications_none,
                title: _unreadOnly ? 'Semua sudah dibaca' : 'Belum ada notifikasi',
                body: 'Notifikasi tentang tugas, jadwal, dan hambatan akan muncul di sini.',
                action: Btn('Kembali ke Beranda', onPressed: () => context.go('/')),
              ),
            )
          else
            ..._grouped(p.items),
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
          ? 'Hari ini'
          : (d == -1 ? 'Kemarin' : longDate(n.createdAt));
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
                      color: n.kind.contains('blocker') ? C.warning : C.icon,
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
                            label: 'Belum dibaca',
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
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
