import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../features/voice/voice_controller.dart';
import '../features/workspace/dialogs.dart';
import 'ui.dart';

/// Kerangka aplikasi: satu navigasi di kiri, fitur workspace jadi submenunya.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _scaffold = GlobalKey<ScaffoldState>();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final home = AppScope.of(context).home;
    if (home.data == null) {
      home.refresh().catchError((_) => HomeData.fromJson(const {}));
    }
  }

  bool _searchOpen = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final sidebar = _Sidebar(
      location: widget.location,
      onSearch: _openSearch,
      onNavigate: () {
        if (compact) _scaffold.currentState?.closeDrawer();
      },
    );

    final body = Column(
      children: [
        if (demoMode) const _DemoBanner(),
        Expanded(
          child: Material(type: MaterialType.transparency, child: widget.child),
        ),
      ],
    );

    final Widget shell = compact
        ? Scaffold(
            key: _scaffold,
            backgroundColor: C.surface,
            drawer: Drawer(
              backgroundColor: C.canvas,
              width: 300,
              shape: const RoundedRectangleBorder(),
              child: SafeArea(child: sidebar),
            ),
            appBar: AppBar(
              backgroundColor: C.surface,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              shape: const Border(bottom: BorderSide(color: C.border)),
              leading: IconBtn(
                Icons.menu,
                label: 'Buka menu',
                onTap: () => _scaffold.currentState?.openDrawer(),
              ),
              titleSpacing: 0,
              title: const CooraLogo(),
              actions: [
                IconBtn(
                  Icons.search,
                  label: 'Cari di Coora',
                  onTap: _openSearch,
                ),
                const SizedBox(width: S.s1),
              ],
            ),
            body: SafeArea(top: false, child: body),
          )
        : Scaffold(
            backgroundColor: C.canvas,
            body: Row(
              children: [
                SizedBox(width: 272, child: sidebar),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 12, 12, 12),
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: C.surface,
                        borderRadius: BorderRadius.circular(S.rLg),
                        border: Border.all(color: C.border),
                      ),
                      child: body,
                    ),
                  ),
                ),
              ],
            ),
          );

    return shell;
  }
}

class _DemoBanner extends StatelessWidget {
  const _DemoBanner();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: C.warningBg,
    padding: const EdgeInsets.symmetric(horizontal: S.s4, vertical: 6),
    child: Text(
      'Versi uji: data hanya tersimpan di browser ini. Jangan pakai sandi asli.',
      style: T.smallStrong.copyWith(color: C.warning),
      textAlign: TextAlign.center,
    ),
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.location,
    required this.onSearch,
    required this.onNavigate,
  });
  final String location;
  final VoidCallback onSearch, onNavigate;

  void _go(BuildContext c, String path) {
    onNavigate();
    c.go(path);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final seg = Uri.parse(location).pathSegments;
    final openId = seg.length >= 2 && seg[0] == 'w' ? seg[1] : null;
    final sub = seg.length >= 3 ? seg[2] : '';

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Navigasi utama',
      child: Padding(
        padding: const EdgeInsets.all(S.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(8, 8, 8, 12),
              child: Align(alignment: Alignment.centerLeft, child: CooraLogo()),
            ),
            _SearchTrigger(onTap: onSearch),
            const SizedBox(height: S.s3),
            Expanded(
              child: ListenableBuilder(
                listenable: scope.home,
                builder: (context, _) {
                  final data = scope.home.data;
                  return ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      _NavItem(
                        icon: Icons.home_outlined,
                        label: 'Beranda',
                        active: location == '/',
                        onTap: () => _go(context, '/'),
                      ),
                      _NavItem(
                        icon: Icons.calendar_today_outlined,
                        label: 'Kalender saya',
                        active: location == '/kalender',
                        onTap: () => _go(context, '/kalender'),
                      ),
                      _NavItem(
                        icon: Icons.notifications_none,
                        label: 'Notifikasi',
                        badge: data?.unread ?? 0,
                        active: location == '/notifikasi',
                        onTap: () => _go(context, '/notifikasi'),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 18, 10, 6),
                        child: Text(
                          'Workspace',
                          style: T.smallStrong.copyWith(color: C.textSecondary),
                        ),
                      ),
                      if (data == null)
                        const Padding(
                          padding: EdgeInsets.all(10),
                          child: SkeletonBar(height: 20),
                        )
                      else if (data.workspaces.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Text('Belum ada workspace', style: T.small),
                        ),
                      for (final w
                          in data?.workspaces ??
                              const <WorkspaceSummary>[]) ...[
                        _WorkspaceItem(
                          w: w,
                          open: w.id == openId,
                          onTap: () => _go(context, '/w/${w.id}'),
                        ),
                        _SubMenu(
                          open: w.id == openId,
                          children: [
                            _NavItem(
                              indent: true,
                              icon: Icons.space_dashboard_outlined,
                              label: 'Ringkasan',
                              active: sub.isEmpty,
                              onTap: () => _go(context, '/w/${w.id}'),
                            ),
                            _NavItem(
                              indent: true,
                              icon: Icons.chat_bubble_outline,
                              label: 'Chat',
                              active: sub == 'chat',
                              onTap: () => _go(context, '/w/${w.id}/chat'),
                            ),
                            _NavItem(
                              indent: true,
                              icon: Icons.check,
                              label: 'Tugas',
                              active: sub == 'tugas',
                              onTap: () => _go(context, '/w/${w.id}/tugas'),
                            ),
                            _NavItem(
                              indent: true,
                              icon: Icons.calendar_today_outlined,
                              label: 'Kalender',
                              active: sub == 'kalender',
                              onTap: () => _go(context, '/w/${w.id}/kalender'),
                            ),
                            _NavItem(
                              indent: true,
                              icon: Icons.insert_drive_file_outlined,
                              label: 'File',
                              active: sub == 'file',
                              onTap: () => _go(context, '/w/${w.id}/file'),
                            ),
                            _NavItem(
                              indent: true,
                              icon: Icons.mic_none,
                              label: 'Voice',
                              active: sub == 'voice',
                              onTap: () => _go(context, '/w/${w.id}/voice'),
                            ),
                            _NavItem(
                              indent: true,
                              icon: Icons.group_outlined,
                              label: 'Atur',
                              active: sub == 'atur',
                              onTap: () => _go(context, '/w/${w.id}/atur'),
                            ),
                          ],
                        ),
                      ],
                      _NavItem(
                        icon: Icons.add,
                        label: 'Buat workspace',
                        onTap: () async {
                          onNavigate();
                          final id = await showCreateWorkspace(context);
                          if (id != null && context.mounted) {
                            context.go('/w/$id');
                          }
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
            _VoiceBar(onOpen: (id) => _go(context, '/w/$id/voice')),
            _ProfileButton(session: scope.session, onNavigate: onNavigate),
          ],
        ),
      ),
    );
  }
}

/// Submenu workspace membuka dari atas supaya item di bawahnya tidak melompat.
class _SubMenu extends StatelessWidget {
  const _SubMenu({required this.open, required this.children});
  final bool open;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: kEaseOut,
      alignment: Alignment.topCenter,
      child: open
          ? Container(
              margin: const EdgeInsets.only(left: 18, top: 2, bottom: 6),
              padding: const EdgeInsets.only(left: 6),
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: C.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            )
          : const SizedBox(width: double.infinity),
    ),
  );
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    this.onTap,
    this.active = false,
    this.indent = false,
    this.badge = 0,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active, indent;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final soon = onTap == null;
    final fg = soon ? C.textPlaceholder : (active ? C.accentText : C.text);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        button: !soon,
        selected: active,
        enabled: !soon,
        label: soon
            ? '$label, segera hadir'
            : (badge > 0 ? '$label, $badge belum dibaca' : label),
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
                Icon(
                  icon,
                  size: 18,
                  color: active
                      ? C.accentText
                      : (soon ? C.textPlaceholder : C.icon),
                ),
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
                if (badge > 0)
                  Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    height: 20,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(
                      color: C.inverse,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      style: T.smallStrong.copyWith(
                        color: Colors.white,
                        fontSize: 12,
                        height: 1,
                      ),
                    ),
                  ),
                const SizedBox(width: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceItem extends StatelessWidget {
  const _WorkspaceItem({
    required this.w,
    required this.open,
    required this.onTap,
  });
  final WorkspaceSummary w;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Semantics(
      button: true,
      label: w.openBlockers > 0
          ? '${w.name}, ${w.openBlockers} hambatan terbuka'
          : w.name,
      excludeSemantics: true,
      onTap: onTap,
      child: _Hoverable(
        onTap: onTap,
        child: SizedBox(
          height: isCompact(context) ? 44 : 36,
          child: Row(
            children: [
              const SizedBox(width: 8),
              WorkspaceMark(w.name, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  w.name,
                  overflow: TextOverflow.ellipsis,
                  style: T.body.copyWith(fontSize: 14),
                ),
              ),
              if (w.openBlockers > 0)
                Text(
                  '${w.openBlockers}',
                  style: T.smallStrong.copyWith(color: C.warning),
                ),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: open ? .25 : 0,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: kEaseOut,
                child: const Icon(Icons.chevron_right, size: 16, color: C.icon),
              ),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    ),
  );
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
                            ? 'Menyambung ulang'
                            : 'Terhubung ke voice',
                        style: T.smallStrong,
                      ),
                      Text(
                        voice.workspaceName ?? '',
                        style: T.small.copyWith(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
              IconBtn(
                voice.micOn ? Icons.mic_none : Icons.mic_off_outlined,
                label: voice.micOn ? 'Matikan mikrofon' : 'Nyalakan mikrofon',
                onTap: voice.toggleMic,
              ),
              IconBtn(
                Icons.call_end,
                label: 'Keluar voice',
                onTap: voice.leave,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ProfileButton extends StatelessWidget {
  const _ProfileButton({required this.session, required this.onNavigate});
  final Session session;
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context) {
    final u = session.user;
    if (u == null) return const SizedBox.shrink();
    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(C.surface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(S.rMd),
            side: const BorderSide(color: C.border),
          ),
        ),
      ),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Row(
            children: [
              Avatar(u.displayName, size: 32),
              const SizedBox(width: S.s2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      u.displayName,
                      style: T.smallStrong,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      accountHandle(u.email),
                      style: T.small.copyWith(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        MenuItemButton(
          leadingIcon: const Icon(Icons.edit_outlined, size: 18),
          onPressed: () {
            onNavigate();
            _showRenameDialog(context, session);
          },
          child: Text('Ubah nama tampilan', style: T.body),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.settings_outlined, size: 18),
          onPressed: () {
            onNavigate();
            context.go('/akun');
          },
          child: Text('Pengaturan', style: T.body),
        ),
        const Divider(height: 1),
        MenuItemButton(
          leadingIcon: const Icon(Icons.logout, size: 18, color: C.danger),
          onPressed: () {
            AppScope.of(context).voice.leave();
            AppScope.of(context).home.clear();
            session.signOut();
          },
          child: Text('Keluar', style: T.body.copyWith(color: C.danger)),
        ),
      ],
      builder: (context, ctl, _) => Semantics(
        button: true,
        label: 'Menu profil ${u.displayName}',
        excludeSemantics: true,
        onTap: () => ctl.isOpen ? ctl.close() : ctl.open(),
        child: _Hoverable(
          onTap: () => ctl.isOpen ? ctl.close() : ctl.open(),
          child: Padding(
            padding: const EdgeInsets.all(S.s2),
            child: Row(
              children: [
                Avatar(u.displayName, size: 32),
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
                      Text(
                        accountHandle(u.email),
                        style: T.small.copyWith(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.expand_more, size: 18, color: C.icon),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchTrigger extends StatelessWidget {
  const _SearchTrigger({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Cari di Coora, pintasan Ctrl K',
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
            const Icon(Icons.search, size: 16, color: C.icon),
            const SizedBox(width: S.s2),
            Expanded(
              child: Text(
                'Cari di Coora',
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
  title: 'Cari di Coora',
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
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final d = AppScope.of(context).home.data;
    final items = <({IconData icon, String title, String meta, String path})>[
      const (
        icon: Icons.home_outlined,
        title: 'Beranda',
        meta: 'Ringkasan tugas dan jadwal',
        path: '/',
      ),
      const (
        icon: Icons.calendar_today_outlined,
        title: 'Kalender saya',
        meta: 'Semua workspace',
        path: '/kalender',
      ),
      const (
        icon: Icons.notifications_none,
        title: 'Notifikasi',
        meta: 'Pusat pemberitahuan',
        path: '/notifikasi',
      ),
      const (
        icon: Icons.settings_outlined,
        title: 'Pengaturan akun',
        meta: 'Profil dan notifikasi',
        path: '/akun',
      ),
      if (d != null) ...[
        for (final w in d.workspaces)
          (
            icon: Icons.folder_outlined,
            title: w.name,
            meta: 'Workspace · ${w.completedTasks}/${w.totalTasks} tugas',
            path: '/w/${w.id}',
          ),
        for (final t in d.myTasks)
          (
            icon: Icons.check_circle_outline,
            title: t.title,
            meta: '${t.workspaceName} · ${t.status.label}',
            path: '/w/${t.workspaceId}/tugas?t=${t.id}',
          ),
        for (final s in d.schedules)
          (
            icon: Icons.event_outlined,
            title: s.title,
            meta:
                '${dayMonth(s.startsAt)} ${hhmm(s.startsAt)} · ${s.workspaceName}',
            path: '/w/${s.workspaceId}/kalender',
          ),
      ],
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
          autofocus: true,
          style: T.body,
          decoration: const InputDecoration(
            hintText: 'Cari workspace, tugas, jadwal, atau halaman...',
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
              'Tidak ada hasil untuk "${_q.text.trim()}".',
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
  }
}

Future<void> _showRenameDialog(BuildContext context, Session session) async {
  final nameCtl = TextEditingController(text: session.user?.displayName ?? '');
  final form = GlobalKey<FormState>();
  var busy = false;
  await showCooraDialog<void>(
    context,
    title: 'Ubah nama tampilan',
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const FieldLabel('Nama tampilan'),
            TextFormField(
              controller: nameCtl,
              autofocus: true,
              maxLength: 60,
              style: T.body,
              decoration: const InputDecoration(counterText: ''),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Nama wajib diisi.' : null,
            ),
            const SizedBox(height: S.s4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Btn('Batal', onPressed: () => Navigator.of(ctx).pop()),
                const SizedBox(width: S.s2),
                Btn(
                  'Simpan',
                  kind: BtnKind.primary,
                  busy: busy,
                  onPressed: () async {
                    if (!form.currentState!.validate()) return;
                    set(() => busy = true);
                    try {
                      await session.rename(nameCtl.text.trim());
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (context.mounted) toast(context, 'Nama diperbarui.');
                    } catch (e) {
                      set(() => busy = false);
                      if (context.mounted) toast(context, errorText(e));
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  nameCtl.dispose();
}
