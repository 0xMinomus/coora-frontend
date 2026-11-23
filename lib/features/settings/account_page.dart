import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../shared/ui.dart';
import '../workspace/dialogs.dart';

/// F-23 versi yang didukung backend: nama tampilan dan koneksi Google.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  bool _saving = false, _googleBusy = false;
  bool? _google;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: AppScope.of(context).session.user?.displayName,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadGoogle());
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
