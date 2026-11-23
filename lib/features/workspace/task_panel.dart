import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../shared/ui.dart';
import 'dialogs.dart';

/// F-14 dan F-14b: panel samping detail tugas dan check-in.
Future<void> showTaskPanel(
  BuildContext context, {
  required Workspace workspace,
  required List<Member> members,
  required Task task,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Tutup detail tugas',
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
);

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
      if (!mounted) return;
      setState(() {
        _task = saved;
        _conflict = null;
      });
      home.refresh().ignore();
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
      _conflict = 'Tugas ini baru diubah anggota lain. Data terbaru sudah dimuat, cek lalu ulangi perubahanmu.';
    });
  }

  Future<void> _edit() async {
    final saved = await showTaskForm(
      context,
      workspaceId: _wid,
      members: widget.members,
      task: _task,
    );
    if (saved != null && mounted) setState(() => _task = saved);
  }

  Future<void> _delete() async {
    final nav = Navigator.of(context);
    final home = AppScope.of(context).home;
    final ok = await showCooraDialog<bool>(
      context,
      title: 'Hapus tugas ini?',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '"${_task.title}" dan riwayat check-in-nya akan hilang untuk semua anggota.',
            style: T.body,
          ),
          const SizedBox(height: S.s5),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn('Batal', onPressed: () => Navigator.of(ctx).pop(false)),
              const SizedBox(width: S.s2),
              Btn(
                'Hapus tugas',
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
      home.refresh().ignore();
      nav.pop();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _task;
    final me = AppScope.of(context).session.user?.id;
    final isOwnerRole = widget.workspace.isOwner;
    final assignee = widget.members
        .where((m) => m.userId == t.assigneeId)
        .firstOrNull;
    final checkins = _checkins;
    final open = checkins?.where((c) => c.isOpenBlocker).firstOrNull;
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
                    '${widget.workspace.name} / Tugas',
                    style: T.small,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconBtn(
                  Icons.close,
                  label: 'Tutup detail',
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
                        'Pemilik',
                        assignee == null
                            ? Text(
                                'Belum ada pemilik',
                                style: T.body.copyWith(color: C.textSecondary),
                              )
                            : Row(
                                children: [
                                  Avatar(assignee.displayName, size: 24),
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
                        'Deadline',
                        Text(_dueText(t.dueAt), style: T.body),
                      ),
                      const Divider(height: 1),
                      _Prop(
                        Icons.show_chart,
                        'Progres',
                        Builder(
                          builder: (context) {
                            final done = t.status == TaskStatus.completed;
                            final last = checkins?.firstOrNull?.progress;
                            final value = done ? 100 : (last ?? 0);
                            return Semantics(
                              label: checkins == null && !done
                                  ? 'Memuat progres'
                                  : 'Progres $value persen',
                              child: Row(
                                children: [
                                  Expanded(
                                    child: ProgressLine(
                                      value: value,
                                      color: done
                                          ? C.success
                                          : (open != null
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
                          'Catatan',
                          Text(t.description, style: T.body),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: S.s4),
                if (open != null) ...[
                  _BlockerCard(
                    checkin: open,
                    canResolve: isOwnerRole,
                    workspaceId: _wid,
                    onChanged: _loadCheckins,
                  ),
                  const SizedBox(height: S.s4),
                ],
                if (canCheckin) ...[
                  _CheckinForm(
                    workspaceId: _wid,
                    taskId: t.id,
                    initial: checkins?.firstOrNull?.progress ?? 0,
                    onSaved: _loadCheckins,
                  ),
                  const SizedBox(height: S.s4),
                ],
                Semantics(
                  header: true,
                  child: Text('Riwayat check-in', style: T.section),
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
                      TextLink('Coba lagi', onTap: _loadCheckins),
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
                      'Belum ada riwayat check-in. Pemilik tugas bisa mengirim update progres dari sini.',
                      style: T.small,
                    ),
                  )
                else
                  _Timeline(checkins),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: S.s5,
              vertical: S.s3,
            ),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: C.border)),
            ),
            child: Row(
              children: [
                Btn('Hapus tugas', kind: BtnKind.danger, onPressed: _delete),
                const Spacer(),
                Btn('Edit tugas', onPressed: _edit),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _dueText(DateTime? d) {
    if (d == null) return 'Tanpa deadline';
    final n = daysFromToday(d);
    final rel = n == 0
        ? 'hari ini'
        : n == 1
        ? 'besok'
        : n > 0
        ? '$n hari lagi'
        : 'terlambat ${-n} hari';
    return '${longDate(d)} · $rel';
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
                  surfaceTintColor: const WidgetStatePropertyAll(C.clear),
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
                          ? const BorderSide(color: C.text, width: 2)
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
  const _Timeline(this.items);
  final List<Checkin> items;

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
                  Avatar(c.authorName, size: 30),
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
                      Text('Progres ${c.progress}%', style: T.small),
                      if (c.note.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(c.note, style: T.body.copyWith(fontSize: 14)),
                      ],
                      if (c.coordinatorNote.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Koordinator: ${c.coordinatorNote}',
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
      scope.home.refresh().ignore();
      await widget.onChanged();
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
              const Icon(Icons.flag_outlined, size: 16, color: C.warning),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  ack ? 'Hambatan sedang ditindaklanjuti' : 'Hambatan terbuka',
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
            FieldLabel('Tanggapan untuk ${c.authorName}'),
            TextField(
              controller: _note,
              style: T.body,
              decoration: const InputDecoration(
                hintText: 'Contoh: file sudah kukirim di chat',
              ),
            ),
            const SizedBox(height: S.s3),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: S.s2,
              runSpacing: S.s2,
              children: [
                if (!ack)
                  Btn(
                    'Ditindaklanjuti',
                    busy: _busy == 'acknowledged',
                    onPressed: () => _set('acknowledged'),
                  ),
                Btn(
                  'Selesaikan hambatan',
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
    required this.onSaved,
  });
  final String workspaceId, taskId;
  final int initial;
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

  @override
  void dispose() {
    _note.dispose();
    _blocker.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_hasBlocker && _blocker.text.trim().isEmpty) {
      setState(
        () => _error = 'Tulis hambatannya supaya koordinator bisa bantu.',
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
      scope.home.refresh().ignore();
      await widget.onSaved();
      if (mounted) setState(() => _hasBlocker = false);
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
            Expanded(child: Text('Isi check-in', style: T.bodyStrong)),
            Text('${_progress.round()}%', style: T.bodyStrong),
          ],
        ),
        Slider(
          value: _progress,
          max: 100,
          divisions: 20,
          label: '${_progress.round()}%',
          semanticFormatterCallback: (v) => 'Progres ${v.round()} persen',
          onChanged: (v) => setState(() => _progress = v),
        ),
        Wrap(
          spacing: S.s2,
          runSpacing: S.s1,
          children: [
            for (final pct in const [0, 25, 50, 75, 100])
              ChoiceChip(
                label: Text('$pct%'),
                selected: _progress.round() == pct,
                selectedColor: C.accentSubtle,
                backgroundColor: C.surface,
                labelStyle: T.smallStrong.copyWith(
                  color: _progress.round() == pct ? C.accentText : C.text,
                ),
                side: BorderSide(
                  color: _progress.round() == pct ? C.primary : C.border,
                ),
                showCheckmark: false,
                onSelected: (_) => setState(() => _progress = pct.toDouble()),
              ),
          ],
        ),
        const SizedBox(height: S.s3),
        const FieldLabel('Catatan progres'),
        TextField(
          controller: _note,
          style: T.body,
          decoration: const InputDecoration(
            hintText: 'Apa yang sudah dikerjakan?',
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
            title: Text('Ada hambatan, butuh bantuan', style: T.body),
          ),
        ),
        if (_hasBlocker) ...[
          const FieldLabel('Hambatannya apa?'),
          TextField(
            controller: _blocker,
            style: T.body,
            decoration: const InputDecoration(
              hintText: 'Contoh: butuh akses dataset',
            ),
          ),
          const SizedBox(height: S.s3),
        ],
        if (_error != null) ...[
          Text(_error!, style: T.small.copyWith(color: C.danger)),
          const SizedBox(height: S.s2),
        ],
        Align(
          alignment: Alignment.centerRight,
          child: Btn(
            'Kirim check-in',
            kind: BtnKind.primary,
            busy: _busy,
            onPressed: _submit,
          ),
        ),
      ],
    ),
  );
}
