import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/demo_api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../shared/ui.dart';
import '../workspace/dialogs.dart';

/// F-23: pengaturan akun, preferensi notifikasi, zona waktu, dan koneksi Google.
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
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadGoogle();
      _loadPrefs();
    });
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

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final u = AppScope.of(context).session.user;
    final compact = isCompact(context);
    return SingleChildScrollView(
      padding: EdgeInsets.all(compact ? S.s4 : S.s7),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Pengaturan akun',
                  style: compact ? T.title : T.display,
                ),
              ),
              const SizedBox(height: S.s5),
              Panel(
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
                            child: Text(
                              accountHandle(u?.email ?? ''),
                              style: T.bodyStrong,
                              overflow: TextOverflow.ellipsis,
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
                      const SizedBox(height: S.s4),
                      const FieldLabel('Username & zona waktu'),
                      Container(
                        padding: const EdgeInsets.all(S.s3),
                        decoration: BoxDecoration(
                          color: C.canvas,
                          borderRadius: BorderRadius.circular(S.rSm),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                accountHandle(u?.email ?? ''),
                                style: T.bodyStrong,
                              ),
                            ),
                            Text(
                              'Zona: ${DateTime.now().timeZoneName}',
                              style: T.small,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: S.s4),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Btn(
                          'Simpan nama',
                          kind: BtnKind.primary,
                          busy: _saving,
                          onPressed: _save,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: S.s4),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Notifikasi', style: T.heading),
                    const SizedBox(height: S.s2),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Pengingat deadline', style: T.bodyStrong),
                      subtitle: Text(
                        'Untuk tugas yang kamu pegang, sebelum jatuh tempo.',
                        style: T.small,
                      ),
                      value: _notifDeadline,
                      onChanged: (v) {
                        setState(() => _notifDeadline = v);
                        _setPref(_kNotifDeadline, v);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Check-in dan hambatan', style: T.bodyStrong),
                      subtitle: Text(
                        'Saat anggota menandai hambatan di tugas yang kamu koordinasi.',
                        style: T.small,
                      ),
                      value: _notifBlocker,
                      onChanged: (v) {
                        setState(() => _notifBlocker = v);
                        _setPref(_kNotifBlocker, v);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Pesan chat baru', style: T.bodyStrong),
                      subtitle: Text(
                        'Ringkasan pesan yang belum dibaca.',
                        style: T.small,
                      ),
                      value: _notifChat,
                      onChanged: (v) {
                        setState(() => _notifChat = v);
                        _setPref(_kNotifChat, v);
                      },
                    ),
                  ],
                ),
              ),
              if (demoMode) ...[
                const SizedBox(height: S.s4),
                Panel(
                  color: C.subtle,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Mode uji lokal', style: T.heading),
                      const SizedBox(height: S.s1),
                      Text(
                        'Coba tampilan saat data masih kosong atau kembalikan data contoh.',
                        style: T.small,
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
              ],
              if (!demoMode) const SizedBox(height: S.s4),
              if (!demoMode)
                Panel(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Google Drive', style: T.heading),
                            const SizedBox(height: S.s1),
                            Text(
                              _google == null
                                  ? 'Memeriksa koneksi...'
                                  : _google!
                                  ? 'Terhubung untuk file kelompok.'
                                  : 'Opsional, hanya untuk Docs, Sheets, dan Slides.',
                              style: T.small,
                            ),
                          ],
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
            ],
          ),
        ),
      ),
    );
  }
}
