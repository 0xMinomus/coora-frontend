import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../core/realtime.dart';
import '../../shared/ui.dart';
import 'dialogs.dart';
import 'task_panel.dart';
import 'workspace_header.dart';

enum _Filter { all, mine, blocked }

/// F-13: papan tugas dengan deteksi konflik versi.
class BoardPage extends StatefulWidget {
  const BoardPage({super.key, required this.id, this.openTaskId});
  final String id;
  final String? openTaskId;

  @override
  State<BoardPage> createState() => _BoardPageState();
}

class _BoardPageState extends State<BoardPage> {
  Workspace? _w;
  List<Member> _members = const [];
  List<Task> _tasks = const [];
  Set<String> _blocked = const {};
  Map<String, String> _blockerText = const {};
  Object? _error;
  bool _loading = true;
  _Filter _filter = _Filter.all;
  String? _openedFromLink;
  StreamSubscription<RealtimeEvent>? _sub;

  /// Check-in terbaru per tugas. Tanpa kunci berarti belum termuat.
  Map<String, int?> _progress = {};
  int _progressRun = 0;

  CooraApi get _api => AppScope.of(context).session.api;

  @override
  void initState() {
    super.initState();
    final frame = pageCache['frame-${widget.id}'];
    if (frame is (Workspace, List<Member>)) {
      _w = frame.$1;
      _members = frame.$2;
    }
    final board = pageCache['board-${widget.id}'];
    if (board is _BoardSnapshot) {
      _tasks = board.tasks;
      _blocked = board.blocked;
      _blockerText = board.blockerText;
      _progress = Map<String, int?>.from(board.progress);
      _loading = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scope = AppScope.of(context);
      _load();
      _sub = scope.realtime.watch(widget.id).listen((e) {
        if (e.type.startsWith('task.') || e.type == RealtimeEvent.reconnected) {
          invalidateWorkspaceCache(widget.id);
          scope.home.scheduleRefresh();
          _load();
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
  void didUpdateWidget(BoardPage old) {
    super.didUpdateWidget(old);
    if (old.openTaskId != widget.openTaskId) _maybeOpen();
  }

  Future<void> _load() async {
    try {
      final w = await _api.workspace(widget.id);
      final r = await Future.wait<Object>([
        _api.members(widget.id),
        _api.tasks(widget.id),
        _api.blockers(widget.id),
      ]);
      if (!mounted) return;
      final open = (r[2] as List<Checkin>).where((c) => c.isOpenBlocker);
      setState(() {
        _w = w;
        _members = r[0] as List<Member>;
        _tasks = r[1] as List<Task>;
        _blocked = open.map((c) => c.taskId).toSet();
        _blockerText = {for (final c in open) c.taskId: c.blockerText};
        _error = null;
        _loading = false;
      });
      pageCache['frame-${widget.id}'] = (w, _members);
      cacheWorkspaceTasks(widget.id, _tasks);
      _remember();
      _maybeOpen();
      await _loadProgress();
    } catch (e) {
      if (e is ApiError && (e.isForbidden || e.isNotFound)) {
        pageCache.remove('frame-${widget.id}');
        pageCache.remove('board-${widget.id}');
        _w = null;
      }
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  void _remember() {
    pageCache['board-${widget.id}'] = _BoardSnapshot(
      _tasks,
      _blocked,
      _blockerText,
      Map<String, int?>.from(_progress),
    );
  }

  // Backend belum punya ringkasan progres, jadi diambil per tugas dengan cache
  // bersama dan batas konkurensi. Satu tugas gagal tidak menjatuhkan papan.
  Future<void> _loadProgress() async {
    final run = ++_progressRun;
    final next = await fetchTaskProgressBatch(
      workspaceId: widget.id,
      tasks: _tasks,
      fetchCheckins: _api.checkins,
    );
    if (!mounted || run != _progressRun) return;
    final merged = <String, int?>{
      ...next,
      for (final t in _tasks)
        if (!next.containsKey(t.id) && _progress.containsKey(t.id))
          t.id: _progress[t.id],
    };
    setState(() => _progress = merged);
    _remember();
  }

  void _maybeOpen() {
    final t = widget.openTaskId;
    if (t == null || t == _openedFromLink || _w == null) return;
    final match = _tasks.where((x) => x.id == t);
    if (match.isEmpty) return;
    _openedFromLink = t;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _open(match.first);
    });
  }

  Future<void> _open(Task t) async {
    await showTaskPanel(context, workspace: _w!, members: _members, task: t);
    if (!mounted) return;
    _openedFromLink = null;
    if (widget.openTaskId != null) context.go('/w/${widget.id}/tasks');
    invalidateWorkspaceCache(widget.id);
    AppScope.of(context).home.refresh().ignore();
    await _load();
  }

  Future<void> _move(Task t, TaskStatus to) async {
    if (t.status == to) return;
    final before = _tasks;
    setState(
      () => _tasks = [
        for (final x in _tasks) x.id == t.id ? x.copyWith(status: to) : x,
      ],
    );
    final home = AppScope.of(context).home;
    try {
      final saved = await _api.updateTask(widget.id, t, status: to);
      if (to == TaskStatus.completed &&
          _w?.isOwner == true &&
          _blocked.contains(t.id)) {
        try {
          final blockers = await _api.blockers(widget.id);
          for (final b in blockers.where(
            (c) => c.taskId == t.id && c.isOpenBlocker,
          )) {
            await _api.updateBlocker(widget.id, b.id, status: 'resolved');
          }
        } on ApiError {
          // Status tugas tetap tersimpan walau resolusi blocker gagal.
        }
      }
      if (!mounted) return;
      invalidateWorkspaceCache(widget.id);
      upsertCachedTask(saved);
      setState(
        () => _tasks = [for (final x in _tasks) x.id == saved.id ? saved : x],
      );
      _remember();
      if (to == TaskStatus.completed && _blocked.contains(t.id)) {
        await _load();
      }
      home.refresh().ignore();
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.isVersionConflict) {
        toast(
          context,
          tr(
            '"${t.title}" baru diubah anggota lain. Papan dimuat ulang.',
            '"${t.title}" was just updated by someone else. Board reloaded.',
          ),
        );
        await _load();
      } else {
        setState(() => _tasks = before);
        toast(
          context,
          tr(
            'Gagal memindahkan tugas. ${errorText(e)}',
            'Failed to move task. ${errorText(e)}',
          ),
        );
      }
    }
  }

  Future<void> _newTask([TaskStatus s = TaskStatus.notStarted]) async {
    final scope = AppScope.of(context);
    final home = scope.home;
    final w = _w;
    final t = await showTaskForm(
      context,
      workspaceId: widget.id,
      members: _members,
      ownerId: w == null ? null : resolveWorkspaceOwnerId(w, _members),
      status: s,
    );
    if (t != null && mounted) {
      final switchedToAll =
          _filter == _Filter.mine && t.assigneeId != scope.session.user?.id;
      invalidateWorkspaceCache(widget.id);
      upsertCachedTask(t);
      setState(() {
        _tasks = [..._tasks.where((x) => x.id != t.id), t];
        _progress = {..._progress, t.id: null};
        if (switchedToAll) _filter = _Filter.all;
      });
      _remember();
      home.refresh().ignore();
      toast(
        context,
        switchedToAll
            ? tr(
                'Tugas berhasil dibuat · Menampilkan Semua tugas.',
                'Task created · Showing All tasks.',
              )
            : tr('Tugas berhasil dibuat.', 'Task created.'),
      );
    }
  }

  List<Task> get _visible {
    final me = AppScope.of(context).session.user?.id;
    return switch (_filter) {
      _Filter.all => _tasks,
      _Filter.mine => _tasks.where((t) => t.assigneeId == me).toList(),
      _Filter.blocked => _tasks.where((t) => _blocked.contains(t.id)).toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _w == null) {
      return const DelayedReveal(child: SkeletonPage());
    }
    final e = _error;
    if (e != null && _w == null) {
      return StateView(
        icon: e is ApiError && e.isForbidden
            ? Icons.lock_outline
            : Icons.cloud_off_outlined,
        title: e is ApiError && e.isForbidden
            ? tr(
                'Kamu bukan anggota workspace ini',
                'You are not a member of this workspace',
              )
            : tr('Gagal memuat papan', 'Failed to load board'),
        body: errorText(e),
        action: Btn(tr('Coba lagi', 'Try again'), onPressed: _load),
      );
    }
    final session = AppScope.of(context).session;
    final me = session.user?.id;
    final myAvatar = session.user?.avatarUrl ?? '';
    final compact = isCompact(context);
    final names = {for (final m in _members) m.userId: m.displayName};
    final avatars = {
      for (final m in _members) m.userId: m.avatarUrl,
      if (me != null && myAvatar.isNotEmpty) me: myAvatar,
    };
    final vis = _visible;

    final filters = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SegmentedTabs(
        labels: [
          tr('Semua', 'All'),
          tr('Tugasku', 'My tasks'),
          tr('Masalah', 'Problem'),
        ],
        counts: [
          _tasks.length,
          _tasks.where((t) => t.assigneeId == me).length,
          _tasks.where((t) => _blocked.contains(t.id)).length,
        ],
        selected: _filter.index,
        onSelect: (i) => setState(() => _filter = _Filter.values[i]),
      ),
    );

    // Filter hambatan hanya untuk meninjau dan menindaklanjuti tugas.
    final canAdd = _filter != _Filter.blocked;

    Widget column(TaskStatus s) => _Column(
      status: s,
      tasks: vis.where((t) => t.status == s).toList()
        ..sort((a, b) => a.position - b.position),
      names: names,
      avatars: avatars,
      blockers: _blockerText,
      progress: _progress,
      onOpen: _open,
      onDrop: (t) => _move(t, s),
      onAdd: canAdd ? () => _newTask(s) : null,
    );

    final emptyBoard = _tasks.isEmpty;
    final newTask = Btn(
      tr('Tugas baru', 'New task'),
      kind: BtnKind.primary,
      icon: Icons.add,
      expand: compact,
      onPressed: _newTask,
    );
    final head = <Widget>[
      WorkspaceHeader(w: _w!, members: _members),
      const SizedBox(height: S.s5),
      if (compact) ...[
        filters,
        if (canAdd) ...[const SizedBox(height: S.s2), newTask],
      ] else
        Row(
          children: [
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: filters),
            ),
            if (canAdd) ...[const SizedBox(width: S.s3), newTask],
          ],
        ),
      const SizedBox(height: S.s4),
    ];
    final Widget content = _loading
        ? const SizedBox(height: 240, child: DelayedSpinner())
        : emptyBoard
        ? StateView(
            icon: Icons.check,
            title: tr('Belum ada tugas', 'No tasks yet'),
            body: tr(
              'Pecah pekerjaan kelompok jadi tugas kecil, lalu beri pemilik dan deadline.',
              'Break group work into small tasks with owners and deadlines.',
            ),
            action: Btn(
              tr('Buat tugas', 'Create task'),
              kind: BtnKind.primary,
              icon: Icons.add,
              onPressed: _newTask,
            ),
          )
        : vis.isEmpty
        ? StateView(
            icon: _filter == _Filter.mine
                ? Icons.person_outline
                : Icons.flag_outlined,
            title: _filter == _Filter.mine
                ? tr('Belum ada tugas atas namamu', 'No tasks assigned to you')
                : tr('Tidak ada masalah terbuka', 'No open problems'),
            body: _filter == _Filter.mine
                ? tr(
                    'Ambil tugas yang belum punya pemilik dari tampilan Semua.',
                    'Claim an unassigned task from the All view.',
                  )
                : tr(
                    'Masalah atau butuh bantuan yang dilaporkan lewat progress akan muncul di sini.',
                    'Problems or help requests reported in task updates will appear here.',
                  ),
            action: Btn(
              tr('Lihat semua tugas', 'View all tasks'),
              onPressed: () => setState(() => _filter = _Filter.all),
            ),
          )
        : compact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in TaskStatus.values) ...[
                column(s),
                const SizedBox(height: S.s3),
              ],
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, s) in TaskStatus.values.indexed) ...[
                if (i > 0) const SizedBox(width: S.s4),
                Expanded(child: column(s)),
              ],
            ],
          );

    // Di HP seluruh halaman ikut scroll agar kolom tidak terjepit header.
    if (compact) {
      return ListView(
        padding: pagePadding(context),
        children: [
          ...head,
          _loading ? content : PageEnter(child: content),
        ],
      );
    }
    return Padding(
      padding: pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...head,
          Expanded(child: _loading ? content : PageEnter(child: content)),
        ],
      ),
    );
  }
}

class _BoardSnapshot {
  _BoardSnapshot(this.tasks, this.blocked, this.blockerText, this.progress);
  final List<Task> tasks;
  final Set<String> blocked;
  final Map<String, String> blockerText;
  final Map<String, int?> progress;
}

class _Column extends StatelessWidget {
  const _Column({
    required this.status,
    required this.tasks,
    required this.names,
    required this.avatars,
    required this.blockers,
    required this.progress,
    required this.onOpen,
    required this.onDrop,
    required this.onAdd,
  });
  final TaskStatus status;
  final List<Task> tasks;
  final Map<String, String> names, avatars, blockers;
  final Map<String, int?> progress;
  final void Function(Task) onOpen, onDrop;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final canAdd = status != TaskStatus.completed && onAdd != null;
    final cards = [
      if (tasks.isEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: S.s2),
          padding: const EdgeInsets.symmetric(horizontal: S.s3, vertical: S.s5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(S.rMd),
            border: Border.all(color: C.border),
          ),
          child: Text(
            tr('Belum ada tugas di kolom ini.', 'No tasks in this column yet.'),
            style: T.small,
            textAlign: TextAlign.center,
          ),
        ),
      for (final t in tasks)
        Padding(
          padding: const EdgeInsets.only(bottom: S.s2),
          child: _DraggableCard(
            task: t,
            owner: names[t.assigneeId],
            ownerAvatar: avatars[t.assigneeId],
            blocker: blockers[t.id],
            progressLoaded: progress.containsKey(t.id),
            progress: progress[t.id],
            onOpen: () => onOpen(t),
          ),
        ),
    ];
    return DragTarget<Task>(
      onWillAcceptWithDetails: (d) => d.data.status != status,
      onAcceptWithDetails: (d) => onDrop(d.data),
      builder: (context, candidates, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.fromLTRB(S.s2, S.s1, S.s2, S.s1),
        decoration: BoxDecoration(
          color: candidates.isNotEmpty ? C.accentSubtle : C.clear,
          borderRadius: BorderRadius.circular(S.rLg),
          border: Border.all(
            color: candidates.isNotEmpty ? C.primary : C.clear,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          children: [
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  // 12 px: ikon status sejajar dengan isi kartu di bawahnya
                  // (kartu punya padding dalam 12 px).
                  const SizedBox(width: S.s3),
                  Semantics(
                    header: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StatusRing(status, size: 14),
                        const SizedBox(width: S.s2),
                        Text(status.label, style: T.bodyStrong),
                      ],
                    ),
                  ),
                  const SizedBox(width: S.s2),
                  CountPill(tasks.length),
                  const Spacer(),
                  if (canAdd)
                    IconBtn(
                      Icons.add,
                      label: tr(
                        'Tambah tugas di ${status.label}',
                        'Add task in ${status.label}',
                      ),
                      onTap: onAdd!,
                    ),
                ],
              ),
            ),
            if (compact)
              ...cards
            else
              Expanded(child: ListView(children: cards)),
          ],
        ),
      ),
    );
  }
}

class _DraggableCard extends StatelessWidget {
  const _DraggableCard({
    required this.task,
    this.owner,
    this.ownerAvatar,
    this.blocker,
    required this.progressLoaded,
    this.progress,
    required this.onOpen,
  });
  final Task task;
  final String? owner, ownerAvatar, blocker;
  final bool progressLoaded;
  final int? progress;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final card = _Card(
      task: task,
      owner: owner,
      ownerAvatar: ownerAvatar,
      blocker: blocker,
      progressLoaded: progressLoaded,
      progress: progress,
      onOpen: onOpen,
    );
    // Di layar sempit drag bentrok dengan scroll; pindah status lewat panel detail.
    if (isCompact(context)) return card;
    return LayoutBuilder(
      builder: (context, box) => Draggable<Task>(
        data: task,
        feedback: Material(
          color: Colors.transparent,
          child: Transform.rotate(
            angle: .02,
            child: SizedBox(
              width: box.maxWidth,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(S.rMd),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x2E1B1B1A),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: _Card(
                  task: task,
                  owner: owner,
                  ownerAvatar: ownerAvatar,
                  blocker: blocker,
                  progressLoaded: progressLoaded,
                  progress: progress,
                  onOpen: () {},
                ),
              ),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: .35, child: card),
        child: card,
      ),
    );
  }
}

class _Card extends StatefulWidget {
  const _Card({
    required this.task,
    this.owner,
    this.ownerAvatar,
    this.blocker,
    required this.progressLoaded,
    this.progress,
    required this.onOpen,
  });
  final Task task;
  final String? owner, ownerAvatar, blocker;
  final bool progressLoaded;
  final int? progress;
  final VoidCallback onOpen;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  bool _hover = false, _focus = false;

  @override
  Widget build(BuildContext context) =>
      HoverLift(lifted: _hover, child: _content(context));

  Widget _content(BuildContext context) {
    final t = widget.task;
    final done = t.status == TaskStatus.completed;
    final (label, tone) = dueChip(t.dueAt, done: done);
    final owner = widget.owner;
    // Tugas selesai selalu 100%, walau check-in terakhirnya lebih rendah.
    final percent = done ? 100 : (widget.progress ?? 0);
    final known = done || widget.progressLoaded;
    final noCheckin = !done && known && widget.progress == null;
    final progressText = !known
        ? tr('Memuat progres', 'Loading progress')
        : noCheckin
        ? tr('Belum ada progress', 'No progress yet')
        : tr('Progres $percent persen', '$percent percent progress');
    final barColor = done
        ? C.success
        : (widget.blocker != null ? C.warning : C.primary);
    return Semantics(
      button: true,
      label:
          '${t.title}. ${owner ?? tr('Belum ada pemilik', 'Unassigned')}. $label. $progressText.${widget.blocker != null ? tr(' Masalah: ${widget.blocker}.', ' Problem: ${widget.blocker}.') : ''}',
      excludeSemantics: true,
      onTap: widget.onOpen,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onOpen();
              return null;
            },
          ),
        },
        child: GestureDetector(
          onTap: widget.onOpen,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.all(S.s3),
            decoration: BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(S.rMd),
              border: Border.all(color: _focus ? C.text : C.border),
              // Ring fokus memakai shadow agar isi kartu tidak bergeser 1px.
              boxShadow: _focus
                  ? [BoxShadow(color: C.text, spreadRadius: 1)]
                  : (_hover ? E.raised : const <BoxShadow>[]),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: T.bodyStrong.copyWith(
                    fontSize: 14,
                    color: done ? C.textSecondary : C.text,
                  ),
                ),
                if (widget.blocker != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.flag_outlined,
                          size: 14,
                          color: C.warning,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.blocker!,
                          style: T.small.copyWith(color: C.warning),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: S.s3),
                Row(
                  children: [
                    Expanded(
                      child: ProgressLine(
                        value: known ? percent : 0,
                        color: barColor,
                        height: 4,
                      ),
                    ),
                    const SizedBox(width: S.s2),
                    Text(
                      !known
                          ? tr('Memuat', 'Loading')
                          : (noCheckin
                                ? tr('Belum ada progress', 'No progress')
                                : '$percent%'),
                      style: noCheckin || !known
                          ? T.small.copyWith(fontSize: 12)
                          : T.smallStrong.copyWith(fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: S.s3),
                Row(
                  children: [
                    if (owner != null) ...[
                      Avatar(owner, size: 22, url: widget.ownerAvatar),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        owner ?? tr('Belum ada pemilik', 'Unassigned'),
                        style: T.small,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: S.s1),
                    Chip2(
                      done ? tr('Selesai', 'Done') : label,
                      tone: done ? Tone.success : tone,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
