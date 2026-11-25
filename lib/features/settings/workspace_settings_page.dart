import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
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
  final _form = GlobalKey<FormState>();
  bool _saving = false;
  List<Invitation>? _invites;

  CooraApi get _api => AppScope.of(context).session.api;
  bool get _owner => widget.w.isOwner;

  /// Tombol simpan hanya aktif bila isian berbeda dari data tersimpan.
  bool get _dirty =>
      _name.text.trim() != widget.w.name ||
      _desc.text.trim() != widget.w.description;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _desc.addListener(() => setState(() {}));
    if (_owner) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadInvites());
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

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final home = AppScope.of(context).home;
    setState(() => _saving = true);
    try {
      await _api.updateWorkspace(
        widget.w.id,
        _name.text.trim(),
        _desc.text.trim(),
      );
      await home.refresh();
      if (mounted) {
        toast(context, 'Perubahan disimpan.');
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
      if (mounted) toast(context, 'Link undangan dicabut.');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _setRole(Member m, String role) async {
    if (role == 'member' &&
        widget.members.where((x) => x.role == 'owner').length <= 1) {
      toast(context, 'Workspace harus punya minimal satu koordinator.');
      return;
    }
    try {
      await _api.updateMemberRole(widget.w.id, m.userId, role);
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
                Btn('Batal', onPressed: () => Navigator.of(ctx).pop(false)),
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
    final self = m.userId == me;
    final home = AppScope.of(context).home;
    final ok = await _confirm(
      self ? 'Keluar dari workspace?' : 'Keluarkan ${m.displayName}?',
      self
          ? 'Kamu perlu undangan baru untuk bergabung lagi.'
          : '${m.displayName} tidak bisa lagi membuka workspace ini.',
      self ? 'Keluar' : 'Keluarkan',
    );
    if (!ok || !mounted) return;
    try {
      await _api.removeMember(widget.w.id, m.userId);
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
      title: 'Hapus workspace?',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Chat, tugas, jadwal, dan tautan file hilang untuk semua anggota. File di Google Drive tidak ikut terhapus.',
              style: T.body,
            ),
            const SizedBox(height: S.s4),
            FieldLabel('Ketik "${widget.w.name}" untuk konfirmasi'),
            TextField(
              controller: typed,
              style: T.body,
              onChanged: (_) => set(() {}),
            ),
            if (typed.text.trim() == widget.w.name) ...[
              const SizedBox(height: S.s2),
              Text(
                'Nama cocok. Tombol hapus sekarang aktif.',
                style: T.smallStrong.copyWith(color: C.success),
              ),
            ],
            const SizedBox(height: S.s5),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Btn('Batal', onPressed: () => Navigator.of(ctx).pop(false)),
                const SizedBox(width: S.s2),
                Btn(
                  'Hapus permanen',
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
    typed.dispose();
    if (ok != true || !mounted) return;
    try {
      await _api.deleteWorkspace(widget.w.id);
      await home.refresh();
      if (mounted) context.go('/');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = AppScope.of(context).session.user?.id;
    final info = Panel(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Info workspace', style: T.heading),
            const SizedBox(height: S.s4),
            const FieldLabel('Nama workspace'),
            TextFormField(
              controller: _name,
              enabled: _owner,
              style: T.body,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Nama wajib diisi.' : null,
            ),
            const SizedBox(height: S.s4),
            const FieldLabel('Deskripsi'),
            TextFormField(controller: _desc, enabled: _owner, style: T.body),
            const SizedBox(height: S.s1),
            Text('Tampil di halaman undangan.', style: T.small),
            if (_owner) ...[
              const SizedBox(height: S.s4),
              Align(
                alignment: Alignment.centerRight,
                child: Btn(
                  'Simpan perubahan',
                  kind: BtnKind.primary,
                  busy: _saving,
                  onPressed: _dirty ? _save : null,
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
          Text('Link undangan aktif', style: T.heading),
          const SizedBox(height: S.s3),
          if (_invites == null)
            const SkeletonBar(height: 40)
          else if (_invites!.isEmpty)
            Text(
              'Tidak ada link aktif.',
              style: T.body.copyWith(color: C.textSecondary),
            )
          else
            for (final i in _invites!)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Berlaku sampai ${longDate(i.expiresAt)}, ${hhmm(i.expiresAt)}',
                      style: T.small,
                    ),
                  ),
                  TextLink(
                    'Cabut link',
                    color: C.danger,
                    onTap: () => _revoke(i),
                  ),
                ],
              ),
          const SizedBox(height: S.s3),
          Align(
            alignment: Alignment.centerRight,
            child: Btn(
              'Atur link',
              onPressed: () async {
                await showInvite(context, widget.w);
                await _loadInvites();
              },
            ),
          ),
        ],
      ),
    );

    final people = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHead('Anggota', count: widget.members.length),
          const SizedBox(height: S.s3),
          for (final m in widget.members)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: S.s1),
              child: Row(
                children: [
                  Avatar(m.displayName, size: 32),
                  const SizedBox(width: S.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.userId == me
                              ? '${m.displayName} (kamu)'
                              : m.displayName,
                          style: T.bodyStrong,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          accountHandle(m.email),
                          style: T.small,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (m.role == 'owner') const Chip2('Koordinator'),
                  if (_owner || m.userId == me)
                    MenuAnchor(
                      menuChildren: [
                        if (_owner && m.role != 'owner')
                          MenuItemButton(
                            onPressed: () => _setRole(m, 'owner'),
                            child: const Text('Jadikan koordinator'),
                          ),
                        if (_owner && m.role == 'owner')
                          MenuItemButton(
                            onPressed: () => _setRole(m, 'member'),
                            child: const Text('Jadikan anggota'),
                          ),
                        MenuItemButton(
                          onPressed: () => _remove(m),
                          child: Text(
                            m.userId == me
                                ? 'Keluar dari workspace'
                                : 'Keluarkan',
                          ),
                        ),
                      ],
                      builder: (context, c, _) => IconBtn(
                        Icons.more_horiz,
                        label: 'Aksi untuk ${m.displayName}',
                        onTap: () => c.isOpen ? c.close() : c.open(),
                      ),
                    ),
                ],
              ),
            ),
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
                Text('Apa beda perannya?', style: T.smallStrong),
                const SizedBox(height: S.s1),
                Text(
                  'Koordinator: ubah info workspace, atur link undangan, ubah peran, hapus workspace.',
                  style: T.small,
                ),
                Text(
                  'Anggota: buat dan perbarui tugas, check-in, chat, voice, jadwal, dan file.',
                  style: T.small,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final danger = Panel(
      color: C.dangerBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Hapus workspace', style: T.heading),
          const SizedBox(height: S.s2),
          Text(
            'Chat, tugas, jadwal, dan tautan file hilang untuk semua anggota. File di Google Drive tidak ikut terhapus.',
            style: T.body.copyWith(color: C.textSecondary),
          ),
          const SizedBox(height: S.s3),
          Btn(
            'Hapus workspace',
            kind: BtnKind.danger,
            onPressed: _deleteWorkspace,
          ),
        ],
      ),
    );

    final left = Column(
      children: [
        info,
        if (_owner) ...[const SizedBox(height: S.s4), invites],
      ],
    );
    final right = Column(
      children: [
        people,
        if (_owner) ...[const SizedBox(height: S.s4), danger],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Pengaturan workspace',
            style: T.heading.copyWith(fontSize: 24),
          ),
        ),
        const SizedBox(height: S.s1),
        Text(
          _owner
              ? 'Kamu koordinator workspace ini.'
              : 'Hanya koordinator yang bisa mengubah pengaturan.',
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
