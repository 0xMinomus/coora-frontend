import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../core/realtime.dart';
import '../../shared/blocks.dart';
import '../../shared/ui.dart';
import '../home/home_page.dart';
import '../files/file_widgets.dart';
import 'dialogs.dart';
import 'workspace_frame.dart';
import 'workspace_header.dart';

class _Data {
  _Data(
    this.w,
    this.members,
    this.tasks,
    this.schedules,
    this.files,
    this.blockers,
    this.google,
    this.progress,
  );
  final Workspace w;
  final List<Member> members;
  final List<Task> tasks;
  final List<Schedule> schedules;
  final List<GoogleFile> files;
  final List<Checkin> blockers;
  final bool google;

  /// Check-in terbaru untuk tugas yang tampil di rail.
  final Map<String, int?> progress;
}

/// F-12: ringkasan workspace.
class OverviewPage extends StatefulWidget {
  const OverviewPage({super.key, required this.id});
  final String id;

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage>
    with WidgetsBindingObserver {
  bool _google = false;
  VoidCallback? _reload;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_google && mounted) {
      pageCache.remove('overview-v2-${widget.id}');
      _reload?.call();
    }
  }

  Future<_Data> _load(CooraApi api) async {
    final id = widget.id;
    final w = await api.workspace(id);
    final r = await Future.wait<Object>([
      api.members(id),
      api.tasks(id),
      api.schedules(id),
      api.blockers(id),
    ]);
    // File dan status Google opsional: kegagalannya tidak boleh menjatuhkan halaman.
    var files = <GoogleFile>[];
    var google = false;
    try {
      files = (await api.googleFiles(id))
          .where((f) => !isHiddenFileType(f.type))
          .toList();
    } on ApiError {
      // Tetap lanjut agar ringkasan workspace tidak gagal dimuat.
    }
    try {
      google = await api.googleConnected();
    } on ApiError {
      // Status koneksi Google opsional.
    }
    _google = google;
    final tasks = r[1] as List<Task>;
    cacheWorkspaceTasks(id, tasks);
    final progress = await fetchTaskProgressBatch(
      workspaceId: id,
      tasks: _openSorted(tasks).take(6).toList(),
      fetchCheckins: api.checkins,
    );
    return _Data(
      w,
      r[0] as List<Member>,
      tasks,
      r[2] as List<Schedule>,
      files,
      (r[3] as List<Checkin>).where((c) => c.isOpenBlocker).toList(),
      google,
      progress,
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final api = AppScope.of(context).session.api;
    return Loader<_Data>(
      cacheKey: 'overview-v2-$id',
      skeleton: WorkspaceLoading(id: id),
      load: () async {
        final d = await _load(api);
        pageCache['frame-$id'] = (d.w, d.members);
        return d;
      },
      builder: (context, d, reload) {
        _reload = reload;
        _google = d.google;
        final scope = AppScope.of(context);
        return ListenableBuilder(
          listenable: Listenable.merge([scope.onlinePresence, scope.session]),
          builder: (context, _) {
            final wide = MediaQuery.sizeOf(context).width >= 1180;
            final me = scope.session.user?.id;
            final myAvatar = scope.session.user?.avatarUrl ?? '';
            final names = {for (final m in d.members) m.userId: m.displayName};
            final avatars = {
              for (final m in d.members) m.userId: m.avatarUrl,
              if (me != null && myAvatar.isNotEmpty) me: myAvatar,
            };
            final open = _openSorted(d.tasks);
            final blocked = {for (final b in d.blockers) b.taskId};

            final main = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _WeekRoadmap(
                  id: id,
                  schedules: d.schedules,
                  tasks: open,
                  names: names,
                ),
                const SizedBox(height: S.s4),
                _FilesCard(id: id, files: d.files),
              ],
            );

            final side = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Workload(
                  workspaceId: id,
                  members: d.members,
                  tasks: d.tasks,
                  avatars: avatars,
                ),
                const SizedBox(height: S.s4),
                SectionCard(
                  title: tr('Butuh perhatian', 'Needs attention'),
                  count: d.blockers.isEmpty ? null : d.blockers.length,
                  alert: true,
                  child: d.blockers.isEmpty
                      ? EmptyNote(
                          icon: Icons.check,
                          tone: Tone.success,
                          title: tr('Belum ada masalah', 'No problems yet'),
                          body: tr(
                            'Masalah dari progress anggota muncul di sini.',
                            'Problems reported by members appear here.',
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: withDividers(
                            d.blockers
                                .take(4)
                                .map(
                                  (b) => ListRow(
                                    label: tr(
                                      '${b.authorName}: ${b.blockerText}. ${b.taskTitle}. Bantu',
                                      '${b.authorName}: ${b.blockerText}. ${b.taskTitle}. Help',
                                    ),
                                    onTap: () => context.go(
                                      '/w/$id/tasks?t=${b.taskId}',
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Avatar(
                                          b.authorName,
                                          size: 28,
                                          url: avatars[b.authorId],
                                          online: scope.onlinePresence.isOnline(
                                            id,
                                            b.authorId,
                                          ),
                                        ),
                                        const SizedBox(width: S.s3),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                b.blockerText,
                                                style: T.bodyStrong,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              Text(
                                                tr(
                                                  '${b.authorName} di ${b.taskTitle}, ${relativeTime(b.createdAt)}',
                                                  '${b.authorName} on ${b.taskTitle}, ${relativeTime(b.createdAt)}',
                                                ),
                                                style: T.small,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                          ),
                        ),
                ),
              ],
            );

            return _OverviewRealtime(
              workspaceId: id,
              onEvent: reload,
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: pagePadding(context),
                    sliver: SliverList.list(
                      children: [
                        RepaintBoundary(
                          child: WorkspaceHeader(w: d.w, members: d.members),
                        ),
                        const SizedBox(height: S.s5),
                        if (!d.google) ...[
                          RepaintBoundary(
                            child: Reveal(
                              child: _GoogleBanner(
                                fileCount: d.files.length,
                                reload: reload,
                              ),
                            ),
                          ),
                          const SizedBox(height: S.s4),
                        ],
                        RepaintBoundary(
                          child: Reveal(
                            child: _TaskRail(
                              id: id,
                              open: open,
                              total: d.tasks.length,
                              names: names,
                              avatars: avatars,
                              progress: d.progress,
                              blocked: blocked,
                            ),
                          ),
                        ),
                        const SizedBox(height: S.s4),
                        RepaintBoundary(
                          child: Reveal(
                            order: 1,
                            child: wide
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(flex: 17, child: main),
                                      const SizedBox(width: S.s4),
                                      Expanded(flex: 10, child: side),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      main,
                                      const SizedBox(height: S.s4),
                                      side,
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _OverviewRealtime extends StatefulWidget {
  const _OverviewRealtime({
    required this.workspaceId,
    required this.onEvent,
    required this.child,
  });

  final String workspaceId;
  final VoidCallback onEvent;
  final Widget child;

  @override
  State<_OverviewRealtime> createState() => _OverviewRealtimeState();
}

class _OverviewRealtimeState extends State<_OverviewRealtime> {
  StreamSubscription<RealtimeEvent>? _sub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sub = AppScope.of(context).realtime.watch(widget.workspaceId).listen((
        e,
      ) {
        if (e.type.startsWith('task.') ||
            e.type.startsWith('schedule.') ||
            e.type.startsWith('google.') ||
            e.type == RealtimeEvent.reconnected) {
          widget.onEvent();
        }
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

List<Task> _openSorted(List<Task> tasks) =>
    tasks.where((t) => t.status != TaskStatus.completed).toList()..sort(
      (a, b) =>
          (a.dueAt ?? DateTime(9999)).compareTo(b.dueAt ?? DateTime(9999)),
    );

/// Tugas terdekat sebagai kartu berwarna. Warna menandai pemilik tugas.
class _TaskRail extends StatelessWidget {
  const _TaskRail({
    required this.id,
    required this.open,
    required this.total,
    required this.names,
    required this.avatars,
    required this.progress,
    required this.blocked,
  });
  final String id;
  final List<Task> open;
  final int total;
  final Map<String, String> names, avatars;
  final Map<String, int?> progress;
  final Set<String> blocked;

  Widget _tile(BuildContext context, Task t) => _TaskTile(
    task: t,
    owner: names[t.assigneeId],
    ownerAvatar: avatars[t.assigneeId],
    progress: progress[t.id],
    blocked: blocked.contains(t.id),
    onTap: () => context.go('/w/$id/tasks?t=${t.id}'),
  );

  @override
  Widget build(BuildContext context) => SectionCard(
    title: tr('Tugas berjalan', 'Active tasks'),
    count: open.length,
    action: TextLink(
      tr('Buka papan tugas', 'Open task board'),
      onTap: () => context.go('/w/$id/tasks'),
    ),
    child: open.isEmpty
        ? EmptyNote(
            icon: Icons.check,
            tone: total == 0 ? Tone.neutral : Tone.success,
            title: total == 0
                ? tr(
                    'Belum ada tugas di workspace ini',
                    'No tasks in this workspace yet',
                  )
                : tr('Semua tugas sudah selesai', 'All tasks completed'),
            body: total == 0
                ? tr(
                    'Buat tugas pertama dari papan tugas supaya pembagian kerja jelas.',
                    'Create your first task on the board so responsibilities are clear.',
                  )
                : tr(
                    'Buat tugas baru kalau ada langkah berikutnya.',
                    'Create a new task for the next step.',
                  ),
            action: Btn(
              tr('Buat tugas', 'Create task'),
              icon: Icons.add,
              onPressed: () => context.go('/w/$id/tasks'),
            ),
          )
        : LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth < 560) {
                return SizedBox(
                  height: 200,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(S.s3),
                    itemCount: open.length.clamp(0, 6),
                    separatorBuilder: (_, _) => const SizedBox(width: S.s2),
                    itemBuilder: (context, i) =>
                        SizedBox(width: 256, child: _tile(context, open[i])),
                  ),
                );
              }
              final slots = box.maxWidth >= 1040 ? 4 : 3;
              final shown = open.take(slots).toList();
              return Padding(
                padding: const EdgeInsets.all(S.s3),
                child: SizedBox(
                  height: 176,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < slots; i++) ...[
                        if (i > 0) const SizedBox(width: S.s3),
                        Expanded(
                          child: i < shown.length
                              ? _tile(context, shown[i])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
  );
}

class _TaskTile extends StatefulWidget {
  const _TaskTile({
    required this.task,
    required this.owner,
    this.ownerAvatar,
    required this.progress,
    required this.blocked,
    required this.onTap,
  });
  final Task task;
  final String? owner, ownerAvatar;
  final int? progress;
  final bool blocked;
  final VoidCallback onTap;

  @override
  State<_TaskTile> createState() => _TaskTileState();
}

class _TaskTileState extends State<_TaskTile> {
  bool _hover = false, _focus = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final owner = widget.owner;
    // Warna pemilik tetap jadi penanda (siapa pegang apa), tapi sebagai tint
    // lembut: empat blok jenuh berdampingan terlalu ramai untuk ringkasan.
    final pal = owner == null ? null : tintFor(owner);
    final bg = pal?.bg ?? C.subtle;
    final ink = pal?.title ?? C.text;
    final bar = pal?.border ?? C.borderStrong;
    final (due, tone) = dueChip(t.dueAt);
    final pct = widget.progress ?? 0;
    final soft = T.small.copyWith(color: ink.withValues(alpha: .78));
    return HoverLift(
      lifted: _hover,
      child: Semantics(
        button: true,
        label:
            '${t.title}. ${owner ?? tr('Belum ada pemilik', 'Unassigned')}. ${t.status.label}. $due. ${widget.progress == null ? tr('Belum ada progress', 'No progress yet') : tr('Progres $pct persen', '$pct percent progress')}.${widget.blocked ? tr(' Ada masalah.', ' Has problem.') : ''}',
        excludeSemantics: true,
        onTap: widget.onTap,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowHoverHighlight: (v) => setState(() => _hover = v),
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onTap();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(S.rMd + 2),
                boxShadow: _focus
                    ? [
                        BoxShadow(color: C.surface, spreadRadius: 2),
                        BoxShadow(color: C.text, spreadRadius: 4),
                      ]
                    : (_hover ? E.raised : const <BoxShadow>[]),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: S.s1,
                          runSpacing: 4,
                          children: [
                            _TilePill(t.status.label, ink: ink),
                            if (widget.blocked)
                              _TilePill(
                                tr('Masalah', 'Problem'),
                                icon: Icons.flag_outlined,
                                ink: C.danger,
                              ),
                          ],
                        ),
                      ),
                      if (due.isNotEmpty) ...[
                        const SizedBox(width: S.s2),
                        Text(
                          due,
                          style: tone == Tone.danger
                              ? T.smallStrong.copyWith(color: C.danger)
                              : soft,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: S.s3),
                  Expanded(
                    child: Text(
                      t.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.section.copyWith(
                        color: ink,
                        fontSize: 17,
                        height: 1.25,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      if (owner != null) ...[
                        // Cincin permukaan: avatar inisial memakai tint yang
                        // sama dengan kartu, tanpa cincin lingkarannya hilang.
                        Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: C.surface,
                            shape: BoxShape.circle,
                          ),
                          child: Avatar(
                            owner,
                            size: 22,
                            url: widget.ownerAvatar,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          owner ?? tr('Belum ada pemilik', 'Unassigned'),
                          style: soft,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        widget.progress == null
                            ? tr('Belum ada progress', 'No progress')
                            : '$pct%',
                        style: T.smallStrong.copyWith(color: ink),
                      ),
                    ],
                  ),
                  const SizedBox(height: S.s2),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: SizedBox(
                      height: 4,
                      child: ColoredBox(
                        color: ink.withValues(alpha: .14),
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: pct.clamp(0, 100) / 100,
                          child: ColoredBox(color: bar),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TilePill extends StatelessWidget {
  const _TilePill(this.label, {this.icon, required this.ink});
  final String label;
  final IconData? icon;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: ink.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 12, color: ink),
          const SizedBox(width: 3),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: T.smallStrong.copyWith(color: ink, fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

/// Jadwal dan deadline minggu ini pada satu sumbu hari, dengan garis waktu sekarang.
class _WeekRoadmap extends StatelessWidget {
  const _WeekRoadmap({
    required this.id,
    required this.schedules,
    required this.tasks,
    required this.names,
  });
  final String id;
  final List<Schedule> schedules;
  final List<Task> tasks;
  final Map<String, String> names;

  static const _daysId = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
  static const _daysEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _rowHeight = 40.0;

  @override
  Widget build(BuildContext context) {
    final days = L10n.isEn ? _daysEn : _daysId;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    int? column(DateTime d) {
      final n = DateTime(d.year, d.month, d.day).difference(monday).inDays;
      return n >= 0 && n < 7 ? n : null;
    }

    final items =
        <
            ({
              int col,
              String title,
              String meta,
              Color bg,
              Color fg,
              String path,
              DateTime at,
            })
          >[
            for (final s in schedules)
              if (column(s.startsAt) case final c?)
                (
                  col: c,
                  title: s.title,
                  meta: hhmm(s.startsAt),
                  bg: ScheduleColors.of(s.color).meta,
                  fg: Colors.white,
                  path: '/w/$id/calendar',
                  at: s.startsAt,
                ),
            for (final t in tasks)
              if (t.dueAt != null)
                if (column(t.dueAt!) case final c?)
                  (
                    col: c,
                    title: t.title,
                    meta: 'Deadline',
                    bg: names[t.assigneeId] == null
                        ? C.selected
                        : tintFor(names[t.assigneeId]!).bg,
                    fg: names[t.assigneeId] == null
                        ? C.text
                        : tintFor(names[t.assigneeId]!).title,
                    path: '/w/$id/tasks?t=${t.id}',
                    at: t.dueAt!,
                  ),
          ]
          ..sort((a, b) => a.at.compareTo(b.at));

    final action = TextLink(
      tr('Buka kalender', 'Open calendar'),
      onTap: () => context.go('/w/$id/calendar'),
    );

    if (isCompact(context)) {
      final upcoming = schedules.where((s) => s.endsAt.isAfter(now)).take(3);
      return SectionCard(
        title: tr('Minggu ini', 'This week'),
        action: action,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(S.s3, S.s3, S.s3, S.s2),
              child: WeekStrip(
                markedDays: [
                  for (final s in schedules) s.startsAt,
                  for (final t in tasks)
                    if (t.dueAt != null) t.dueAt!,
                ],
              ),
            ),
            const Divider(height: 1),
            if (upcoming.isEmpty)
              EmptyNote(
                icon: Icons.event_outlined,
                title: tr('Belum ada jadwal mendatang', 'No upcoming events'),
                body: tr(
                  'Atur rapat kelompok dari kalender.',
                  'Schedule group meetings from the calendar.',
                ),
              ),
            ...withDividers(upcoming.map(ScheduleRow.new)),
          ],
        ),
      );
    }

    final lanes = List<int>.filled(7, 0);
    final placed = [
      for (final item in items) (item: item, lane: lanes[item.col]++),
    ];
    final rows = lanes.reduce((a, b) => a > b ? a : b).clamp(3, 8);
    final bodyHeight = rows * _rowHeight + S.s2;
    final todayCol = today.weekday - 1;
    final dayFraction = (now.hour + now.minute / 60) / 24;

    return SectionCard(
      title: tr('Linimasa minggu ini', 'This week\'s timeline'),
      action: action,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth / 7;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 56,
                child: Row(
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '${DateTime(monday.year, monday.month, monday.day + i).day}',
                              style: T.bodyStrong.copyWith(
                                height: 1.1,
                                color: i == todayCol ? C.primaryText : C.text,
                              ),
                            ),
                            Text(
                              days[i],
                              style: T.small.copyWith(
                                fontSize: 12,
                                color: i == todayCol
                                    ? C.accentText
                                    : C.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              SizedBox(
                height: bodyHeight,
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned(
                      left: todayCol * w,
                      width: w,
                      top: 0,
                      bottom: 0,
                      child: ColoredBox(color: C.accentSubtle),
                    ),
                    for (var i = 1; i < 7; i++)
                      Positioned(
                        left: i * w,
                        top: 0,
                        bottom: 0,
                        child: Container(width: 1, color: C.subtle),
                      ),
                    for (final p in placed)
                      if (p.lane < rows)
                        Positioned(
                          left: p.item.col * w + 3,
                          width: w - 6,
                          top: S.s1 + p.lane * _rowHeight,
                          height: _rowHeight - 4,
                          child: Semantics(
                            button: true,
                            label: '${p.item.title}, ${p.item.meta}',
                            excludeSemantics: true,
                            child: Tooltip(
                              message: p.item.title,
                              child: Material(
                                color: p.item.bg,
                                borderRadius: BorderRadius.circular(S.rSm),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => context.go(p.item.path),
                                  hoverColor: Colors.white.withValues(
                                    alpha: .14,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.item.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: T.smallStrong.copyWith(
                                            fontSize: 12,
                                            height: 1.2,
                                            color: p.item.fg,
                                          ),
                                        ),
                                        Text(
                                          p.item.meta,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: T.small.copyWith(
                                            fontSize: 11,
                                            height: 1.2,
                                            color: p.item.fg,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    Positioned(
                      left: (todayCol + dayFraction) * w - 1,
                      top: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: Container(width: 2, color: C.danger),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Progres kelompok dan siapa memegang apa, tanpa perlu bertanya di grup chat.
class _Workload extends StatefulWidget {
  const _Workload({
    required this.workspaceId,
    required this.members,
    required this.tasks,
    this.avatars = const {},
  });
  final String workspaceId;
  final List<Member> members;
  final List<Task> tasks;
  final Map<String, String> avatars;

  @override
  State<_Workload> createState() => _WorkloadState();
}

class _WorkloadState extends State<_Workload> {
  // Grup bisa berisi puluhan anggota: tampilkan sebagian dulu, sisanya
  // lewat "Tampilkan lebih banyak" supaya kartu tidak memanjang tanpa batas.
  static const _initial = 8;
  static const _step = 10;
  int _shown = _initial;

  @override
  Widget build(BuildContext context) {
    final workspaceId = widget.workspaceId;
    final members = widget.members;
    final tasks = widget.tasks;
    final avatars = widget.avatars;
    final onlinePresence = AppScope.of(context).onlinePresence;
    final done = tasks.where((t) => t.status == TaskStatus.completed).length;
    final doing = tasks.where((t) => t.status == TaskStatus.inProgress).length;
    final late = tasks
        .where(
          (t) =>
              t.status != TaskStatus.completed &&
              t.dueAt != null &&
              daysFromToday(t.dueAt!) < 0,
        )
        .length;
    final pct = tasks.isEmpty ? 0 : (done * 100 / tasks.length).round();
    final rows = [
      for (final m in members)
        (
          userId: m.userId,
          name: m.displayName,
          avatarUrl: avatars[m.userId] ?? m.avatarUrl,
          active: tasks
              .where(
                (t) =>
                    t.assigneeId == m.userId &&
                    t.status != TaskStatus.completed,
              )
              .length,
          done: tasks
              .where(
                (t) =>
                    t.assigneeId == m.userId &&
                    t.status == TaskStatus.completed,
              )
              .length,
        ),
    ]..sort((a, b) {
        // Yang sedang memegang tugas di atas, lalu yang sudah menyelesaikan.
        final byActive = b.active - a.active;
        return byActive != 0 ? byActive : b.done - a.done;
      });
    final visible = rows.take(_shown).toList();
    final hidden = rows.length - visible.length;
    final next = hidden < _step ? hidden : _step;
    final unassigned = tasks
        .where((t) => t.assigneeId == null && t.status != TaskStatus.completed)
        .length;
    final most = rows.fold<int>(
      1,
      (m, r) => r.active + r.done > m ? r.active + r.done : m,
    );
    return SectionCard(
      title: tr('Progres kelompok', 'Group progress'),
      action: late > 0
          ? Chip2(tr('$late terlambat', '$late overdue'), tone: Tone.danger)
          : null,
      child: Padding(
        padding: const EdgeInsets.all(S.s4 + 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$pct%', style: T.display.copyWith(fontSize: 34)),
                const SizedBox(width: S.s2),
                Text(
                  tr(
                    '$done dari ${tasks.length} selesai',
                    '$done of ${tasks.length} done',
                  ),
                  style: T.small,
                ),
              ],
            ),
            const SizedBox(height: S.s3),
            StatusSplit(
              done: done,
              doing: doing,
              todo: tasks.length - done - doing,
            ),
            const SizedBox(height: S.s3),
            const Divider(height: 1),
            const SizedBox(height: S.s2),
            for (final r in visible)
              Semantics(
                label: tr(
                  '${r.name}, ${r.active} aktif, ${r.done} selesai',
                  '${r.name}, ${r.active} active, ${r.done} done',
                ),
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Avatar(
                        r.name,
                        size: 26,
                        url: r.avatarUrl,
                        online: onlinePresence.isOnline(workspaceId, r.userId),
                      ),
                      const SizedBox(width: S.s2),
                      SizedBox(
                        width: 56,
                        child: Text(
                          r.name,
                          style: T.smallStrong,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Expanded(
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: (r.active + r.done) == 0
                              ? 1
                              : (r.active + r.done) / most,
                          child: _LoadBar(active: r.active, done: r.done),
                        ),
                      ),
                      const SizedBox(width: S.s2),
                      SizedBox(
                        width: 48,
                        child: Text(
                          tr('${r.active} aktif', '${r.active} active'),
                          style: T.small.copyWith(fontSize: 12),
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (rows.length > _initial) ...[
              const SizedBox(height: S.s2),
              Btn(
                hidden > 0
                    ? tr(
                        'Tampilkan $next lagi ($hidden tersisa)',
                        'Show $next more ($hidden left)',
                      )
                    : tr('Tampilkan lebih sedikit', 'Show less'),
                kind: BtnKind.ghost,
                icon: hidden > 0 ? Icons.expand_more : Icons.expand_less,
                expand: true,
                onPressed: () => setState(
                  () => _shown = hidden > 0 ? _shown + _step : _initial,
                ),
              ),
            ],
            if (unassigned > 0) ...[
              const SizedBox(height: S.s1),
              Text(
                tr(
                  '$unassigned tugas belum punya pemilik',
                  enCount(unassigned, 'unassigned task'),
                ),
                style: T.smallStrong.copyWith(color: C.warning),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LoadBar extends StatelessWidget {
  const _LoadBar({required this.active, required this.done});
  final int active, done;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: SizedBox(
      height: 6,
      child: active + done == 0
          ? ColoredBox(color: C.selected)
          : Row(
              children: [
                if (done > 0)
                  Expanded(
                    flex: done,
                    child: ColoredBox(
                      color: C.success,
                      child: const SizedBox.expand(),
                    ),
                  ),
                if (done > 0 && active > 0) const SizedBox(width: 2),
                if (active > 0)
                  Expanded(
                    flex: active,
                    child: ColoredBox(
                      color: C.primary,
                      child: const SizedBox.expand(),
                    ),
                  ),
              ],
            ),
    ),
  );
}

class _GoogleBanner extends StatelessWidget {
  const _GoogleBanner({required this.fileCount, required this.reload});
  final int fileCount;
  final VoidCallback reload;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(
            'Hubungkan Google Drive untuk buat file baru',
            'Connect Google Drive to create new files',
          ),
          style: T.bodyStrong,
        ),
        Text(
          fileCount > 0
              ? tr(
                  '$fileCount file kelompok terdaftar. File yang sudah dibagikan bisa langsung dibuka di Coora. Hubungkan Google agar kamu bisa membuat Docs, Sheets, dan Slides baru langsung dari workspace.',
                  'This workspace has ${enCount(fileCount, 'group file')}. Shared group files open right here in Coora. Connect Google so you can create new Docs, Sheets, and Slides directly from this workspace.',
                )
              : tr(
                  'File yang sudah dibagikan bisa langsung dibuka di Coora. Hubungkan Google agar kamu bisa membuat Docs, Sheets, dan Slides baru langsung dari workspace.',
                  'Shared group files open right here in Coora. Connect Google so you can create new Docs, Sheets, and Slides directly from this workspace.',
                ),
          style: T.small,
        ),
      ],
    );
    final btn = Btn(
      tr('Hubungkan Google', 'Connect Google'),
      onPressed: () async {
        await connectGoogle(context);
        reload();
      },
    );
    return Panel(
      color: C.warningBg,
      padding: S.s4,
      child: isCompact(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                text,
                const SizedBox(height: S.s3),
                btn,
              ],
            )
          : Row(
              children: [
                Icon(Icons.insert_drive_file_outlined, color: C.warning),
                const SizedBox(width: S.s3),
                Expanded(child: text),
                const SizedBox(width: S.s3),
                btn,
              ],
            ),
    );
  }
}

class _FilesCard extends StatelessWidget {
  const _FilesCard({required this.id, required this.files});
  final String id;
  final List<GoogleFile> files;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    return SectionCard(
      title: tr('File kelompok', 'Group files'),
      count: files.isEmpty ? null : files.length,
      action: TextLink(
        tr('Kelola file', 'Manage files'),
        onTap: () => context.go('/w/$id/files'),
      ),
      child: files.isEmpty
          ? EmptyNote(
              icon: Icons.insert_drive_file_outlined,
              title: tr('Belum ada file Google', 'No Google files yet'),
              body: tr(
                'Tautkan Docs, Sheets, atau Slides yang dipakai kelompok.',
                'Link Docs, Sheets, or Slides used by your group.',
              ),
              action: Btn(
                tr('Tambah file', 'Add file'),
                icon: Icons.add,
                onPressed: () => context.go('/w/$id/files'),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: withDividers(
                files
                    .take(4)
                    .map(
                      (f) => InkWell(
                        onTap: () => context.go('/w/$id/files'),
                        hoverColor: C.canvas,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: S.s4 + 4,
                            vertical: S.s2,
                          ),
                          child: Row(
                            children: [
                              GoogleFileLogo(type: f.type, size: 24),
                              const SizedBox(width: S.s3),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      f.title,
                                      style: T.bodyStrong,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(f.typeLabel, style: T.small),
                                  ],
                                ),
                              ),
                              if (!f.sharedAnyone) ...[
                                Tooltip(
                                  message: tr(
                                    'File ini mungkin belum dibagikan ke semua orang. Pastikan izin akses di Google Drive jika gagal dibuka.',
                                    'This file may not be shared with anyone with the link. Check Google Drive sharing permissions if it does not open.',
                                  ),
                                  child: Chip2(
                                    tr('Cek akses Drive', 'Check Drive access'),
                                  ),
                                ),
                                const SizedBox(width: S.s2),
                              ],
                              if (f.webViewUrl.isNotEmpty)
                                compact
                                    ? IconBtn(
                                        Icons.open_in_new,
                                        label: tr(
                                          'Buka di Google',
                                          'Open in Google',
                                        ),
                                        onTap: () =>
                                            openExternalTab(f.webViewUrl),
                                      )
                                    : TextLink(
                                        tr(
                                          'Buka di Google',
                                          'Open in Google',
                                        ),
                                        onTap: () =>
                                            openExternalTab(f.webViewUrl),
                                      ),
                            ],
                          ),
                        ),
                      ),
                    ),
              ),
            ),
    );
  }
}
