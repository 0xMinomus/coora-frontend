import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../shared/blocks.dart';
import '../../shared/ui.dart';
import '../home/home_page.dart';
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
class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key, required this.id});
  final String id;

  Future<_Data> _load(CooraApi api) async {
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
      files = await api.googleFiles(id);
      google = await api.googleConnected();
    } on ApiError {
      // Kartu file menampilkan keadaan belum terhubung.
    }
    final tasks = r[1] as List<Task>;
    final progress = <String, int?>{};
    await Future.wait(
      _openSorted(tasks).take(6).map((t) async {
        try {
          final list = await api.checkins(id, t.id);
          progress[t.id] = list.isEmpty
              ? null
              : list
                    .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b)
                    .progress;
        } on ApiError {
          // Rail tetap tampil tanpa angka progres.
        }
      }),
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
        final wide = MediaQuery.sizeOf(context).width >= 1180;
        final names = {for (final m in d.members) m.userId: m.displayName};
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
            _FilesCard(
              id: id,
              files: d.files,
              google: d.google,
              reload: reload,
            ),
          ],
        );

        final side = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Workload(members: d.members, tasks: d.tasks),
            const SizedBox(height: S.s4),
            SectionCard(
              title: 'Butuh perhatian',
              count: d.blockers.isEmpty ? null : d.blockers.length,
              alert: true,
              child: d.blockers.isEmpty
                  ? const EmptyNote(
                      icon: Icons.check,
                      tone: Tone.success,
                      title: 'Belum ada hambatan',
                      body: 'Hambatan dari check-in anggota muncul di sini.',
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: withDividers(
                        d.blockers
                            .take(4)
                            .map(
                              (b) => ListRow(
                                label:
                                    '${b.authorName}: ${b.blockerText}. ${b.taskTitle}. Bantu',
                                onTap: () =>
                                    context.go('/w/$id/tugas?t=${b.taskId}'),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Avatar(b.authorName, size: 28),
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
                                            '${b.authorName} di ${b.taskTitle}, ${relativeTime(b.createdAt)}',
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

        return SingleChildScrollView(
          padding: pagePadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WorkspaceHeader(w: d.w, members: d.members),
              const SizedBox(height: S.s5),
              if (!d.google) ...[
                Reveal(
                  child: _GoogleBanner(
                    fileCount: d.files.length,
                    reload: reload,
                  ),
                ),
                const SizedBox(height: S.s4),
              ],
              Reveal(
                child: _TaskRail(
                  id: id,
                  open: open,
                  total: d.tasks.length,
                  names: names,
                  progress: d.progress,
                  blocked: blocked,
                ),
              ),
              const SizedBox(height: S.s4),
              Reveal(
                order: 1,
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 17, child: main),
                          const SizedBox(width: S.s4),
                          Expanded(flex: 10, child: side),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          main,
                          const SizedBox(height: S.s4),
                          side,
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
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
    required this.progress,
    required this.blocked,
  });
  final String id;
  final List<Task> open;
  final int total;
  final Map<String, String> names;
  final Map<String, int?> progress;
  final Set<String> blocked;

  Widget _tile(BuildContext context, Task t) => _TaskTile(
    task: t,
    owner: names[t.assigneeId],
    progress: progress[t.id],
    blocked: blocked.contains(t.id),
    onTap: () => context.go('/w/$id/tugas?t=${t.id}'),
  );

  @override
  Widget build(BuildContext context) => SectionCard(
    title: 'Tugas berjalan',
    count: open.length,
    action: TextLink(
      'Buka papan tugas',
      onTap: () => context.go('/w/$id/tugas'),
    ),
    child: open.isEmpty
        ? EmptyNote(
            icon: Icons.check,
            tone: total == 0 ? Tone.neutral : Tone.success,
            title: total == 0
                ? 'Belum ada tugas di workspace ini'
                : 'Semua tugas sudah selesai',
            body: total == 0
                ? 'Buat tugas pertama dari papan tugas supaya pembagian kerja jelas.'
                : 'Buat tugas baru kalau ada langkah berikutnya.',
            action: Btn(
              'Buat tugas',
              onPressed: () => context.go('/w/$id/tugas'),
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
    required this.progress,
    required this.blocked,
    required this.onTap,
  });
  final Task task;
  final String? owner;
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
    final bg = owner == null ? const Color(0xFF3B4254) : tintFor(owner).meta;
    final (due, tone) = dueChip(t.dueAt);
    final pct = widget.progress ?? 0;
    final soft = T.small.copyWith(color: Colors.white.withValues(alpha: .9));
    return HoverLift(
      lifted: _hover,
      child: Semantics(
        button: true,
        label:
            '${t.title}. ${owner ?? 'Belum ada pemilik'}. ${t.status.label}. $due. ${widget.progress == null ? 'Belum ada check-in' : 'Progres $pct persen'}.${widget.blocked ? ' Ada hambatan.' : ''}',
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
                    ? const [
                        BoxShadow(color: C.surface, spreadRadius: 2),
                        BoxShadow(color: C.text, spreadRadius: 4),
                      ]
                    : (_hover ? E.raised : const <BoxShadow>[]),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _TilePill(t.status.label),
                      if (widget.blocked) ...[
                        const SizedBox(width: S.s1),
                        const _TilePill('Hambatan', icon: Icons.flag_outlined),
                      ],
                      const Spacer(),
                      Text(
                        due,
                        style: tone == Tone.danger
                            ? T.smallStrong.copyWith(color: Colors.white)
                            : soft,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                  const SizedBox(height: S.s3),
                  Expanded(
                    child: Text(
                      t.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.section.copyWith(
                        color: Colors.white,
                        fontSize: 17,
                        height: 1.25,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      if (owner != null) ...[
                        Avatar(owner, size: 24),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          owner ?? 'Belum ada pemilik',
                          style: soft,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        widget.progress == null ? 'Belum check-in' : '$pct%',
                        style: T.smallStrong.copyWith(color: Colors.white),
                      ),
                    ],
                  ),
                  const SizedBox(height: S.s2),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: SizedBox(
                      height: 4,
                      child: ColoredBox(
                        color: Colors.white.withValues(alpha: .28),
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: pct.clamp(0, 100) / 100,
                          child: const ColoredBox(color: Colors.white),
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
  const _TilePill(this.label, {this.icon});
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .18),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 12, color: Colors.white),
          const SizedBox(width: 3),
        ],
        Text(
          label,
          style: T.smallStrong.copyWith(color: Colors.white, fontSize: 12),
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

  static const _days = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
  static const _rowHeight = 40.0;

  @override
  Widget build(BuildContext context) {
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
                  path: '/w/$id/kalender',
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
                    path: '/w/$id/tugas?t=${t.id}',
                    at: t.dueAt!,
                  ),
          ]
          ..sort((a, b) => a.at.compareTo(b.at));

    final action = TextLink(
      'Buka kalender',
      onTap: () => context.go('/w/$id/kalender'),
    );

    if (isCompact(context)) {
      final upcoming = schedules.where((s) => s.endsAt.isAfter(now)).take(3);
      return SectionCard(
        title: 'Minggu ini',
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
              const EmptyNote(
                icon: Icons.event_outlined,
                title: 'Belum ada jadwal mendatang',
                body: 'Atur rapat kelompok dari kalender.',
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
      title: 'Linimasa minggu ini',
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
                                color: i == todayCol ? C.primary : C.text,
                              ),
                            ),
                            Text(
                              _days[i],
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
                      child: const ColoredBox(color: C.accentSubtle),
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
class _Workload extends StatelessWidget {
  const _Workload({required this.members, required this.tasks});
  final List<Member> members;
  final List<Task> tasks;

  @override
  Widget build(BuildContext context) {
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
          name: m.displayName,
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
    ]..sort((a, b) => b.active - a.active);
    final unassigned = tasks
        .where((t) => t.assigneeId == null && t.status != TaskStatus.completed)
        .length;
    final most = rows.fold<int>(
      1,
      (m, r) => r.active + r.done > m ? r.active + r.done : m,
    );
    return SectionCard(
      title: 'Progres kelompok',
      action: late > 0 ? Chip2('$late terlambat', tone: Tone.danger) : null,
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
                Text('$done dari ${tasks.length} selesai', style: T.small),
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
            for (final r in rows)
              Semantics(
                label: '${r.name}, ${r.active} aktif, ${r.done} selesai',
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Avatar(r.name, size: 26),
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
                          '${r.active} aktif',
                          style: T.small.copyWith(fontSize: 12),
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (unassigned > 0) ...[
              const SizedBox(height: S.s1),
              Text(
                '$unassigned tugas belum punya pemilik',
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
          ? const ColoredBox(color: C.selected)
          : Row(
              children: [
                if (done > 0)
                  Expanded(
                    flex: done,
                    child: const ColoredBox(
                      color: C.success,
                      child: SizedBox.expand(),
                    ),
                  ),
                if (done > 0 && active > 0) const SizedBox(width: 2),
                if (active > 0)
                  Expanded(
                    flex: active,
                    child: const ColoredBox(
                      color: C.primary,
                      child: SizedBox.expand(),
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
          fileCount > 0
              ? 'File kelompok butuh akses'
              : 'Hubungkan Google untuk file kelompok',
          style: T.bodyStrong,
        ),
        Text(
          fileCount > 0
              ? 'Hubungkan akun Google untuk membuka $fileCount file kelompok. Tugas tetap bisa dipakai.'
              : 'Docs, Sheets, dan Slides kelompok bisa dibuka dari sini. Tugas tetap bisa dipakai tanpa ini.',
          style: T.small,
        ),
      ],
    );
    final btn = Btn(
      'Hubungkan Google',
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
                const Icon(Icons.insert_drive_file_outlined, color: C.warning),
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
  const _FilesCard({
    required this.id,
    required this.files,
    required this.google,
    required this.reload,
  });
  final String id;
  final List<GoogleFile> files;
  final bool google;
  final VoidCallback reload;

  @override
  Widget build(BuildContext context) => SectionCard(
    title: 'File kelompok',
    count: files.isEmpty ? null : files.length,
    action: TextLink('Kelola file', onTap: () => context.go('/w/$id/file')),
    child: files.isEmpty
        ? EmptyNote(
            icon: Icons.insert_drive_file_outlined,
            title: 'Belum ada file Google',
            body: 'Tautkan Docs, Sheets, atau Slides yang dipakai kelompok.',
            action: Btn(
              'Tambah file',
              onPressed: () => context.go('/w/$id/file'),
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: withDividers(
              files
                  .take(4)
                  .map(
                    (f) => Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: S.s4 + 4,
                        vertical: S.s2,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.insert_drive_file_outlined,
                            size: 20,
                            color: C.icon,
                          ),
                          const SizedBox(width: S.s3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f.title,
                                  style: T.bodyStrong,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(f.typeLabel, style: T.small),
                              ],
                            ),
                          ),
                          if (!google)
                            const Chip2('Butuh akses', tone: Tone.warning),
                          if (f.webViewUrl.isNotEmpty)
                            TextLink(
                              'Buka di Google',
                              onTap: () =>
                                  web.window.open(f.webViewUrl, '_blank'),
                            ),
                        ],
                      ),
                    ),
                  ),
            ),
          ),
  );
}
