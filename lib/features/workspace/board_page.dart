import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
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

  CooraApi get _api => AppScope.of(context).session.api;

  @override
  void initState() {
    super.initState();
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
      _maybeOpen();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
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
    if (_loading) return const SkeletonPage();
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

    Widget column(TaskStatus s) => _Column(
      status: s,
      tasks: vis.where((t) => t.status == s).toList()
        ..sort((a, b) => a.position - b.position),
      names: names,
      blockers: _blockerText,
      onOpen: _open,
      onDrop: (t) => _move(t, s),
      onAdd: () => _newTask(s),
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
        const SizedBox(height: S.s2),
        newTask,
      ] else
        Row(
          children: [
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: filters),
            ),
            const SizedBox(width: S.s3),
            newTask,
          ],
        ),
      const SizedBox(height: S.s4),
    ];
    final Widget content = emptyBoard
        ? StateView(
            icon: Icons.check,
            title: 'Papan tugas masih kosong',
            body: 'Buat tugas pertama, lalu isi pemilik dan deadline supaya semua tahu siapa mengerjakan apa.',
            action: Btn(
              'Buat tugas pertama',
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
        children: [...head, content],
      );
    }
    return Padding(
      padding: const EdgeInsets.all(S.s7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...head,
          Expanded(child: content),
        ],
      ),
    );
  }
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
        backgroundColor: WidgetStatePropertyAll(
          active ? C.surface : Colors.transparent,
        ),
        foregroundColor: WidgetStatePropertyAll(
          active ? C.text : C.textSecondary,
        ),
        overlayColor: const WidgetStatePropertyAll(C.selected),
        textStyle: WidgetStatePropertyAll(T.smallStrong.copyWith(fontSize: 14)),
        shape: WidgetStateProperty.resolveWith(
          (s) => RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(S.rSm),
            side: s.contains(WidgetState.focused)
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
    required this.onOpen,
    required this.onDrop,
    required this.onAdd,
  });
  final TaskStatus status;
  final List<Task> tasks;
  final Map<String, String> names, blockers;
  final void Function(Task) onOpen, onDrop;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final cards = [
      for (final t in tasks)
        Padding(
          padding: const EdgeInsets.only(bottom: S.s2),
          child: _DraggableCard(
            task: t,
            owner: names[t.assigneeId],
            blocker: blockers[t.id],
            onOpen: () => onOpen(t),
          ),
        ),
      if (status != TaskStatus.completed)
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
            color: candidates.isNotEmpty ? C.primary : Colors.transparent,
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
    required this.onOpen,
  });
  final Task task;
  final String? owner, blocker;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final card = _Card(
      task: task,
      owner: owner,
      blocker: blocker,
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
    required this.onOpen,
  });
  final Task task;
  final String? owner, blocker;
  final VoidCallback onOpen;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  bool _hover = false, _focus = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final done = t.status == TaskStatus.completed;
    final (label, tone) = dueChip(t.dueAt, done: done);
    final owner = widget.owner;
    return Semantics(
      button: true,
      label:
          '${t.title}. ${owner ?? 'Belum ada pemilik'}. $label.${widget.blocker != null ? ' Hambatan: ${widget.blocker}.' : ''}',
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
            transform: Matrix4.translationValues(
              0,
              _hover && !MediaQuery.disableAnimationsOf(context) ? -1 : 0,
              0,
            ),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(S.rMd),
              border: Border.all(
                color: _focus ? C.text : (_hover ? C.borderStrong : C.border),
                width: _focus ? 2 : 1,
              ),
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
