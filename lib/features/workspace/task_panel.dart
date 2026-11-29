import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../shared/ui.dart';
import 'dialogs.dart';

/// F-14 dan F-14b: panel samping detail tugas dan check-in.
Future<void> showTaskPanel(
  BuildContext context, {
  required Workspace workspace,
  required List<Member> members,
  required Task task,
}) {
  pushModalOverlay();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Tutup detail tugas', 'Close task details'),
    barrierColor: C.inverse.withValues(alpha: .3),
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200),
    transitionBuilder: (_, a, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(.08, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: a, curve: kEaseOut)),
      child: FadeTransition(opacity: a, child: child),
    ),
    pageBuilder: (ctx, _, _) {
      final compact = isCompact(ctx);
      return Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: EdgeInsets.all(compact ? 0 : 12),
          child: Material(
            color: C.surface,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(compact ? 0 : S.rLg),
            child: SizedBox(
              width: compact ? double.infinity : 480,
              height: double.infinity,
              child: _TaskPanel(
                workspace: workspace,
                members: members,
                task: task,
              ),
            ),
          ),
        ),
      );
    },
  ).whenComplete(popModalOverlay);
}

class _TaskPanel extends StatefulWidget {
  const _TaskPanel({
    required this.workspace,
    required this.members,
    required this.task,
  });
  final Workspace workspace;
  final List<Member> members;
  final Task task;

  @override
  State<_TaskPanel> createState() => _TaskPanelState();
}

class _TaskPanelState extends State<_TaskPanel> {
  late Task _task = widget.task;
  List<Checkin>? _checkins;
  String? _loadError;
  String? _conflict;
  bool _claiming = false;

  CooraApi get _api => AppScope.of(context).session.api;
  String get _wid => widget.workspace.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCheckins());
  }

  Future<void> _loadCheckins() async {
    setState(() => _loadError = null);
    try {
      final c = await _api.checkins(_wid, _task.id);
      if (mounted) {
        setState(
          () =>
              _checkins = c..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _loadError = errorText(e));
    }
  }

  Future<void> _setStatus(TaskStatus s) async {
    if (s == _task.status) return;
    final home = AppScope.of(context).home;
    try {
      final saved = await _api.updateTask(_wid, _task, status: s);
      if (s == TaskStatus.completed &&
          widget.workspace.isOwner &&
          _checkins != null) {
        final openBlockers = _checkins!.where((c) => c.isOpenBlocker).toList();
        if (openBlockers.isNotEmpty) {
          for (final b in openBlockers) {
            try {
              await _api.updateBlocker(_wid, b.id, status: 'resolved');
            } on ApiError {
              // Status tugas tetap tersimpan walau resolusi blocker gagal.
            }
          }
          await _loadCheckins();
        }
      }
      if (!mounted) return;
      invalidateWorkspaceCache(_wid);
      upsertCachedTask(saved);
      setState(() {
        _task = saved;
        _conflict = null;
      });
      await home.refresh().catchError((_) => HomeData.fromJson(const {}));
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.isVersionConflict) {
        await _refetch();
      } else {
        toast(context, errorText(e));
      }
    }
  }

  Future<void> _refetch() async {
    final all = await _api.tasks(_wid);
    final fresh = all.where((t) => t.id == _task.id);
    if (!mounted) return;
    setState(() {
      if (fresh.isNotEmpty) _task = fresh.first;
      _conflict = tr(
        'Tugas ini baru diubah anggota lain. Data terbaru sudah dimuat, cek lalu ulangi perubahanmu.',
        'This task was just updated by someone else. The latest data is loaded; please review and retry.',
      );
    });
  }

  Future<void> _claimTask() async {
    final scope = AppScope.of(context);
    final me = scope.session.user?.id;
    if (me == null || _claiming) return;
    setState(() => _claiming = true);
    try {
      final saved = await _api.updateTask(_wid, _task, assigneeId: me);
      if (!mounted) return;
      invalidateWorkspaceCache(_wid);
      upsertCachedTask(saved);
      setState(() {
        _task = saved;
        _conflict = null;
        _claiming = false;
      });
      scope.home.refresh().ignore();
      toast(context, tr('Tugas diambil.', 'Task assigned to you.'));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _claiming = false);
      if (e.isVersionConflict) {
        await _refetch();
      } else {
        toast(context, errorText(e));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _claiming = false);
      toast(context, errorText(e));
    }
  }

  Future<void> _edit() async {
    final home = AppScope.of(context).home;
    final saved = await showTaskForm(
      context,
      workspaceId: _wid,
      members: widget.members,
      ownerId: resolveWorkspaceOwnerId(widget.workspace, widget.members),
      task: _task,
    );
    if (saved != null && mounted) {
      invalidateWorkspaceCache(_wid);
      upsertCachedTask(saved);
      setState(() => _task = saved);
      home.refresh().ignore();
    }
  }

  Future<void> _delete() async {
    final nav = Navigator.of(context);
    final home = AppScope.of(context).home;
    final ok = await showCooraDialog<bool>(
      context,
      title: tr('Hapus tugas ini?', 'Delete this task?'),
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              '"${_task.title}" dan riwayat check-in-nya akan hilang untuk semua anggota.',
              '"${_task.title}" and its progress history will be removed for all members.',
            ),
            style: T.body,
          ),
          const SizedBox(height: S.s5),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn(
                tr('Batal', 'Cancel'),
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              const SizedBox(width: S.s2),
              Btn(
                tr('Hapus tugas', 'Delete task'),
                kind: BtnKind.danger,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _api.deleteTask(_wid, _task.id);
      invalidateWorkspaceCache(_wid);
      removeCachedTask(widget.workspace.id, _task.id);
      await home.refresh().catchError((_) => HomeData.fromJson(const {}));
      if (mounted) nav.pop();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _task;
    final session = AppScope.of(context).session;
    final me = session.user?.id;
    final myAvatar = session.user?.avatarUrl ?? '';
    final isOwnerRole = widget.workspace.isOwner;
    final assignee = widget.members
        .where((m) => m.userId == t.assigneeId)
        .firstOrNull;
    final assigneeAvatar = assignee == null
        ? ''
        : (assignee.userId == me && myAvatar.isNotEmpty
              ? myAvatar
              : assignee.avatarUrl);
    final checkins = _checkins;
    final openBlockers =
        checkins?.where((c) => c.isOpenBlocker).toList() ?? const <Checkin>[];
    final canCheckin = t.assigneeId == me;

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(S.s5, S.s3, S.s3, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${widget.workspace.name} / ${tr('Tugas', 'Tasks')}',
                    style: T.small,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconBtn(
                  Icons.close,
                  label: tr('Tutup detail', 'Close details'),
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.s5, S.s2, S.s5, S.s5),
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    t.title,
                    style: T.title.copyWith(fontSize: 24, letterSpacing: -.5),
                  ),
                ),
                const SizedBox(height: S.s4),
                if (_conflict != null) ...[
                  Panel(
                    color: C.warningBg,
                    padding: S.s3,
                    child: Text(
                      _conflict!,
                      style: T.small.copyWith(color: C.warning),
                    ),
                  ),
                  const SizedBox(height: S.s3),
                ],
                _StatusPicker(value: t.status, onChanged: _setStatus),
                const SizedBox(height: S.s4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: S.s3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(S.rMd),
                    border: Border.all(color: C.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Prop(
                        Icons.person_outline,
                        tr('Pemilik', 'Owner'),
                        assignee == null
                            ? Text(
                                tr('Belum ada pemilik', 'Unassigned'),
                                style: T.body.copyWith(color: C.textSecondary),
                              )
                            : Row(
                                children: [
                                  Avatar(
                                    assignee.displayName,
                                    size: 24,
                                    url: assigneeAvatar,
                                  ),
                                  const SizedBox(width: S.s2),
                                  Flexible(
                                    child: Text(
                                      assignee.displayName,
                                      style: T.body,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                      const Divider(height: 1),
                      _Prop(
                        Icons.event_outlined,
                        tr('Deadline', 'Deadline'),
                        Text(_dueText(t.dueAt), style: T.body),
                      ),
                      const Divider(height: 1),
                      _Prop(
                        Icons.show_chart,
                        tr('Progres', 'Progress'),
                        Builder(
                          builder: (context) {
                            final done = t.status == TaskStatus.completed;
                            final last = checkins?.firstOrNull?.progress;
                            final value = done ? 100 : (last ?? 0);
                            return Semantics(
                              label: checkins == null && !done
                                  ? tr('Memuat progres', 'Loading progress')
                                  : tr('Progres $value persen', '$value percent progress'),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: ProgressLine(
                                      value: value,
                                      color: done
                                          ? C.success
                                          : (openBlockers.isNotEmpty
                                                ? C.warning
                                                : C.primary),
                                    ),
                                  ),
                                  const SizedBox(width: S.s3),
                                  ExcludeSemantics(
                                    child: Text('$value%', style: T.bodyStrong),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      if (t.description.isNotEmpty) ...[
                        const Divider(height: 1),
                        _Prop(
                          Icons.notes,
                          tr('Catatan', 'Notes'),
                          Text(t.description, style: T.body),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: S.s4),
                for (final open in openBlockers) ...[
                  _BlockerCard(
                    checkin: open,
                    canResolve: isOwnerRole,
                    workspaceId: _wid,
                    onChanged: _loadCheckins,
                  ),
                  const SizedBox(height: S.s4),
                ],
                if (canCheckin) ...[
                  if (t.status == TaskStatus.completed)
                    Panel(
                      color: C.successBg,
                      padding: S.s4,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            size: 20,
                            color: C.success,
                          ),
                          const SizedBox(width: S.s3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr('Tugas sudah selesai', 'Task completed'),
                                  style: T.bodyStrong.copyWith(color: C.success),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tr(
                                    'Progress terkunci di 100%. Ubah status ke Dikerjakan bila ingin memperbarui progress.',
                                    'Progress is locked at 100%. Switch status back to In progress to update progress.',
                                  ),
                                  style: T.small,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    _CheckinForm(
                      workspaceId: _wid,
                      taskId: t.id,
                      initial: checkins?.firstOrNull?.progress ?? 0,
                      loading: checkins == null,
                      onSaved: _loadCheckins,
                    ),
                  const SizedBox(height: S.s4),
                ] else if (t.assigneeId == null && me != null) ...[
                  Panel(
                    color: C.canvas,
                    padding: S.s4,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr(
                              'Belum ada pemilik. Ambil tugas ini untuk mengirim progress.',
                              'Unassigned. Assign to yourself to submit progress.',
                            ),
                            style: T.small,
                          ),
                        ),
                        const SizedBox(width: S.s3),
                        Btn(
                          tr('Ambil tugas', 'Assign to me'),
                          busy: _claiming,
                          onPressed: _claimTask,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: S.s4),
                ],
                Semantics(
                  header: true,
                  child: Text(
                    tr('Riwayat check-in', 'Check-in history'),
                    style: T.section,
                  ),
                ),
                const SizedBox(height: S.s3),
                if (_loadError != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _loadError!,
                          style: T.small.copyWith(color: C.danger),
                        ),
                      ),
                      TextLink(
                        tr('Coba lagi', 'Try again'),
                        onTap: _loadCheckins,
                      ),
                    ],
                  )
                else if (checkins == null)
                  const SkeletonBar(height: 44)
                else if (checkins.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(S.s4),
                    decoration: BoxDecoration(
                      color: C.canvas,
                      borderRadius: BorderRadius.circular(S.rMd),
                    ),
                    child: Text(
                      tr(
                        'Belum ada riwayat check-in. Pemilik tugas bisa mengirim update progres dari sini.',
                        'No progress history yet. The task assignee can send updates here.',
                      ),
                      style: T.small,
                    ),
                  )
                else
                  _Timeline(
                    checkins,
                    avatars: {
                      for (final m in widget.members) m.userId: m.avatarUrl,
                      if (me != null && myAvatar.isNotEmpty) me: myAvatar,
                    },
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: S.s5,
              vertical: S.s3,
            ),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: C.border)),
            ),
            child: Row(
              children: [
                Btn(
                  tr('Hapus tugas', 'Delete task'),
                  kind: BtnKind.danger,
                  onPressed: _delete,
                ),
                const Spacer(),
                Btn(tr('Edit tugas', 'Edit task'), onPressed: _edit),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _dueText(DateTime? d) {
    if (d == null) return tr('Tanpa deadline', 'No deadline');
    final n = daysFromToday(d);
    final rel = n == 0
        ? tr('hari ini', 'today')
        : n == 1
        ? tr('besok', 'tomorrow')
        : n > 0
        ? tr('$n hari lagi', 'in $n days')
        : tr('terlambat ${-n} hari', '${enCount(-n, 'day')} overdue');
    return '${longDate(d)}, $rel';
  }
}

class _Prop extends StatelessWidget {
  const _Prop(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 44),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: C.icon),
          ),
          const SizedBox(width: S.s2),
          SizedBox(
            width: 84,
            child: Text(label, style: T.small.copyWith(fontSize: 14)),
          ),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: value),
          ),
        ],
      ),
    ),
  );
}

/// Tiga status selalu terlihat, jadi pindah status cukup satu klik.
class _StatusPicker extends StatelessWidget {
  const _StatusPicker({required this.value, required this.onChanged});
  final TaskStatus value;
  final ValueChanged<TaskStatus> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: C.subtle,
      borderRadius: BorderRadius.circular(S.rSm + 2),
    ),
    child: Row(
      children: [
        for (final s in TaskStatus.values)
          Expanded(
            child: Semantics(
              selected: s == value,
              child: TextButton(
                onPressed: () => onChanged(s),
                style: ButtonStyle(
                  minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 6),
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  animationDuration: const Duration(milliseconds: 120),
                  elevation: WidgetStatePropertyAll(s == value ? 1 : 0),
                  shadowColor: const WidgetStatePropertyAll(Color(0x331B1B1A)),
                  surfaceTintColor: WidgetStatePropertyAll(C.clear),
                  backgroundColor: WidgetStatePropertyAll(
                    s == value ? C.surface : C.clear,
                  ),
                  overlayColor: hoverOverlay(s == value ? C.clear : C.selected),
                  foregroundColor: WidgetStatePropertyAll(
                    s == value ? C.text : C.textSecondary,
                  ),
                  textStyle: WidgetStatePropertyAll(
                    T.smallStrong.copyWith(fontSize: 14),
                  ),
                  shape: WidgetStateProperty.resolveWith(
                    (st) => RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(S.rSm),
                      side: showFocusRing(st)
                          ? BorderSide(color: C.text, width: 2)
                          : BorderSide.none,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ExcludeSemantics(child: StatusRing(s, size: 14)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(s.label, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Riwayat check-in sebagai linimasa, terbaru di atas.
class _Timeline extends StatelessWidget {
  const _Timeline(this.items, {this.avatars = const {}});
  final List<Checkin> items;
  final Map<String, String> avatars;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, c) in items.indexed)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                children: [
                  Avatar(c.authorName, size: 30, url: avatars[c.authorId]),
                  if (i < items.length - 1)
                    Expanded(
                      child: Container(
                        width: 1,
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        color: C.border,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: S.s3),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: i < items.length - 1 ? S.s4 : 0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              c.authorName,
                              style: T.smallStrong,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            relativeTime(c.createdAt),
                            style: T.small.copyWith(fontSize: 12),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr('Progres ${c.progress}%', '${c.progress}% progress'),
                        style: T.small,
                      ),
                      if (c.note.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(c.note, style: T.body.copyWith(fontSize: 14)),
                      ],
                      if (c.coordinatorNote.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          tr(
                            'Koordinator: ${c.coordinatorNote}',
                            'Coordinator: ${c.coordinatorNote}',
                          ),
                          style: T.small.copyWith(color: C.accentText),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class _BlockerCard extends StatefulWidget {
  const _BlockerCard({
    required this.checkin,
    required this.canResolve,
    required this.workspaceId,
    required this.onChanged,
  });
  final Checkin checkin;
  final bool canResolve;
  final String workspaceId;
  final Future<void> Function() onChanged;

  @override
  State<_BlockerCard> createState() => _BlockerCardState();
}

class _BlockerCardState extends State<_BlockerCard> {
  final _note = TextEditingController();
  String? _busy;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _set(String status) async {
    final scope = AppScope.of(context);
    setState(() => _busy = status);
    try {
      await scope.session.api.updateBlocker(
        widget.workspaceId,
        widget.checkin.id,
        status: status,
        note: _note.text.trim(),
      );
      invalidateWorkspaceCache(widget.workspaceId);
      await widget.onChanged();
      await scope.home.refresh().catchError((_) => HomeData.fromJson(const {}));
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.checkin;
    final ack = c.blockerStatus == 'acknowledged';
    return Panel(
      color: C.warningBg,
      padding: S.s4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.flag_outlined, size: 16, color: C.warning),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  ack
                      ? tr('Masalah sedang ditangani', 'Problem in review')
                      : tr('Masalah terbuka', 'Open problem'),
                  style: T.smallStrong.copyWith(color: C.warning),
                ),
              ),
              Text(relativeTime(c.createdAt), style: T.small),
            ],
          ),
          const SizedBox(height: S.s2),
          Text(c.blockerText.isEmpty ? c.note : c.blockerText, style: T.body),
          if (widget.canResolve) ...[
            const SizedBox(height: S.s3),
            FieldLabel(
              tr('Tanggapan untuk ${c.authorName}', 'Reply for ${c.authorName}'),
            ),
            TextField(
              controller: _note,
              style: T.body,
              decoration: InputDecoration(
                hintText: tr(
                  'Contoh: file sudah kukirim di chat',
                  'Example: I sent the file in chat',
                ),
              ),
            ),
            const SizedBox(height: S.s3),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: S.s2,
              runSpacing: S.s2,
              children: [
                Btn(
                  tr('Selesaikan masalah', 'Resolve problem'),
                  kind: BtnKind.primary,
                  busy: _busy == 'resolved',
                  onPressed: () => _set('resolved'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CheckinForm extends StatefulWidget {
  const _CheckinForm({
    required this.workspaceId,
    required this.taskId,
    required this.initial,
    this.loading = false,
    required this.onSaved,
  });
  final String workspaceId, taskId;
  final int initial;
  final bool loading;
  final Future<void> Function() onSaved;

  @override
  State<_CheckinForm> createState() => _CheckinFormState();
}

class _CheckinFormState extends State<_CheckinForm> {
  final _note = TextEditingController();
  final _blocker = TextEditingController();
  late double _progress = widget.initial.toDouble();
  bool _hasBlocker = false, _busy = false;
  String? _error;

  bool get _canSubmit => canSubmitCheckin(
    progress: _progress.round(),
    initial: widget.initial,
    hasBlocker: _hasBlocker,
    loading: widget.loading,
    busy: _busy,
  );

  @override
  void didUpdateWidget(covariant _CheckinForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taskId != widget.taskId) {
      _progress = widget.initial.toDouble();
      _error = null;
    } else if (oldWidget.initial != widget.initial ||
        (oldWidget.loading && !widget.loading)) {
      _progress = widget.initial.toDouble();
    }
  }

  @override
  void dispose() {
    _note.dispose();
    _blocker.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    if (_hasBlocker && _blocker.text.trim().isEmpty) {
      setState(
        () => _error = tr(
          'Tulis masalahnya supaya koordinator bisa bantu.',
          'Describe the problem so your coordinator can help.',
        ),
      );
      return;
    }
    final scope = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await scope.session.api.createCheckin(
        widget.workspaceId,
        widget.taskId,
        progress: _progress.round(),
        note: _note.text.trim(),
        hasBlocker: _hasBlocker,
        blockerText: _blocker.text.trim(),
        needsHelp: _hasBlocker,
      );
      _note.clear();
      _blocker.clear();
      invalidateWorkspaceCache(widget.workspaceId);
      scope.home.refresh().ignore();
      await widget.onSaved();
      if (mounted) {
        setState(() => _hasBlocker = false);
        toast(context, tr('Progres tugas disimpan.', 'Task progress saved.'));
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Panel(
    color: C.canvas,
    padding: S.s4,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Progress bar', 'Progress bar'),
                style: T.bodyStrong,
              ),
            ),
            Text('${_progress.round()}%', style: T.bodyStrong),
          ],
        ),
        Slider(
          value: _progress,
          max: 100,
          divisions: 20,
          label: '${_progress.round()}%',
          semanticFormatterCallback: (v) => tr(
            'Progres ${v.round()} persen',
            '${v.round()} percent progress',
          ),
          onChanged: (v) => setState(() => _progress = v),
        ),
        Wrap(
          spacing: S.s2,
          runSpacing: S.s1,
          children: [
            for (final pct in const [0, 25, 50, 75, 100])
              ChoicePill(
                label: '$pct%',
                selected: _progress.round() == pct,
                onTap: () => setState(() => _progress = pct.toDouble()),
              ),
          ],
        ),
        const SizedBox(height: S.s3),
        FieldLabel(tr('Catatan progres', 'Progress note')),
        TextField(
          controller: _note,
          style: T.body,
          decoration: InputDecoration(
            hintText: tr(
              'Apa yang sudah dikerjakan?',
              'What have you completed?',
            ),
          ),
        ),
        const SizedBox(height: S.s2),
        Material(
          type: MaterialType.transparency,
          child: CheckboxListTile(
            value: _hasBlocker,
            onChanged: (v) => setState(() => _hasBlocker = v ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              tr('Ada masalah, butuh bantuan', 'Have a problem, need help'),
              style: T.body,
            ),
          ),
        ),
        if (_hasBlocker) ...[
          FieldLabel(tr('Masalahnya apa?', 'What is the problem?')),
          TextField(
            controller: _blocker,
            style: T.body,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              hintText: tr(
                'Contoh: butuh akses dataset',
                'Example: need access to dataset',
              ),
            ),
          ),
          const SizedBox(height: S.s3),
        ],
        if (_error != null) ...[
          Text(_error!, style: T.small.copyWith(color: C.danger)),
          const SizedBox(height: S.s2),
        ],
        if (!widget.loading &&
            !_hasBlocker &&
            _progress.round() == widget.initial) ...[
          Text(
            tr(
              'Ubah progress terlebih dulu untuk mengirim progress.',
              'Change progress first to send progress.',
            ),
            style: T.small,
          ),
          const SizedBox(height: S.s2),
        ],
        Align(
          alignment: Alignment.centerRight,
          child: Btn(
            (_hasBlocker && _progress.round() == widget.initial)
                ? tr('Kirim masalah', 'Send problem')
                : tr('Kirim progress', 'Send progress'),
            kind: BtnKind.primary,
            busy: _busy,
            onPressed: _canSubmit ? _submit : null,
          ),
        ),
      ],
    ),
  );
}
