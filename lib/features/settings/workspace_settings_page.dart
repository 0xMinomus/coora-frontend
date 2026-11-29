import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../core/web_media.dart';
import '../../shared/image_crop_dialog.dart';
import '../../shared/ui.dart';
import '../workspace/dialogs.dart';
import '../workspace/workspace_frame.dart';

/// F-21 dan F-21c: pengaturan workspace, anggota, dan undangan.
class WorkspaceSettingsPage extends StatelessWidget {
  const WorkspaceSettingsPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => WorkspaceFrame(
    id: id,
    builder: (context, w, members, reload) =>
        _Settings(w: w, members: members, reload: reload),
  );
}

class _Settings extends StatefulWidget {
  const _Settings({
    required this.w,
    required this.members,
    required this.reload,
  });
  final Workspace w;
  final List<Member> members;
  final VoidCallback reload;
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late final _name = TextEditingController(text: widget.w.name);
  late final _desc = TextEditingController(text: widget.w.description);
  late String _avatarUrl = widget.w.avatarUrl;
  final _form = GlobalKey<FormState>();
  bool _saving = false, _photoBusy = false;

  // Workspace bisa berisi puluhan anggota: tampilkan sebagian dulu, sisanya
  // lewat "Tampilkan lebih banyak" supaya halaman Manage tidak memanjang.
  static const _memberInitial = 10;
  static const _memberStep = 20;
  int _memberShown = _memberInitial;
  List<Invitation>? _invites;

  CooraApi get _api => AppScope.of(context).session.api;
  bool get _canManage => widget.w.isOwner;
  String? get _ownerId => resolveWorkspaceOwnerId(widget.w, widget.members);
  bool _isMeOwner(String? me) => me != null && me == _ownerId;

  /// Tombol simpan hanya aktif bila isian berbeda dari data tersimpan.
  bool get _dirty =>
      _name.text.trim() != widget.w.name ||
      _desc.text.trim() != widget.w.description ||
      _avatarUrl != widget.w.avatarUrl;

  @override
  void initState() {
    super.initState();
    if (_canManage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadInvites();
      });
    }
  }

  @override
  void didUpdateWidget(covariant _Settings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.w.id != widget.w.id) {
      _name.text = widget.w.name;
      _desc.text = widget.w.description;
      _avatarUrl = widget.w.avatarUrl;
    } else if (oldWidget.w.avatarUrl != widget.w.avatarUrl &&
        _avatarUrl == oldWidget.w.avatarUrl) {
      _avatarUrl = widget.w.avatarUrl;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _loadInvites() async {
    try {
      final l = await _api.invitations(widget.w.id);
      if (mounted) {
        setState(() => _invites = l.where((i) => i.isActive).toList());
      }
    } on ApiError {
      if (mounted) setState(() => _invites = const []);
    }
  }

  Future<void> _pickGroupPhoto() async {
    if (_photoBusy || !_canManage) return;
    setState(() => _photoBusy = true);
    try {
      final raw = await pickRawImageData();
      if (raw == null || !mounted) return;
      final dataUrl = await showImageCropDialog(
        context,
        image: raw,
        circular: false,
        outputSize: 128,
        quality: 0.78,
      );
      if (dataUrl != null && mounted) {
        setState(() => _avatarUrl = dataUrl);
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final home = AppScope.of(context).home;
    setState(() => _saving = true);
    try {
      await _api.updateWorkspace(
        widget.w.id,
        _name.text.trim(),
        encodeWorkspaceMeta(_desc.text.trim(), _avatarUrl),
      );
      invalidateWorkspaceCache(widget.w.id, includeFrame: true);
      await home.refresh();
      if (mounted) {
        toast(context, tr('Perubahan disimpan.', 'Changes saved.'));
        widget.reload();
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _revoke(Invitation i) async {
    try {
      await _api.revokeInvite(widget.w.id, i.id);
      await _loadInvites();
      if (mounted) toast(context, tr('Link undangan dicabut.', 'Invite link revoked.'));
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _setRole(Member m, String role) async {
    final me = AppScope.of(context).session.user?.id;
    final ownerId = _ownerId;
    if (m.userId == ownerId) {
      toast(
        context,
        tr('Peran Owner tidak dapat diturunkan.', 'Owner role cannot be demoted.'),
      );
      return;
    }
    if (role == 'member' &&
        !canDemoteMember(actorId: me, ownerId: ownerId, target: m)) {
      toast(
        context,
        tr(
          'Hanya Owner yang dapat menurunkan koordinator.',
          'Only the Owner can demote coordinators.',
        ),
      );
      return;
    }
    if (role == 'member' &&
        widget.members.where((x) => x.role == 'owner').length <= 1) {
      toast(
        context,
        tr(
          'Workspace harus punya minimal satu koordinator.',
          'Workspace must have at least one coordinator.',
        ),
      );
      return;
    }
    try {
      await _api.updateMemberRole(widget.w.id, m.userId, role);
      invalidateWorkspaceCache(widget.w.id, includeFrame: true);
      if (mounted) widget.reload();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showCooraDialog<bool>(
        context,
        title: title,
        builder: (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(body, style: T.body),
            const SizedBox(height: S.s5),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: S.s2,
              runSpacing: S.s2,
              children: [
                Btn(
                  tr('Batal', 'Cancel'),
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
                Btn(
                  action,
                  kind: BtnKind.danger,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
              ],
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _remove(Member m) async {
    final me = AppScope.of(context).session.user?.id;
    final ownerId = _ownerId;
    final self = m.userId == me;
    final isTargetOwner = ownerId != null && m.userId == ownerId;
    if (!self &&
        !canRemoveOtherMember(
          actorId: me,
          ownerId: ownerId,
          actorIsManager: _canManage,
          target: m,
        )) {
      toast(
        context,
        isTargetOwner
            ? tr(
                'Owner workspace tidak dapat dikeluarkan.',
                'Workspace Owner cannot be removed.',
              )
            : tr(
                'Hanya Owner yang dapat mengeluarkan koordinator.',
                'Only the Owner can remove coordinators.',
              ),
      );
      return;
    }
    final home = AppScope.of(context).home;
    if (self && isTargetOwner) {
      final next = nextWorkspaceOwner(m.userId, widget.members);
      if (next == null) {
        final deleteInstead =
            await showCooraDialog<bool>(
              context,
              title: tr(
                'Tidak bisa keluar dari workspace',
                'Cannot leave workspace',
              ),
              builder: (ctx) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr(
                      'Kamu satu-satunya anggota di workspace ini. Undang anggota lain dulu jika ingin memindahkan peran Owner, atau hapus workspace ini.',
                      'You are the only member in this workspace. Invite another member to transfer Owner role, or delete this workspace.',
                    ),
                    style: T.body,
                  ),
                  const SizedBox(height: S.s5),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: S.s2,
                    runSpacing: S.s2,
                    children: [
                      Btn(
                        tr('Batal', 'Cancel'),
                        onPressed: () => Navigator.of(ctx).pop(false),
                      ),
                      Btn(
                        tr('Hapus workspace', 'Delete workspace'),
                        kind: BtnKind.danger,
                        onPressed: () => Navigator.of(ctx).pop(true),
                      ),
                    ],
                  ),
                ],
              ),
            ) ==
            true;
        if (deleteInstead && mounted) await _deleteWorkspace();
        return;
      }
      final ok = await _confirm(
        tr('Keluar dari workspace?', 'Leave workspace?'),
        tr(
          'Kamu adalah Owner workspace ini. Jika keluar, peran Owner akan otomatis dipindahkan ke ${next.displayName}. Kamu perlu undangan baru untuk bergabung lagi.',
          'You are the workspace Owner. Leaving will transfer the Owner role to ${next.displayName}. You will need a new invite to rejoin.',
        ),
        tr('Keluar', 'Leave'),
      );
      if (!ok || !mounted) return;
      try {
        if (next.role != 'owner') {
          await _api.updateMemberRole(widget.w.id, next.userId, 'owner');
        }
        await _api.removeMember(widget.w.id, m.userId);
        invalidateWorkspaceCache(widget.w.id, includeFrame: true);
        await home.refresh();
        if (mounted) context.go('/');
      } catch (e) {
        if (mounted) toast(context, errorText(e));
      }
      return;
    }
    final activeInviteCount =
        (_invites ?? const <Invitation>[]).where((i) => i.isActive).length;
    final ok = await _confirm(
      self
          ? tr('Keluar dari workspace?', 'Leave workspace?')
          : tr('Keluarkan ${m.displayName}?', 'Remove ${m.displayName}?'),
      self
          ? tr(
              'Kamu perlu undangan baru untuk bergabung lagi.',
              'You will need a new invite to rejoin.',
            )
          : (activeInviteCount > 0
                ? tr(
                    '${m.displayName} tidak bisa lagi membuka workspace ini. Pengingat: masih ada $activeInviteCount link undangan terbuka — cabut link di bawah agar mantan anggota tidak bisa masuk kembali.',
                    '${m.displayName} will no longer be able to access this workspace. Reminder: ${enCount(activeInviteCount, 'active invite link')} ${activeInviteCount == 1 ? 'remains' : 'remain'} open — revoke them below so they cannot rejoin.',
                  )
                : tr(
                    '${m.displayName} tidak bisa lagi membuka workspace ini.',
                    '${m.displayName} will no longer be able to access this workspace.',
                  )),
      self ? tr('Keluar', 'Leave') : tr('Keluarkan', 'Remove'),
    );
    if (!ok || !mounted) return;
    try {
      await _api.removeMember(widget.w.id, m.userId);
      invalidateWorkspaceCache(widget.w.id, includeFrame: true);
      await home.refresh();
      if (!mounted) return;
      if (self) {
        context.go('/');
      } else {
        widget.reload();
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _deleteWorkspace() async {
    final home = AppScope.of(context).home;
    final typed = TextEditingController();
    final ok = await showCooraDialog<bool>(
      context,
      title: tr('Hapus workspace?', 'Delete workspace?'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                'Chat, tugas, jadwal, dan tautan file hilang untuk semua anggota. File di Google Drive tidak ikut terhapus.',
                'Chats, tasks, schedules, and file links will be lost for all members. Files on Google Drive will remain untouched.',
              ),
              style: T.body,
            ),
            const SizedBox(height: S.s4),
            FieldLabel(
              tr(
                'Ketik "${widget.w.name}" untuk konfirmasi',
                'Type "${widget.w.name}" to confirm',
              ),
            ),
            TextField(
              controller: typed,
              style: T.body,
              onChanged: (_) => set(() {}),
            ),
            if (typed.text.trim() == widget.w.name) ...[
              const SizedBox(height: S.s2),
              Text(
                tr(
                  'Nama cocok. Tombol hapus sekarang aktif.',
                  'Name matches. Delete button is now enabled.',
                ),
                style: T.smallStrong.copyWith(color: C.success),
              ),
            ],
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
                  tr('Hapus permanen', 'Delete permanently'),
                  kind: BtnKind.danger,
                  onPressed: typed.text.trim() == widget.w.name
                      ? () => Navigator.of(ctx).pop(true)
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 300), typed.dispose);
    if (ok != true || !mounted) return;
    try {
      await _api.deleteWorkspace(widget.w.id);
      invalidateWorkspaceCache(widget.w.id, includeFrame: true);
      await home.refresh();
      if (mounted) context.go('/');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = AppScope.of(context).session.user?.id;
    final ownerId = _ownerId;
    final isMeOwner = _isMeOwner(me);
    final info = Panel(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Info workspace', 'Workspace info'), style: T.heading),
            const SizedBox(height: S.s4),
            FieldLabel(tr('Foto profil grup', 'Group profile photo')),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ListenableBuilder(
                  listenable: _name,
                  builder: (context, _) => WorkspaceMark(
                    _name.text.trim().isEmpty
                        ? widget.w.name
                        : _name.text.trim(),
                    size: 56,
                    url: _avatarUrl,
                  ),
                ),
                const SizedBox(width: S.s3),
                if (_canManage)
                  Expanded(
                    child: Wrap(
                      spacing: S.s2,
                      runSpacing: S.s2,
                      children: [
                        ChoicePill(
                          label: tr('Default (inisial)', 'Default (initials)'),
                          selected: _avatarUrl.isEmpty,
                          onTap: () => setState(() => _avatarUrl = ''),
                        ),
                        ChoicePill(
                          label: _photoBusy
                              ? tr('Memproses...', 'Processing...')
                              : (_avatarUrl.isEmpty
                                    ? tr('Upload gambar', 'Upload image')
                                    : tr('Ganti gambar', 'Change image')),
                          selected: _avatarUrl.isNotEmpty,
                          onTap: _pickGroupPhoto,
                        ),
                      ],
                    ),
                  )
                else
                  Expanded(
                    child: Text(
                      _avatarUrl.isEmpty
                          ? tr('Memakai inisial bawaan.', 'Using default initials.')
                          : tr('Memakai foto grup kustom.', 'Using custom group photo.'),
                      style: T.small,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: S.s4),
            FieldLabel(tr('Nama workspace', 'Workspace name')),
            TextFormField(
              controller: _name,
              enabled: _canManage,
              style: T.body,
              validator: (v) => (v ?? '').trim().isEmpty
                  ? tr('Nama wajib diisi.', 'Name is required.')
                  : null,
            ),
            const SizedBox(height: S.s4),
            FieldLabel(tr('Deskripsi', 'Description')),
            TextFormField(
              controller: _desc,
              enabled: _canManage,
              style: T.body,
            ),
            const SizedBox(height: S.s1),
            Text(
              tr('Tampil di halaman undangan.', 'Shown on invite preview page.'),
              style: T.small,
            ),
            if (_canManage) ...[
              const SizedBox(height: S.s4),
              Align(
                alignment: Alignment.centerRight,
                child: ListenableBuilder(
                  listenable: Listenable.merge([_name, _desc]),
                  builder: (context, _) => Btn(
                    tr('Simpan perubahan', 'Save changes'),
                    kind: BtnKind.primary,
                    busy: _saving,
                    onPressed: _dirty ? _save : null,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    final invites = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Link undangan aktif', 'Active invite links'),
            style: T.heading,
          ),
          const SizedBox(height: S.s3),
          if (_invites == null)
            const SkeletonBar(height: 40)
          else if (_invites!.isEmpty)
            Text(
              tr('Tidak ada link aktif.', 'No active links.'),
              style: T.body.copyWith(color: C.textSecondary),
            )
          else
            for (final i in _invites!)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(
                        'Berlaku sampai ${longDate(i.expiresAt)}, ${hhmm(i.expiresAt)}',
                        'Expires on ${longDate(i.expiresAt)}, ${hhmm(i.expiresAt)}',
                      ),
                      style: T.small,
                    ),
                  ),
                  TextLink(
                    tr('Cabut link', 'Revoke link'),
                    color: C.danger,
                    onTap: () => _revoke(i),
                  ),
                ],
              ),
          const SizedBox(height: S.s3),
          Align(
            alignment: Alignment.centerRight,
            child: Btn(
              tr('Atur link', 'Manage links'),
              onPressed: () async {
                await showInvite(context, widget.w);
                await _loadInvites();
              },
            ),
          ),
        ],
      ),
    );

    final scope = AppScope.of(context);
    final people = ListenableBuilder(
      listenable: Listenable.merge([scope.onlinePresence, scope.session]),
      builder: (context, _) {
        final myAvatar = scope.session.user?.avatarUrl ?? '';
        final onlineCount = scope.onlinePresence.onlineCount(
          widget.w.id,
          widget.members.map((m) => m.userId),
        );
        // Owner, koordinator, lalu kamu tetap di atas; sisanya urutan asli.
        int rank(Member m) {
          if (ownerId != null && m.userId == ownerId) return 0;
          if (m.role == 'owner') return 1;
          if (m.userId == me) return 2;
          return 3;
        }

        final ordered = [...widget.members];
        final index = {
          for (var i = 0; i < ordered.length; i++) ordered[i].userId: i,
        };
        ordered.sort((a, b) {
          final r = rank(a) - rank(b);
          return r != 0 ? r : index[a.userId]! - index[b.userId]!;
        });
        final visibleMembers = ordered.take(_memberShown).toList();
        final hiddenMembers = ordered.length - visibleMembers.length;
        final nextMembers = hiddenMembers < _memberStep
            ? hiddenMembers
            : _memberStep;
        return Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: PanelHead(
                      tr('Anggota', 'Members'),
                      count: widget.members.length,
                    ),
                  ),
                  OnlineStatusText(online: onlineCount > 0),
                  const SizedBox(width: 4),
                  Text('($onlineCount)', style: T.small),
                ],
              ),
              const SizedBox(height: S.s3),
              for (final m in visibleMembers)
                Builder(
                  builder: (context) {
                    final isRowSelf = m.userId == me;
                    final isRowOwner = ownerId != null && m.userId == ownerId;
                    final isOnline = scope.onlinePresence.isOnline(
                      widget.w.id,
                      m.userId,
                    );
                    final rowAvatar = (isRowSelf && myAvatar.isNotEmpty)
                        ? myAvatar
                        : m.avatarUrl;
                    final rowHandle = m.username.trim().isNotEmpty
                        ? '@${m.username.trim().toLowerCase()}'
                        : accountHandle(m.email);
                    final menuItems = <Widget>[
                      if (_canManage && !isRowOwner && m.role != 'owner')
                        MenuItemButton(
                          onPressed: () => _setRole(m, 'owner'),
                          child: Text(
                            tr('Jadikan koordinator', 'Make coordinator'),
                          ),
                        ),
                      if (canDemoteMember(
                        actorId: me,
                        ownerId: ownerId,
                        target: m,
                      ))
                        MenuItemButton(
                          onPressed: () => _setRole(m, 'member'),
                          child: Text(tr('Jadikan anggota', 'Make member')),
                        ),
                      if (isRowSelf)
                        MenuItemButton(
                          onPressed: () => _remove(m),
                          child: Text(
                            tr('Keluar dari workspace', 'Leave workspace'),
                          ),
                        ),
                      if (canRemoveOtherMember(
                        actorId: me,
                        ownerId: ownerId,
                        actorIsManager: _canManage,
                        target: m,
                      ))
                        MenuItemButton(
                          onPressed: () => _remove(m),
                          child: Text(tr('Keluarkan', 'Remove')),
                        ),
                    ];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: S.s1),
                      child: Row(
                        children: [
                          Avatar(
                            m.displayName,
                            size: 32,
                            url: rowAvatar,
                            online: isOnline,
                          ),
                          const SizedBox(width: S.s3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isRowSelf
                                      ? tr(
                                          '${m.displayName} (kamu)',
                                          '${m.displayName} (you)',
                                        )
                                      : m.displayName,
                                  style: T.bodyStrong,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 2,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      rowHandle,
                                      style: T.small,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    OnlineStatusText(
                                      online: isOnline,
                                      fontSize: 11,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (isRowOwner)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: C.accentSubtle,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Owner',
                                style: T.smallStrong.copyWith(
                                  color: C.accentText,
                                ),
                              ),
                            )
                          else if (m.role == 'owner')
                            Chip2(tr('Koordinator', 'Coordinator')),
                          if (menuItems.isNotEmpty)
                            MenuAnchor(
                              menuChildren: menuItems,
                              builder: (context, c, _) => IconBtn(
                                Icons.more_horiz,
                                label: tr(
                                  'Aksi untuk ${m.displayName}',
                                  'Actions for ${m.displayName}',
                                ),
                                onTap: () => c.isOpen ? c.close() : c.open(),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              if (ordered.length > _memberInitial) ...[
                const SizedBox(height: S.s2),
                Btn(
                  hiddenMembers > 0
                      ? tr(
                          'Tampilkan $nextMembers lagi ($hiddenMembers tersisa)',
                          'Show $nextMembers more ($hiddenMembers left)',
                        )
                      : tr('Tampilkan lebih sedikit', 'Show less'),
                  kind: BtnKind.ghost,
                  icon: hiddenMembers > 0
                      ? Icons.expand_more
                      : Icons.expand_less,
                  expand: true,
                  onPressed: () => setState(
                    () => _memberShown = hiddenMembers > 0
                        ? _memberShown + _memberStep
                        : _memberInitial,
                  ),
                ),
              ],
              const SizedBox(height: S.s3),
              Container(
                padding: const EdgeInsets.all(S.s3),
                decoration: BoxDecoration(
                  color: C.canvas,
                  borderRadius: BorderRadius.circular(S.rSm),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Apa beda perannya?', 'Role permissions'),
                  style: T.smallStrong,
                ),
                const SizedBox(height: S.s1),
                Text(
                  tr(
                    'Owner: pemilik workspace. Punya semua akses koordinator, satu-satunya yang bisa menurunkan atau mengeluarkan koordinator serta menghapus workspace, tidak bisa diturunkan atau dikeluarkan, dan jika keluar peran Owner otomatis pindah ke anggota kedua.',
                    'Owner: workspace creator. Has full coordinator rights, the only one who can demote/remove coordinators or delete the workspace, cannot be removed/demoted, and if leaving, Owner passes to the next member.',
                  ),
                  style: T.small,
                ),
                const SizedBox(height: 2),
                Text(
                  tr(
                    'Koordinator: ubah info workspace, atur link undangan, dan kelola anggota biasa (tidak bisa menurunkan Owner atau koordinator lain).',
                    'Coordinator: edit workspace info, manage invite links, and manage regular members (cannot demote Owner or other coordinators).',
                  ),
                  style: T.small,
                ),
                const SizedBox(height: 2),
                Text(
                  tr(
                    'Anggota: buat dan perbarui tugas, progress, chat, voice, jadwal, dan file.',
                    'Member: create and update tasks, progress, chat, voice, schedules, and files.',
                  ),
                  style: T.small,
                ),
              ],
            ),
          ),
        ],
      ),
        );
      },
    );

    final danger = Panel(
      color: C.dangerBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Hapus workspace', 'Delete workspace'), style: T.heading),
          const SizedBox(height: S.s2),
          Text(
            tr(
              'Chat, tugas, jadwal, dan tautan file hilang untuk semua anggota. File di Google Drive tidak ikut terhapus.',
              'Chats, tasks, schedules, and file links will be removed for all members. Files on Google Drive will remain.',
            ),
            style: T.body.copyWith(color: C.textSecondary),
          ),
          const SizedBox(height: S.s3),
          Btn(
            tr('Hapus workspace', 'Delete workspace'),
            kind: BtnKind.danger,
            onPressed: _deleteWorkspace,
          ),
        ],
      ),
    );

    final left = Column(
      children: [
        info,
        if (_canManage) ...[const SizedBox(height: S.s4), invites],
      ],
    );
    final right = Column(
      children: [
        people,
        if (isMeOwner) ...[const SizedBox(height: S.s4), danger],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            tr('Pengaturan workspace', 'Workspace settings'),
            style: T.heading.copyWith(fontSize: 24),
          ),
        ),
        const SizedBox(height: S.s1),
        Text(
          isMeOwner
              ? tr('Kamu Owner workspace ini.', 'You are the Owner of this workspace.')
              : (_canManage
                    ? tr(
                        'Kamu koordinator workspace ini.',
                        'You are a coordinator of this workspace.',
                      )
                    : tr(
                        'Hanya Owner dan koordinator yang bisa mengubah pengaturan.',
                        'Only the Owner and coordinators can change settings.',
                      )),
          style: T.body.copyWith(color: C.textSecondary),
        ),
        const SizedBox(height: S.s4),
        if (MediaQuery.sizeOf(context).width >= 1180)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              const SizedBox(width: S.s4),
              Expanded(child: right),
            ],
          )
        else ...[
          left,
          const SizedBox(height: S.s4),
          right,
        ],
      ],
    );
  }
}
