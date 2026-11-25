import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../shared/ui.dart';

/// F-04. Mengembalikan id workspace baru setelah link undangan ditawarkan.
Future<String?> showCreateWorkspace(BuildContext context) async {
  final w = await showCooraDialog<Workspace>(
    context,
    title: 'Buat workspace',
    builder: (_) => const _CreateWorkspace(),
  );
  if (w == null || !context.mounted) return w?.id;
  await showInvite(context, w, justCreated: true);
  return w.id;
}

class _CreateWorkspace extends StatefulWidget {
  const _CreateWorkspace();
  @override
  State<_CreateWorkspace> createState() => _CreateWorkspaceState();
}

class _CreateWorkspaceState extends State<_CreateWorkspace> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _desc = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final scope = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final w = await scope.session.api.createWorkspace(
        _name.text.trim(),
        _desc.text.trim(),
      );
      await scope.home.refresh();
      if (mounted) Navigator.of(context).pop(w);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FieldLabel('Nama workspace'),
        TextFormField(
          controller: _name,
          autofocus: true,
          maxLength: 80,
          style: T.body,
          decoration: const InputDecoration(
            hintText: 'Contoh: RPL Kelompok 3',
            counterText: '',
          ),
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Nama workspace wajib diisi.' : null,
          onFieldSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: S.s4),
        const FieldLabel('Deskripsi (opsional)'),
        TextFormField(
          controller: _desc,
          maxLength: 200,
          style: T.body,
          decoration: const InputDecoration(
            hintText: 'Mata kuliah atau proyeknya',
            counterText: '',
          ),
          onFieldSubmitted: (_) => _submit(),
        ),
        if (_error != null) ...[
          const SizedBox(height: S.s3),
          Text(_error!, style: T.small.copyWith(color: C.danger)),
        ],
        const SizedBox(height: S.s5),
        Align(
          alignment: Alignment.centerRight,
          child: Btn(
            'Buat workspace',
            kind: BtnKind.primary,
            busy: _busy,
            onPressed: _submit,
          ),
        ),
      ],
    ),
  );
}

/// F-05. Token hanya dikembalikan sekali, jadi link dibuat atas tindakan pengguna.
/// [justCreated] dipakai tepat setelah workspace dibuat: link 3 hari langsung dibuat.
Future<void> showInvite(
  BuildContext context,
  Workspace w, {
  bool justCreated = false,
}) => showCooraDialog<void>(
  context,
  title: justCreated ? 'Workspace siap, undang anggota' : 'Undang anggota',
  builder: (_) => _Invite(w: w, justCreated: justCreated),
);

class _Invite extends StatefulWidget {
  const _Invite({required this.w, this.justCreated = false});
  final Workspace w;
  final bool justCreated;
  @override
  State<_Invite> createState() => _InviteState();
}

class _InviteState extends State<_Invite> {
  static const _durations = [
    (24, '1 hari'),
    (72, '3 hari'),
    (168, '7 hari'),
    (720, '30 hari'),
  ];

  int _hours = 72;
  String? _link;
  String? _error;
  bool _copied = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.justCreated) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _create());
    }
  }

  // Tiap panggilan menambah undangan aktif di server.
  Future<void> _create() async {
    final scope = AppScope.of(context);
    setState(() {
      _error = null;
      _copied = false;
      _busy = true;
    });
    try {
      final token = await scope.session.api.createInvite(
        widget.w.id,
        hours: _hours,
      );
      final q = Uri(queryParameters: {'token': token}).query;
      if (mounted) {
        setState(() {
          _link = '${web.window.location.origin}/undangan?$q';
          _busy = false;
        });
      }
      await scope.home.refresh();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _busy = false;
        });
      }
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _link!));
    if (mounted) setState(() => _copied = true);
  }

  void _shareWhatsApp() {
    final text = Uri.encodeComponent(
      'Gabung ke workspace "${widget.w.name}" di Coora: $_link',
    );
    web.window.open('https://wa.me/?text=$text', '_blank');
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_error!, style: T.body.copyWith(color: C.danger)),
          const SizedBox(height: S.s4),
          Btn('Coba lagi', onPressed: _create),
        ],
      );
    }
    final link = _link;
    final expiry = _durations.firstWhere((d) => d.$1 == _hours).$2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.justCreated
              ? '${widget.w.name} sudah dibuat. Bagikan link ini ke grup kelompokmu supaya anggota bisa bergabung.'
              : 'Siapa pun yang punya link ini bisa bergabung selama link masih berlaku. Bagikan ke grup kelompokmu saja.',
          style: T.body.copyWith(color: C.textSecondary),
        ),
        const SizedBox(height: S.s4),
        if (link == null && !widget.justCreated) ...[
          const FieldLabel('Berlaku selama'),
          Wrap(
            spacing: S.s2,
            runSpacing: S.s2,
            children: [
              for (final (h, label) in _durations)
                ChoicePill(
                  label: label,
                  selected: _hours == h,
                  onTap: () => setState(() => _hours = h),
                ),
            ],
          ),
          const SizedBox(height: S.s4),
          Btn(
            'Buat link undangan',
            kind: BtnKind.primary,
            expand: true,
            busy: _busy,
            onPressed: _create,
          ),
        ] else if (link == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: S.s3),
            child: DelayedSpinner(),
          )
        else ...[
          FieldLabel('Link undangan, berlaku $expiry'),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  key: ValueKey(link),
                  initialValue: link,
                  readOnly: true,
                  style: T.small.copyWith(color: C.text),
                ),
              ),
              const SizedBox(width: S.s2),
              Btn(
                _copied ? 'Tersalin' : 'Salin link',
                kind: BtnKind.primary,
                icon: _copied ? Icons.check : Icons.copy,
                onPressed: _copy,
              ),
            ],
          ),
          const SizedBox(height: S.s3),
          Row(
            children: [
              Btn(
                'Bagikan ke WhatsApp',
                icon: Icons.share_outlined,
                onPressed: _shareWhatsApp,
              ),
              const Spacer(),
              if (widget.justCreated)
                Btn(
                  'Buka workspace',
                  kind: BtnKind.ghost,
                  onPressed: () => Navigator.of(context).pop(),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// F-06. Halaman izin Google dibuka di tab baru, tidak boleh di iframe.
Future<void> connectGoogle(BuildContext context) async {
  final scope = AppScope.of(context);
  // Tab dibuka sebelum await: setelahnya browser bisa menganggapnya popup.
  final tab = demoMode ? null : web.window.open('', '_blank');
  try {
    final url = await scope.session.api.googleAuthUrl();
    if (tab != null) tab.location.href = url;
    await scope.home.refresh();
    if (context.mounted && demoMode) {
      toast(context, 'Google terhubung (simulasi).');
    }
  } catch (e) {
    tab?.close();
    if (context.mounted) toast(context, errorText(e));
  }
}

/// F-07 dan tombol "Tugas baru".
Future<Task?> showTaskForm(
  BuildContext context, {
  required String workspaceId,
  required List<Member> members,
  Task? task,
  TaskStatus status = TaskStatus.notStarted,
}) => showCooraDialog<Task>(
  context,
  title: task == null ? 'Tugas baru' : 'Edit tugas',
  builder: (_) => _TaskForm(
    workspaceId: workspaceId,
    members: members,
    task: task,
    status: status,
  ),
);

class _TaskForm extends StatefulWidget {
  const _TaskForm({
    required this.workspaceId,
    required this.members,
    this.task,
    required this.status,
  });
  final String workspaceId;
  final List<Member> members;
  final Task? task;
  final TaskStatus status;
  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.task?.title);
  late final _desc = TextEditingController(text: widget.task?.description);
  late String? _assignee = widget.task?.assigneeId;
  late DateTime? _due = widget.task?.dueAt;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _title.addListener(_changed);
    _desc.addListener(_changed);
  }

  void _changed() => setState(() {});

  /// Tugas baru selalu bisa dibuat; tugas lama hanya disimpan bila berubah.
  bool get _dirty {
    final t = widget.task;
    if (t == null) return true;
    return _title.text.trim() != t.title ||
        _desc.text.trim() != t.description ||
        _assignee != t.assigneeId ||
        _due != t.dueAt;
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _due ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
      helpText: 'Pilih deadline',
      cancelText: 'Batal',
      confirmText: 'Pilih',
    );
    if (d != null) {
      final prev = _due;
      setState(
        () => _due = DateTime(
          d.year,
          d.month,
          d.day,
          prev?.hour ?? 23,
          prev?.minute ?? 59,
        ),
      );
    }
  }

  Future<void> _pickTime() async {
    final base = _due ?? DateTime.now();
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _due?.hour ?? 23,
        minute: _due?.minute ?? 59,
      ),
      helpText: 'Jam deadline',
      cancelText: 'Batal',
      confirmText: 'Pilih',
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t != null) {
      setState(
        () =>
            _due = DateTime(base.year, base.month, base.day, t.hour, t.minute),
      );
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final scope = AppScope.of(context);
    final api = scope.session.api;
    final t = widget.task;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = t == null
          ? await api.createTask(
              widget.workspaceId,
              title: _title.text.trim(),
              description: _desc.text.trim(),
              assigneeId: _assignee,
              dueAt: _due,
              status: widget.status,
            )
          : await api.updateTask(
              widget.workspaceId,
              t,
              title: _title.text.trim(),
              description: _desc.text.trim(),
              assigneeId: _assignee,
              clearAssignee: _assignee == null && t.assigneeId != null,
              dueAt: _due,
              clearDueAt: _due == null && t.dueAt != null,
            );
      scope.home.refresh().ignore();
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FieldLabel('Judul tugas'),
        TextFormField(
          controller: _title,
          autofocus: true,
          maxLength: 160,
          style: T.body,
          decoration: const InputDecoration(
            hintText: 'Contoh: Susun ERD awal',
            counterText: '',
          ),
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Judul tugas wajib diisi.' : null,
        ),
        const SizedBox(height: S.s4),
        const FieldLabel('Pemilik'),
        DropdownButtonFormField<String?>(
          initialValue: _assignee,
          style: T.body,
          dropdownColor: C.surface,
          borderRadius: BorderRadius.circular(S.rMd),
          elevation: 2,
          menuMaxHeight: 320,
          icon: const Icon(Icons.expand_more, size: 20, color: C.icon),
          items: [
            const DropdownMenuItem(
              value: null,
              child: Text('Belum ada pemilik'),
            ),
            for (final m in widget.members)
              DropdownMenuItem(
                value: m.userId,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Avatar(m.displayName, size: 22),
                    const SizedBox(width: S.s2),
                    Flexible(
                      child: Text(
                        m.displayName,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: S.s2),
                    Text(
                      m.role == 'owner' ? 'Koordinator' : 'Anggota',
                      style: T.small,
                    ),
                  ],
                ),
              ),
          ],
          onChanged: (v) => setState(() => _assignee = v),
        ),
        const SizedBox(height: S.s4),
        const FieldLabel('Deadline'),
        Row(
          children: [
            Expanded(
              child: Btn(
                _due == null ? 'Pilih tanggal' : longDate(_due!),
                icon: Icons.calendar_today_outlined,
                expand: true,
                onPressed: _pick,
              ),
            ),
            if (_due != null) ...[
              const SizedBox(width: S.s2),
              Btn(
                'Pukul ${hhmm(_due!)}',
                icon: Icons.schedule,
                onPressed: _pickTime,
              ),
              const SizedBox(width: S.s1),
              IconBtn(
                Icons.close,
                label: 'Hapus deadline',
                onTap: () => setState(() => _due = null),
              ),
            ],
          ],
        ),
        const SizedBox(height: S.s4),
        const FieldLabel('Catatan (opsional)'),
        TextFormField(
          controller: _desc,
          minLines: 2,
          maxLines: 4,
          style: T.body,
          decoration: const InputDecoration(
            hintText: 'Hal yang perlu diketahui pemilik tugas',
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: S.s3),
          Text(_error!, style: T.small.copyWith(color: C.danger)),
        ],
        const SizedBox(height: S.s5),
        Align(
          alignment: Alignment.centerRight,
          child: Btn(
            widget.task == null ? 'Buat tugas' : 'Simpan perubahan',
            kind: BtnKind.primary,
            busy: _busy,
            onPressed: _dirty ? _submit : null,
          ),
        ),
      ],
    ),
  );
}
