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

class _AppShellState extends State<AppShell> {
  final _scaffold = GlobalKey<ScaffoldState>();
  bool _searchOpen = false;
  bool _resizing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final home = AppScope.of(context).home;
    if (home.data == null) {
      home.refresh().catchError((_) => HomeData.fromJson(const {}));
    }
  }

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

  void _go(String path) {
    if (isCompact(context)) _scaffold.currentState?.closeDrawer();
    context.go(path);
  }

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);

    final body = Column(
      children: [
        if (demoMode) const _DemoBanner(),
        Expanded(
          child: Material(type: MaterialType.transparency, child: widget.child),
        ),
      ],
    );

    if (compact) {
      return Scaffold(
        key: _scaffold,
        backgroundColor: C.page,
        drawer: Drawer(
          backgroundColor: C.canvas,
          width: 300,
          shape: const RoundedRectangleBorder(),
          child: SafeArea(
            child: _Sidebar(
              location: widget.location,
              onSearch: _openSearch,
              onGo: _go,
            ),
          ),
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
          title: CooraLogo(onTap: () => _go('/')),
          actions: [
            IconBtn(Icons.search, label: 'Cari di Coora', onTap: _openSearch),
            const SizedBox(width: S.s1),
          ],
        ),
        body: SafeArea(top: false, child: SidebarSpace(width: 0, child: body)),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge([Prefs.sidebarHidden, Prefs.sidebarWidth]),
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
      label: 'Ubah lebar sidebar',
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

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Agenda hari ini dari jadwal dan tenggat tugas, untuk penanda di menu.
int _todayCount(HomeData? d, {String? workspaceId}) {
  if (d == null) return 0;
  final now = DateTime.now();
  return d.schedules
          .where(
            (s) =>
                _sameDay(s.startsAt, now) &&
                (workspaceId == null || s.workspaceId == workspaceId),
          )
          .length +
      d.myTasks
          .where(
            (t) =>
                t.dueAt != null &&
                _sameDay(t.dueAt!, now) &&
                (workspaceId == null || t.workspaceId == workspaceId),
          )
          .length;
}

class _Sidebar extends StatefulWidget {
  const _Sidebar({
    required this.location,
    required this.onSearch,
    required this.onGo,
    this.onHide,
  });
  final String location;
  final VoidCallback onSearch;
  final ValueChanged<String> onGo;
  final VoidCallback? onHide;

  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  /// Workspace yang dibuka atau ditutup manual, menimpa keadaan bawaan.
  final _toggled = <String, bool>{};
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
      label: 'Navigasi utama',
      child: Padding(
        padding: const EdgeInsets.all(S.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 0, 10),
              child: Row(
                children: [
                  CooraLogo(onTap: () => go('/')),
                  const Spacer(),
                  if (widget.onHide != null)
                    IconBtn(
                      Icons.keyboard_double_arrow_left,
                      label: 'Sembunyikan sidebar',
                      onTap: widget.onHide!,
                    ),
                ],
              ),
            ),
            _SearchTrigger(onTap: widget.onSearch),
            const SizedBox(height: S.s3),
            Expanded(
              child: ListenableBuilder(
                listenable: scope.home,
                builder: (context, _) {
                  final data = scope.home.data;
                  final today = _todayCount(data);
                  return ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      _NavItem(
                        icon: Icons.home_outlined,
                        label: 'Beranda',
                        active: location == '/',
                        onTap: () => go('/'),
                      ),
                      _NavItem(
                        icon: Icons.calendar_today_outlined,
                        label: 'Kalender saya',
                        badge: today,
                        badgeLabel: 'agenda hari ini',
                        active: location == '/kalender',
                        onTap: () => go('/kalender'),
                      ),
                      _NavItem(
                        icon: Icons.notifications_none,
                        label: 'Notifikasi',
                        badge: data?.unread ?? 0,
                        badgeLabel: 'belum dibaca',
                        active: location == '/notifikasi',
                        onTap: () => go('/notifikasi'),
                      ),
                      _SectionToggle(
                        label: 'Workspace',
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
                            else if (data.workspaces.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                child: Text(
                                  'Belum ada workspace',
                                  style: T.small,
                                ),
                              ),
                            for (final w
                                in data?.workspaces ??
                                    const <WorkspaceSummary>[])
                              ..._workspace(context, w, data!, openId, sub),
                            _NavItem(
                              icon: Icons.add,
                              label: 'Buat workspace',
                              onTap: () async {
                                final id = await showCreateWorkspace(context);
                                if (id != null && context.mounted) {
                                  go('/w/$id');
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            _VoiceBar(onOpen: (id) => go('/w/$id/voice')),
            const SizedBox(height: S.s1),
            _NavItem(
              icon: Icons.settings_outlined,
              label: 'Pengaturan',
              active: location == '/akun',
              onTap: () => go('/akun'),
            ),
            const SizedBox(height: S.s1),
            _ProfileCard(session: scope.session),
          ],
        ),
      ),
    );
  }

  List<Widget> _workspace(
    BuildContext context,
    WorkspaceSummary w,
    HomeData data,
    String? openId,
    String sub,
  ) {
    final active = w.id == openId;
    final open = _toggled[w.id] ?? active;
    final today = _todayCount(data, workspaceId: w.id);
    void go(String tail) => widget.onGo('/w/${w.id}$tail');
    return [
      _WorkspaceItem(
        w: w,
        open: open,
        onTap: () {
          setState(() => _toggled[w.id] = true);
          go('');
        },
        onToggle: () => setState(() => _toggled[w.id] = !open),
      ),
      _Collapse(
        open: open,
        child: Container(
          margin: const EdgeInsets.only(left: 18, top: 2, bottom: 6),
          padding: const EdgeInsets.only(left: 6),
          decoration: const BoxDecoration(
            border: Border(left: BorderSide(color: C.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _NavItem(
                icon: Icons.space_dashboard_outlined,
                label: 'Ringkasan',
                active: active && sub.isEmpty,
                onTap: () => go(''),
              ),
              _NavItem(
                icon: Icons.chat_bubble_outline,
                label: 'Chat',
                active: active && sub == 'chat',
                onTap: () => go('/chat'),
              ),
              _NavItem(
                icon: Icons.check,
                label: 'Tugas',
                badge: w.openBlockers,
                badgeLabel: 'hambatan terbuka',
                active: active && sub == 'tugas',
                onTap: () => go('/tugas'),
              ),
              _NavItem(
                icon: Icons.calendar_today_outlined,
                label: 'Kalender',
                dot: today > 0,
                badgeLabel: 'ada agenda hari ini',
                active: active && sub == 'kalender',
                onTap: () => go('/kalender'),
              ),
              _NavItem(
                icon: Icons.insert_drive_file_outlined,
                label: 'File',
                active: active && sub == 'file',
                onTap: () => go('/file'),
              ),
              _NavItem(
                icon: Icons.mic_none,
                label: 'Voice',
                dot: w.activeVoice > 0,
                badgeLabel: '${w.activeVoice} orang di voice',
                active: active && sub == 'voice',
                onTap: () => go('/voice'),
              ),
              _NavItem(
                icon: Icons.group_outlined,
                label: 'Atur',
                active: active && sub == 'atur',
                onTap: () => go('/atur'),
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
    final home = AppScope.of(context).home;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Navigasi utama',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.s4),
        child: ListenableBuilder(
          listenable: home,
          builder: (context, _) {
            final data = home.data;
            Widget item(
              IconData icon,
              String label,
              String path, {
              int badge = 0,
            }) => _RailButton(
              icon: icon,
              label: badge > 0 ? '$label, $badge baru' : label,
              active: location == path,
              badge: badge,
              onTap: () => onGo(path),
            );
            return Column(
              children: [
                IconBtn(
                  Icons.keyboard_double_arrow_right,
                  label: 'Tampilkan sidebar',
                  onTap: onShow,
                ),
                const SizedBox(height: S.s2),
                IconBtn(Icons.search, label: 'Cari di Coora', onTap: onSearch),
                const SizedBox(height: S.s2),
                item(Icons.home_outlined, 'Beranda', '/'),
                item(
                  Icons.calendar_today_outlined,
                  'Kalender saya',
                  '/kalender',
                  badge: _todayCount(data),
                ),
                item(
                  Icons.notifications_none,
                  'Notifikasi',
                  '/notifikasi',
                  badge: data?.unread ?? 0,
                ),
                const Spacer(),
                item(Icons.settings_outlined, 'Pengaturan', '/akun'),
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
  const _Collapse({required this.open, required this.child});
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
      label: open ? 'Tutup daftar $label' : 'Buka daftar $label',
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
              _Chevron(open: open),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.open});
  final bool open;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? .25 : 0,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    curve: kEaseOut,
    child: const Icon(Icons.chevron_right, size: 16, color: C.icon),
  );
}

class _Badge extends StatelessWidget {
  const _Badge(this.count);
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 20),
    height: 20,
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    decoration: BoxDecoration(
      color: C.danger,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      count > 99 ? '99+' : '$count',
      style: T.smallStrong.copyWith(
        color: Colors.white,
        fontSize: 12,
        height: 1,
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
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active, dot;
  final int badge;
  final String badgeLabel;

  @override
  Widget build(BuildContext context) {
    final fg = active ? C.accentText : C.text;
    final note = badge > 0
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
                if (badge > 0) _Badge(badge) else if (dot) const _Dot(),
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
    required this.onToggle,
  });
  final WorkspaceSummary w;
  final bool open;
  final VoidCallback onTap, onToggle;

  @override
  Widget build(BuildContext context) {
    final height = isCompact(context) ? 44.0 : 36.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Expanded(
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
                  height: height,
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
                      if (w.openBlockers > 0) _Badge(w.openBlockers),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            expanded: open,
            label: open ? 'Tutup menu ${w.name}' : 'Buka menu ${w.name}',
            excludeSemantics: true,
            onTap: onToggle,
            child: _Hoverable(
              onTap: onToggle,
              child: SizedBox(
                width: height,
                height: height,
                child: Center(child: _Chevron(open: open)),
              ),
            ),
          ),
        ],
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
        label: 'Masuk sebagai ${u.displayName}, ${accountHandle(u.email)}',
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.all(S.s2),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: C.border)),
          ),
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
        meta: 'Jadwal dari semua workspace',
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
        title: 'Pengaturan',
        meta: 'Profil, tampilan, dan notifikasi',
        path: '/akun',
      ),
      if (d != null) ...[
        for (final w in d.workspaces)
          (
            icon: Icons.folder_outlined,
            title: w.name,
            meta:
                'Workspace, ${w.completedTasks} dari ${w.totalTasks} tugas selesai',
            path: '/w/${w.id}',
          ),
        for (final t in d.myTasks)
          (
            icon: Icons.check_circle_outline,
            title: t.title,
            meta: '${t.status.label} di ${t.workspaceName}',
            path: '/w/${t.workspaceId}/tugas?t=${t.id}',
          ),
        for (final s in d.schedules)
          (
            icon: Icons.event_outlined,
            title: s.title,
            meta:
                '${dayMonth(s.startsAt)} pukul ${hhmm(s.startsAt)} di ${s.workspaceName}',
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
