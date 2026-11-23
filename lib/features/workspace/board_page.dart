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
  Map<String, int?> _progress = const {};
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
      _progress = board.progress;
      _loading = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _sub = AppScope.of(context).realtime.watch(widget.id).listen((e) {
        if (e.type.startsWith('task.') || e.type == RealtimeEvent.reconnected) {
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
      _progress,
    );
  }

  // Backend belum punya ringkasan progres, jadi diambil per tugas.
  // Satu tugas gagal tidak boleh menjatuhkan papan.
  Future<void> _loadProgress() async {
    final run = ++_progressRun;
    final tasks = _tasks;
    final next = <String, int?>{};
    await Future.wait(
      tasks.map((t) async {
        try {
          final list = await _api.checkins(widget.id, t.id);
          if (list.isEmpty) {
            next[t.id] = null;
          } else {
            final latest = list.reduce(
              (a, b) => a.createdAt.isAfter(b.createdAt) ? a : b,
            );
            next[t.id] = latest.progress;
          }
        } on ApiError {
          if (_progress.containsKey(t.id)) next[t.id] = _progress[t.id];
        }
      }),
    );
    if (!mounted || run != _progressRun) return;
    setState(() => _progress = next);
    _remember();
  }

  void _maybeOpen() {
    final t = widget.openTaskId;
    if (t == null || t == _openedFromLink || _w == null) return;
    final match = _tasks.where((x) => x.id == t);
    if (match.isEmpty) return;
    _openedFromLink = t;
    WidgetsBinding.instance.addPostFrameCallback((_) => _open(match.first));
  }

  Future<void> _open(Task t) async {
    await showTaskPanel(context, workspace: _w!, members: _members, task: t);
    if (!mounted) return;
    _openedFromLink = null;
    if (widget.openTaskId != null) context.go('/w/${widget.id}/tugas');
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
      if (!mounted) return;
      setState(
        () => _tasks = [for (final x in _tasks) x.id == saved.id ? saved : x],
      );
      home.refresh().ignore();
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.isVersionConflict) {
        toast(
          context,
          '"${t.title}" baru diubah anggota lain. Papan dimuat ulang.',
        );
        await _load();
      } else {
        setState(() => _tasks = before);
        toast(context, 'Gagal memindahkan tugas. ${errorText(e)}');
      }
    }
  }

  Future<void> _newTask([TaskStatus s = TaskStatus.notStarted]) async {
    final home = AppScope.of(context).home;
    final t = await showTaskForm(
      context,
      workspaceId: widget.id,
      members: _members,
      status: s,
    );
    if (t != null && mounted) {
      setState(() => _tasks = [..._tasks, t]);
      home.refresh().ignore();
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
            ? 'Kamu bukan anggota workspace ini'
            : 'Gagal memuat papan',
        body: errorText(e),
        action: Btn('Coba lagi', onPressed: _load),
      );
    }
    final me = AppScope.of(context).session.user?.id;
    final compact = isCompact(context);
    final names = {for (final m in _members) m.userId: m.displayName};
    final vis = _visible;

    final filters = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(S.s1),
        decoration: BoxDecoration(
          color: C.subtle,
          borderRadius: BorderRadius.circular(S.rMd),
        ),
        child: Row(
          children: [
            _FilterTab(
              'Semua',
              _tasks.length,
              _filter == _Filter.all,
              () => setState(() => _filter = _Filter.all),
            ),
            _FilterTab(
              'Tugasku',
              _tasks.where((t) => t.assigneeId == me).length,
              _filter == _Filter.mine,
              () => setState(() => _filter = _Filter.mine),
            ),
            _FilterTab(
              'Ada hambatan',
              _tasks.where((t) => _blocked.contains(t.id)).length,
              _filter == _Filter.blocked,
              () => setState(() => _filter = _Filter.blocked),
            ),
          ],
        ),
      ),
    );

    // Filter hambatan hanya untuk meninjau dan menindaklanjuti tugas.
    final canAdd = _filter != _Filter.blocked;

    Widget column(TaskStatus s) => _Column(
      status: s,
      tasks: vis.where((t) => t.status == s).toList()
        ..sort((a, b) => a.position - b.position),
      names: names,
      blockers: _blockerText,
      progress: _progress,
      onOpen: _open,
      onDrop: (t) => _move(t, s),
      onAdd: canAdd ? () => _newTask(s) : null,
    );

    final emptyBoard = _tasks.isEmpty;
    final newTask = Btn(
      'Tugas baru',
      kind: BtnKind.primary,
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
            title: 'Belum ada tugas',
            body: 'Pecah pekerjaan kelompok jadi tugas kecil, lalu beri pemilik dan deadline.',
            action: Btn(
              'Buat tugas',
              kind: BtnKind.primary,
              onPressed: _newTask,
            ),
          )
        : vis.isEmpty
        ? StateView(
            icon: _filter == _Filter.mine
                ? Icons.person_outline
                : Icons.flag_outlined,
            title: _filter == _Filter.mine
                ? 'Belum ada tugas atas namamu'
                : 'Tidak ada hambatan terbuka',
            body: _filter == _Filter.mine
                ? 'Ambil tugas yang belum punya pemilik dari tampilan Semua.'
                : 'Hambatan yang dilaporkan lewat check-in akan muncul di sini.',
            action: Btn(
              'Lihat semua tugas',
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
        padding: const EdgeInsets.all(S.s4),
        children: [
          ...head,
          _loading ? content : PageEnter(child: content),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.all(S.s7),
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

class _FilterTab extends StatelessWidget {
  const _FilterTab(this.label, this.count, this.active, this.onTap);
  final String label;
  final int count;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: active,
    child: TextButton(
      onPressed: onTap,
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(
          Size(0, isCompact(context) ? 44 : 34),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 14),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: WidgetStatePropertyAll(active ? C.surface : C.clear),
        foregroundColor: WidgetStatePropertyAll(
          active ? C.text : C.textSecondary,
        ),
        overlayColor: hoverOverlay(C.selected),
        textStyle: WidgetStatePropertyAll(T.smallStrong.copyWith(fontSize: 14)),
        shape: WidgetStateProperty.resolveWith(
          (s) => RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(S.rSm),
            side: showFocusRing(s)
                ? const BorderSide(color: C.text, width: 2)
                : BorderSide.none,
          ),
        ),
      ),
      child: Text('$label $count'),
    ),
  );
}

class _Column extends StatelessWidget {
  const _Column({
    required this.status,
    required this.tasks,
    required this.names,
    required this.blockers,
    required this.progress,
    required this.onOpen,
    required this.onDrop,
    required this.onAdd,
  });
  final TaskStatus status;
  final List<Task> tasks;
  final Map<String, String> names, blockers;
  final Map<String, int?> progress;
  final void Function(Task) onOpen, onDrop;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final cards = [
      if (tasks.isEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: S.s2),
          padding: const EdgeInsets.all(S.s4),
          decoration: BoxDecoration(
            color: C.surface.withValues(alpha: .6),
            borderRadius: BorderRadius.circular(S.rMd),
            border: Border.all(color: C.border),
          ),
          child: Text(
            'Belum ada tugas di kolom ini.',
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
            blocker: blockers[t.id],
            progressLoaded: progress.containsKey(t.id),
            progress: progress[t.id],
            onOpen: () => onOpen(t),
          ),
        ),
      if (status != TaskStatus.completed && onAdd != null)
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            'Tambah tugas',
            kind: BtnKind.ghost,
            icon: Icons.add,
            onPressed: onAdd,
          ),
        ),
    ];
    return DragTarget<Task>(
      onWillAcceptWithDetails: (d) => d.data.status != status,
      onAcceptWithDetails: (d) => onDrop(d.data),
      builder: (context, candidates, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.all(S.s3),
        decoration: BoxDecoration(
          color: candidates.isNotEmpty ? C.accentSubtle : C.subtle,
          borderRadius: BorderRadius.circular(S.rMd + 4),
          border: Border.all(
            color: candidates.isNotEmpty ? C.primary : C.clear,
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
              child: Semantics(
                header: true,
                child: Row(
                  children: [
                    StatusRing(status, size: 14),
                    const SizedBox(width: S.s2),
                    Text(
                      status.label,
                      style: T.smallStrong.copyWith(fontSize: 14),
                    ),
                    const SizedBox(width: S.s2),
                    Text('${tasks.length}', style: T.small),
                  ],
                ),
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
    this.blocker,
    required this.progressLoaded,
    this.progress,
    required this.onOpen,
  });
  final Task task;
  final String? owner, blocker;
  final bool progressLoaded;
  final int? progress;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final card = _Card(
      task: task,
      owner: owner,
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
            angle: 0,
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
    this.blocker,
    required this.progressLoaded,
    this.progress,
    required this.onOpen,
  });
  final Task task;
  final String? owner, blocker;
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
        ? 'Memuat progres'
        : noCheckin
        ? 'Belum ada check-in'
        : 'Progres';
    final barColor = done
        ? C.success
        : (widget.blocker != null ? C.warning : C.primary);
    return Semantics(
      button: true,
      label:
          '${t.title}. ${owner ?? 'Belum ada pemilik'}. $label. ${noCheckin ? progressText : (known ? 'Progres $percent persen' : progressText)}.${widget.blocker != null ? ' Hambatan: ${widget.blocker}.' : ''}',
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
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(S.rMd),
              border: Border.all(
                color: _focus ? C.text : (_hover ? C.borderStrong : C.border),
              ),
              // Ring fokus memakai shadow agar isi kartu tidak bergeser 1px.
              boxShadow: _focus
                  ? const [BoxShadow(color: C.text, spreadRadius: 1)]
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.title,
                  style: T.bodyStrong.copyWith(
                    color: done ? C.textSecondary : C.text,
                  ),
                ),
                if (widget.blocker != null) ...[
                  const SizedBox(height: S.s2),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: S.s2,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: C.warningBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.flag_outlined,
                          size: 14,
                          color: C.warning,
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
                  ),
                ],
                const SizedBox(height: S.s3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        progressText,
                        style: T.small.copyWith(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (known)
                      Text(
                        '$percent%',
                        style: T.smallStrong.copyWith(
                          fontSize: 12,
                          color: noCheckin ? C.textSecondary : C.text,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: S.s1),
                ProgressLine(value: known ? percent : 0, color: barColor),
                const SizedBox(height: S.s3),
                Row(
                  children: [
                    if (owner != null) Avatar(owner, size: 22),
                    if (owner != null) const SizedBox(width: S.s2),
                    Expanded(
                      child: Text(
                        owner ?? 'Belum ada pemilik',
                        style: T.small,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Chip2(
                      done ? 'Selesai' : label,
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
