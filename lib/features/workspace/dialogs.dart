import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../core/session.dart';
import '../../core/web_media.dart';
import '../../shared/ui.dart';

/// F-04. Mengembalikan id workspace baru setelah link undangan ditawarkan.
Future<String?> showCreateWorkspace(BuildContext context) async {
  final w = await showCooraDialog<Workspace>(
    context,
    title: tr('Buat workspace', 'Create workspace'),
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
    if (_busy) return;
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
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route?.isCurrent ?? false) {
        Navigator.of(context).pop(w);
      }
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
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldLabel(tr('Nama workspace', 'Workspace name')),
          TextFormField(
            controller: _name,
            enabled: !_busy,
            autofocus: allowAutofocus,
            maxLength: 80,
            style: T.body,
            decoration: InputDecoration(
              hintText: tr('Contoh: RPL Kelompok 3', 'Example: SE Group 3'),
              counterText: '',
            ),
            validator: (v) => (v ?? '').trim().isEmpty
                ? tr('Nama workspace wajib diisi.', 'Workspace name is required.')
                : null,
            onFieldSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: S.s4),
          FieldLabel(tr('Deskripsi (opsional)', 'Description (optional)')),
          TextFormField(
            controller: _desc,
            enabled: !_busy,
            maxLength: 200,
            style: T.body,
            decoration: InputDecoration(
              hintText: tr(
                'Mata kuliah atau proyeknya',
                'Course or project details',
              ),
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
              tr('Buat workspace', 'Create workspace'),
              kind: BtnKind.primary,
              icon: Icons.add,
              busy: _busy,
              onPressed: _submit,
            ),
          ),
        ],
      ),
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
  title: justCreated
      ? tr('Workspace siap, undang anggota', 'Workspace ready, invite members')
      : tr('Undang anggota', 'Invite members'),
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
  List<(int, String)> get _durations => [
    (24, tr('1 hari', '1 day')),
    (72, tr('3 hari', '3 days')),
    (168, tr('7 hari', '7 days')),
    (720, tr('30 hari', '30 days')),
  ];

  int _hours = 72;
  String? _link;
  DateTime? _expiresAt;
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
      final created = await scope.session.api.createInvite(
        widget.w.id,
        hours: _hours,
      );
      final q = Uri(queryParameters: {'token': created.token}).query;
      if (mounted) {
        setState(() {
          _link = '${web.window.location.origin}/invite?$q';
          _expiresAt = created.expiresAt;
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
      tr(
        'Gabung ke workspace "${widget.w.name}" di Coora: $_link',
        'Join workspace "${widget.w.name}" on Coora: $_link',
      ),
    );
    openExternalTab('https://wa.me/?text=$text');
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_error!, style: T.body.copyWith(color: C.danger)),
          const SizedBox(height: S.s4),
          Btn(tr('Coba lagi', 'Try again'), onPressed: _create),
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
              ? tr(
                  '${widget.w.name} sudah dibuat. Bagikan link ini ke grup kelompokmu supaya anggota bisa bergabung.',
                  '${widget.w.name} has been created. Share this link with your group so members can join.',
                )
              : tr(
                  'Siapa pun yang punya link ini bisa bergabung selama link masih berlaku. Bagikan ke grup kelompokmu saja.',
                  'Anyone with this link can join while it is active. Share only with your group.',
                ),
          style: T.body.copyWith(color: C.textSecondary),
        ),
        const SizedBox(height: S.s4),
        if (link == null && !widget.justCreated) ...[
          FieldLabel(tr('Berlaku selama', 'Valid for')),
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
            tr('Buat link undangan', 'Create invite link'),
            kind: BtnKind.primary,
            icon: Icons.add,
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
          FieldLabel(
            _expiresAt != null
                ? tr(
                    'Link undangan, berlaku sampai ${longDate(_expiresAt!)}, ${hhmm(_expiresAt!)}',
                    'Invite link, valid until ${longDate(_expiresAt!)}, ${hhmm(_expiresAt!)}',
                  )
                : tr(
                    'Link undangan, berlaku $expiry',
                    'Invite link, valid for $expiry',
                  ),
          ),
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
                _copied ? tr('Tersalin', 'Copied') : tr('Salin link', 'Copy link'),
                kind: BtnKind.primary,
                icon: _copied ? Icons.check : Icons.copy,
                onPressed: _copy,
              ),
            ],
          ),
          const SizedBox(height: S.s2),
          Text(
            tr(
              'Link ini bisa dipakai berkali-kali oleh anggota kelompok selama masa berlaku aktif (bisa dicabut kapan saja di Pengaturan workspace).',
              'This link can be used multiple times by group members while active (you can revoke it anytime in Workspace settings).',
            ),
            style: T.small,
          ),
          const SizedBox(height: S.s3),
          Row(
            children: [
              Btn(
                tr('Bagikan ke WhatsApp', 'Share to WhatsApp'),
                icon: Icons.share_outlined,
                onPressed: _shareWhatsApp,
              ),
              const Spacer(),
              if (widget.justCreated)
                Btn(
                  tr('Buka workspace', 'Open workspace'),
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

/// F-06. Halaman izin Google dibuka di tab baru di desktop, atau redirect langsung di mobile.
Future<void> connectGoogle(BuildContext context) async {
  final scope = AppScope.of(context);
  try {
    saveSessionStorage(
      'coora.drive_return',
      GoRouterState.of(context).uri.toString(),
    );
  } catch (_) {}
  final isMobile =
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;
  // Tab dibuka sebelum await di desktop: setelahnya browser bisa menganggapnya popup.
  // Di mobile Safari/Chrome, window.open kosong diblokir atau menangguhkan tab asal.
  final tab = (demoMode || isMobile) ? null : web.window.open('', '_blank');
  try {
    final url = await scope.session.api.googleAuthUrl();
    if (tab != null) {
      tab.location.href = url;
    } else if (!demoMode) {
      assignBrowserLocation(url);
    }
    await scope.home.refresh();
    if (context.mounted && demoMode) {
      toast(context, tr('Google terhubung (simulasi).', 'Google connected (demo).'));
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
  String? ownerId,
  Task? task,
  TaskStatus status = TaskStatus.notStarted,
}) => showCooraDialog<Task>(
  context,
  title: task == null
      ? tr('Tugas baru', 'New task')
      : tr('Edit tugas', 'Edit task'),
  builder: (_) => _TaskForm(
    workspaceId: workspaceId,
    members: members,
    ownerId: ownerId,
    task: task,
    status: status,
  ),
);

class _TaskForm extends StatefulWidget {
  const _TaskForm({
    required this.workspaceId,
    required this.members,
    this.ownerId,
    this.task,
    required this.status,
  });
  final String workspaceId;
  final List<Member> members;
  final String? ownerId;
  final Task? task;
  final TaskStatus status;
  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  final _form = GlobalKey<FormState>();
  final _ownerSearch = TextEditingController();
  late final _title = TextEditingController(text: widget.task?.title);
  late final _desc = TextEditingController(text: widget.task?.description);
  late String? _assignee = widget.task?.assigneeId;
  late DateTime? _due = widget.task?.dueAt;
  bool _ownerOpen = false;
  String _ownerQuery = '';
  bool _busy = false;
  String? _error;

  List<Member> _sortedMembers(String? myUserId) {
    final ownerId = widget.ownerId;
    final list = List<Member>.from(widget.members);
    int rank(Member m) {
      if (myUserId != null && m.userId == myUserId) return 0;
      if (ownerId != null && m.userId == ownerId) return 1;
      if (m.role == 'owner') return 2;
      return 3;
    }

    list.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      final byName = a.displayName.toLowerCase().compareTo(
        b.displayName.toLowerCase(),
      );
      if (byName != 0) return byName;
      return a.userId.compareTo(b.userId);
    });
    return list;
  }

  void _selectOwner(String? userId) {
    _ownerSearch.clear();
    setState(() {
      _assignee = userId;
      _ownerOpen = false;
      _ownerQuery = '';
    });
  }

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
    _ownerSearch.dispose();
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
      helpText: tr('Pilih deadline', 'Select deadline'),
      cancelText: tr('Batal', 'Cancel'),
      confirmText: tr('Pilih', 'Select'),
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
      helpText: tr('Jam deadline', 'Deadline time'),
      cancelText: tr('Batal', 'Cancel'),
      confirmText: tr('Pilih', 'Select'),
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
    if (_busy) return;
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
      upsertCachedTask(saved);
      invalidateWorkspaceCache(widget.workspaceId);
      unawaited(
        scope.home.refresh().catchError((_) => HomeData.fromJson(const {})),
      );
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route?.isCurrent ?? false) {
        Navigator.of(context).pop(saved);
      }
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
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final me = session.user;
    final myAvatar = me?.avatarUrl ?? '';
    String avatarFor(Member m) =>
        me != null && m.userId == me.id && myAvatar.isNotEmpty
        ? myAvatar
        : m.avatarUrl;
    final sortedMembers = _sortedMembers(me?.id);
    final selectedMember = _assignee == null
        ? null
        : sortedMembers.where((m) => m.userId == _assignee).firstOrNull;
    final query = _ownerQuery.trim().toLowerCase();
    final filteredMembers = query.isEmpty
        ? sortedMembers
        : sortedMembers.where((m) {
            final name = m.displayName.toLowerCase();
            final username = m.username.toLowerCase();
            final handle = m.username.isNotEmpty
                ? '@$username'
                : accountHandle(m.email).toLowerCase();
            final email = m.email.toLowerCase();
            return name.contains(query) ||
                username.contains(query) ||
                handle.contains(query) ||
                email.contains(query);
          }).toList();
    final showUnassigned =
        query.isEmpty ||
        'unassigned'.startsWith(query) ||
        'belum ada pemilik'.startsWith(query) ||
        'tanpa pemilik'.startsWith(query) ||
        (query.length >= 3 &&
            ('unassigned'.contains(query) ||
                'belum ada pemilik'.contains(query) ||
                'tanpa pemilik'.contains(query)));

    return PopScope(
      canPop: !_busy,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FieldLabel(tr('Judul tugas', 'Task title')),
            TextFormField(
              controller: _title,
              enabled: !_busy,
              autofocus: allowAutofocus,
              maxLength: 160,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              style: T.body,
              decoration: InputDecoration(
                hintText: tr(
                  'Contoh: Susun ERD awal',
                  'Example: Draft initial ERD',
                ),
                counterText: '',
              ),
              validator: (v) => (v ?? '').trim().isEmpty
                  ? tr('Judul tugas wajib diisi.', 'Task title is required.')
                  : null,
            ),
          const SizedBox(height: S.s4),
          FieldLabel(tr('Pemilik', 'Owner')),
          InkWell(
            borderRadius: BorderRadius.circular(S.rMd),
            onTap: _busy
                ? null
                : () => setState(() => _ownerOpen = !_ownerOpen),
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: C.surface,
                borderRadius: BorderRadius.circular(S.rMd),
                border: Border.all(
                  color: _ownerOpen ? C.primary : C.border,
                  width: _ownerOpen ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  if (selectedMember == null)
                    Expanded(
                      child: Text(
                        tr('Belum ada pemilik', 'Unassigned'),
                        style: T.body,
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  else ...[
                    Avatar(
                      selectedMember.displayName,
                      size: 22,
                      url: avatarFor(selectedMember),
                    ),
                    const SizedBox(width: S.s2),
                    Expanded(
                      child: Text(
                        selectedMember.displayName,
                        style: T.body,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: S.s2),
                    Text(
                      workspaceRoleLabel(selectedMember, widget.ownerId),
                      style: T.small,
                    ),
                  ],
                  const SizedBox(width: S.s2),
                  Icon(
                    _ownerOpen ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: C.icon,
                  ),
                ],
              ),
            ),
          ),
          if (_ownerOpen) ...[
            const SizedBox(height: S.s2),
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              decoration: BoxDecoration(
                color: C.surface,
                borderRadius: BorderRadius.circular(S.rMd),
                border: Border.all(color: C.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(S.s2),
                    child: TextField(
                      controller: _ownerSearch,
                      enabled: !_busy,
                      onChanged: (v) => setState(() => _ownerQuery = v),
                      style: T.small.copyWith(color: C.text),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        prefixIcon: const Icon(Icons.search, size: 16),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        hintText: tr(
                          'Cari nama atau @username...',
                          'Search name or @username...',
                        ),
                        suffixIcon: _ownerQuery.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close, size: 16),
                                tooltip: tr('Hapus pencarian', 'Clear search'),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                onPressed: () {
                                  _ownerSearch.clear();
                                  setState(() => _ownerQuery = '');
                                },
                              ),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showUnassigned)
                            _OwnerPickerRow(
                              selected: _assignee == null,
                              onTap: () => _selectOwner(null),
                              child: Expanded(
                                child: Text(
                                  tr('Belum ada pemilik', 'Unassigned'),
                                  style: T.body.copyWith(
                                    fontWeight: _assignee == null
                                        ? FontWeight.w600
                                        : null,
                                    color: _assignee == null
                                        ? C.primaryText
                                        : C.text,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          for (final m in filteredMembers)
                            _OwnerPickerRow(
                              selected: _assignee == m.userId,
                              onTap: () => _selectOwner(m.userId),
                              child: Expanded(
                                child: Row(
                                  children: [
                                    Avatar(
                                      m.displayName,
                                      size: 22,
                                      url: avatarFor(m),
                                    ),
                                    const SizedBox(width: S.s2),
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              m.displayName,
                                              style: T.body.copyWith(
                                                fontWeight: _assignee == m.userId
                                                    ? FontWeight.w600
                                                    : null,
                                                color: _assignee == m.userId
                                                    ? C.primaryText
                                                    : C.text,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (me != null && m.userId == me.id) ...[
                                            const SizedBox(width: S.s1),
                                            Text(
                                              tr('(Kamu)', '(You)'),
                                              style: T.small.copyWith(
                                                color: C.primaryText,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: S.s2),
                                    Text(
                                      workspaceRoleLabel(m, widget.ownerId),
                                      style: T.small,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (filteredMembers.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              child: Text(
                                tr(
                                  'Tidak ada anggota cocok',
                                  'No matching members',
                                ),
                                style: T.small.copyWith(color: C.textSecondary),
                                textAlign: TextAlign.center,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        const SizedBox(height: S.s4),
        FieldLabel(tr('Deadline', 'Deadline')),
        Row(
          children: [
            Expanded(
              child: Btn(
                _due == null ? tr('Pilih tanggal', 'Pick date') : longDate(_due!),
                icon: Icons.calendar_today_outlined,
                expand: true,
                onPressed: _busy ? null : _pick,
              ),
            ),
            if (_due != null) ...[
              const SizedBox(width: S.s2),
              Btn(
                tr('Pukul ${hhmm(_due!)}', 'At ${hhmm(_due!)}'),
                icon: Icons.schedule,
                onPressed: _busy ? null : _pickTime,
              ),
              const SizedBox(width: S.s1),
              IconBtn(
                Icons.close,
                label: tr('Hapus deadline', 'Clear deadline'),
                onTap: () {
                  if (!_busy) setState(() => _due = null);
                },
              ),
            ],
          ],
        ),
        const SizedBox(height: S.s4),
        FieldLabel(tr('Catatan (opsional)', 'Notes (optional)')),
        TextFormField(
          controller: _desc,
          enabled: !_busy,
          minLines: 2,
          maxLines: 4,
          style: T.body,
          decoration: InputDecoration(
            hintText: tr(
              'Hal yang perlu diketahui pemilik tugas',
              'Anything the task owner needs to know',
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: S.s3),
          Text(_error!, style: T.small.copyWith(color: C.danger)),
        ],
        const SizedBox(height: S.s5),
        Align(
          alignment: Alignment.centerRight,
          child: ListenableBuilder(
            listenable: Listenable.merge([_title, _desc]),
            builder: (context, _) => Btn(
              _busy
                  ? tr('Menyimpan...', 'Saving...')
                  : (widget.task == null
                      ? tr('Buat tugas', 'Create task')
                      : tr('Simpan perubahan', 'Save changes')),
              kind: BtnKind.primary,
              icon: widget.task == null ? Icons.add : null,
              busy: _busy,
              onPressed: _dirty ? _submit : null,
            ),
          ),
        ),
      ],
    ),
  ),
  );
  }
}

class _OwnerPickerRow extends StatelessWidget {
  const _OwnerPickerRow({
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      color: selected ? C.accentSubtle : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          child,
          if (selected) ...[
            const SizedBox(width: S.s2),
            Icon(Icons.check, size: 18, color: C.primary),
          ],
        ],
      ),
    ),
  );
}
