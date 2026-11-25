import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/demo_api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../shared/blocks.dart';
import '../../shared/ui.dart';
import '../workspace/dialogs.dart';

/// F-23: profil, tampilan, notifikasi, koneksi Google, dan keluar dari akun.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  static const _kNotifDeadline = 'coora.pref.notif_deadline';
  static const _kNotifBlocker = 'coora.pref.notif_blocker';
  static const _kNotifChat = 'coora.pref.notif_chat';

  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  bool _saving = false, _googleBusy = false;
  bool? _google;
  bool _notifDeadline = true, _notifBlocker = true, _notifChat = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: AppScope.of(context).session.user?.displayName,
    )..addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadGoogle();
      _loadPrefs();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _nameChanged {
    final current = AppScope.of(context).session.user?.displayName ?? '';
    final next = _name.text.trim();
    return next.isNotEmpty && next != current;
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _notifDeadline = p.getBool(_kNotifDeadline) ?? true;
      _notifBlocker = p.getBool(_kNotifBlocker) ?? true;
      _notifChat = p.getBool(_kNotifChat) ?? false;
    });
  }

  Future<void> _setPref(String key, bool val) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(key, val);
  }

  Future<void> _resetDemo({required bool empty}) async {
    final api = AppScope.of(context).session.api;
    if (api is! DemoApi) return;
    await api.resetDemo(empty: empty);
    if (!mounted) return;
    await AppScope.of(context).home.refresh();
    if (mounted) {
      toast(
        context,
        empty ? 'Data uji dikosongkan.' : 'Data uji dikembalikan.',
      );
      context.go('/');
    }
  }

  Future<void> _loadGoogle() async {
    try {
      final g = await AppScope.of(context).session.api.googleConnected();
      if (mounted) setState(() => _google = g);
    } catch (_) {
      if (mounted) setState(() => _google = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final session = AppScope.of(context).session;
    setState(() => _saving = true);
    try {
      await session.rename(_name.text.trim());
      if (mounted) toast(context, 'Nama diperbarui.');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _toggleGoogle() async {
    final api = AppScope.of(context).session.api;
    setState(() => _googleBusy = true);
    try {
      if (_google == true) {
        await api.disconnectGoogle();
      } else {
        await connectGoogle(context);
      }
      await _loadGoogle();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
    if (mounted) setState(() => _googleBusy = false);
  }

  void _signOut() {
    final scope = AppScope.of(context);
    scope.voice.leave();
    scope.home.clear();
    scope.session.signOut();
  }

  Widget _switch({
    required String title,
    required String body,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => SwitchListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: S.s4 + 4),
    title: Text(title, style: T.bodyStrong),
    subtitle: Text(body, style: T.small),
    value: value,
    onChanged: onChanged,
  );

  Widget _info(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(width: 120, child: Text(label, style: T.small)),
        Expanded(
          child: Text(
            value,
            style: T.bodyStrong,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final u = AppScope.of(context).session.user;
    final handle = accountHandle(u?.email ?? '');
    return SingleChildScrollView(
      padding: pagePadding(context),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text('Pengaturan', style: T.title),
              ),
              const SizedBox(height: S.s2),
              Text(
                'Atur profil, tampilan, dan pemberitahuan untuk akunmu.',
                style: T.body.copyWith(color: C.textSecondary, fontSize: 16),
              ),
              const SizedBox(height: S.s5),
              SectionCard(
                title: 'Profil',
                child: Padding(
                  padding: const EdgeInsets.all(S.s4 + 4),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Avatar(u?.displayName ?? '', size: 48),
                            const SizedBox(width: S.s3),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    u?.displayName ?? '',
                                    style: T.section,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(handle, style: T.small),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: S.s4),
                        const FieldLabel('Nama tampilan'),
                        TextFormField(
                          controller: _name,
                          style: T.body,
                          maxLength: 60,
                          decoration: const InputDecoration(counterText: ''),
                          validator: (v) => (v ?? '').trim().isEmpty
                              ? 'Nama wajib diisi.'
                              : null,
                        ),
                        const SizedBox(height: S.s3),
                        _info('Username', handle),
                        _info('Zona waktu', DateTime.now().timeZoneName),
                        const SizedBox(height: S.s3),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Btn(
                            'Simpan perubahan',
                            kind: BtnKind.primary,
                            busy: _saving,
                            onPressed: _nameChanged ? _save : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: S.s4),
              SectionCard(
                title: 'Tampilan',
                child: Column(
                  children: [
                    ValueListenableBuilder(
                      valueListenable: Prefs.reduceMotion,
                      builder: (context, v, _) => _switch(
                        title: 'Kurangi animasi',
                        body: 'Matikan gerakan transisi dan efek masuk di seluruh aplikasi.',
                        value: v,
                        onChanged: Prefs.setReduceMotion,
                      ),
                    ),
                    const Divider(height: 1),
                    ValueListenableBuilder(
                      valueListenable: Prefs.sidebarHidden,
                      builder: (context, v, _) => _switch(
                        title: 'Ringkas sidebar',
                        body: 'Tampilkan menu kiri sebagai ikon saja di layar lebar.',
                        value: v,
                        onChanged: Prefs.setSidebarHidden,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: S.s4),
              SectionCard(
                title: 'Notifikasi',
                child: Column(
                  children: [
                    _switch(
                      title: 'Pengingat tenggat',
                      body:
                          'Untuk tugas yang kamu pegang, sebelum jatuh tempo.',
                      value: _notifDeadline,
                      onChanged: (v) {
                        setState(() => _notifDeadline = v);
                        _setPref(_kNotifDeadline, v);
                      },
                    ),
                    const Divider(height: 1),
                    _switch(
                      title: 'Check-in dan hambatan',
                      body: 'Saat anggota menandai hambatan di tugas yang kamu koordinasi.',
                      value: _notifBlocker,
                      onChanged: (v) {
                        setState(() => _notifBlocker = v);
                        _setPref(_kNotifBlocker, v);
                      },
                    ),
                    const Divider(height: 1),
                    _switch(
                      title: 'Pesan chat baru',
                      body: 'Ringkasan pesan yang belum dibaca.',
                      value: _notifChat,
                      onChanged: (v) {
                        setState(() => _notifChat = v);
                        _setPref(_kNotifChat, v);
                      },
                    ),
                  ],
                ),
              ),
              if (!demoMode) ...[
                const SizedBox(height: S.s4),
                SectionCard(
                  title: 'Google Drive',
                  child: Padding(
                    padding: const EdgeInsets.all(S.s4 + 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _google == null
                                ? 'Memeriksa koneksi...'
                                : _google!
                                ? 'Terhubung untuk file kelompok.'
                                : 'Opsional, hanya untuk Docs, Sheets, dan Slides.',
                            style: T.body.copyWith(color: C.textSecondary),
                          ),
                        ),
                        const SizedBox(width: S.s3),
                        Btn(
                          _google == true ? 'Putuskan' : 'Hubungkan',
                          kind: _google == true
                              ? BtnKind.danger
                              : BtnKind.secondary,
                          busy: _googleBusy,
                          onPressed: _google == null ? null : _toggleGoogle,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (demoMode) ...[
                const SizedBox(height: S.s4),
                SectionCard(
                  title: 'Mode uji lokal',
                  child: Padding(
                    padding: const EdgeInsets.all(S.s4 + 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Coba tampilan saat data masih kosong, atau kembalikan data contoh.',
                          style: T.body.copyWith(color: C.textSecondary),
                        ),
                        const SizedBox(height: S.s3),
                        Wrap(
                          spacing: S.s2,
                          runSpacing: S.s2,
                          children: [
                            Btn(
                              'Kosongkan data uji',
                              onPressed: () => _resetDemo(empty: true),
                            ),
                            Btn(
                              'Reset ke data contoh',
                              onPressed: () => _resetDemo(empty: false),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: S.s4),
              SectionCard(
                title: 'Akun',
                child: Padding(
                  padding: const EdgeInsets.all(S.s4 + 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Keluar dari Coora di perangkat ini. Data workspace tetap tersimpan.',
                          style: T.body.copyWith(color: C.textSecondary),
                        ),
                      ),
                      const SizedBox(width: S.s3),
                      Btn(
                        'Keluar',
                        kind: BtnKind.danger,
                        icon: Icons.logout,
                        onPressed: _signOut,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
