import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../shared/ui.dart';

final _usernamePattern = RegExp(r'^[a-z0-9_]+(\.[a-z0-9_]+)*$');

String? validateUsername(String? raw) {
  final v = (raw ?? '').trim().toLowerCase();
  if (v.length < 3 || v.length > 20) return 'Username 3 sampai 20 karakter.';
  if (!_usernamePattern.hasMatch(v)) {
    return 'Pakai huruf kecil, angka, titik, atau garis bawah.';
  }
  return null;
}

/// Masuk dan daftar dalam satu form agar tester baru tidak tersesat.
class AuthForm extends StatefulWidget {
  const AuthForm({super.key});
  @override
  State<AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<AuthForm> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _signUp = false, _busy = false, _showPassword = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  String _message(Object e) {
    if (e is ApiError) {
      if (e.code == 'email_taken') return 'Username ini sudah dipakai.';
      if (e.code == 'invalid_credentials') {
        return 'Username atau sandi salah.';
      }
      if (e.code == 'auth_method_disabled') {
        return 'Login username belum diaktifkan di server. Hubungi tim Coora.';
      }
    }
    return errorText(e);
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final session = AppScope.of(context).session;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_signUp) {
        await session.signUp(_username.text, _password.text, _name.text.trim());
      } else {
        await session.signIn(_username.text, _password.text);
      }
      // Router memindahkan halaman begitu sesi aktif.
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _message(e);
        });
      }
    }
  }

  void _toggle() => setState(() {
    _signUp = !_signUp;
    _error = null;
    _form.currentState?.reset();
  });

  @override
  Widget build(BuildContext context) => AutofillGroup(
    child: Form(
      key: _form,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              _signUp ? 'Buat akun Coora' : 'Masuk ke Coora',
              style: T.display,
            ),
          ),
          const SizedBox(height: S.s3),
          Text(
            _signUp
                ? 'Pilih username untuk dikenali kelompokmu.'
                : 'Pakai username dan sandi akun Coora-mu.',
            style: T.body.copyWith(color: C.textSecondary, fontSize: 16),
          ),
          const SizedBox(height: S.s5),
          const FieldLabel('Username'),
          Semantics(
            label: 'Username',
            textField: true,
            child: TextFormField(
              controller: _username,
              autofocus: true,
              style: T.body,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(hintText: 'contoh: dewi.a'),
              validator: validateUsername,
            ),
          ),
          if (_signUp) ...[
            const SizedBox(height: S.s4),
            const FieldLabel('Nama tampilan'),
            Semantics(
              label: 'Nama tampilan',
              textField: true,
              child: TextFormField(
                controller: _name,
                style: T.body,
                maxLength: 60,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                decoration: const InputDecoration(
                  hintText: 'Nama yang dilihat anggota kelompok',
                  counterText: '',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Nama wajib diisi.' : null,
              ),
            ),
          ],
          const SizedBox(height: S.s4),
          const FieldLabel('Sandi'),
          Semantics(
            label: 'Sandi',
            textField: true,
            child: TextFormField(
              controller: _password,
              obscureText: !_showPassword,
              style: T.body,
              autofillHints: [
                _signUp ? AutofillHints.newPassword : AutofillHints.password,
              ],
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: _signUp ? 'Minimal 8 karakter' : 'Masukkan sandi',
                suffixIcon: IconBtn(
                  _showPassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  label: _showPassword ? 'Sembunyikan sandi' : 'Tampilkan sandi',
                  onTap: () => setState(() => _showPassword = !_showPassword),
                ),
              ),
              validator: (v) {
                if ((v ?? '').isEmpty) return 'Sandi wajib diisi.';
                if (_signUp && v!.length < 8) return 'Sandi minimal 8 karakter.';
                return null;
              },
            ),
          ),
          if (_signUp) ...[
            const SizedBox(height: S.s2),
            Text(
              'Belum ada fitur reset sandi, jadi simpan sandimu baik-baik.',
              style: T.small,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: S.s3),
            Semantics(
              liveRegion: true,
              child: Text(_error!, style: T.small.copyWith(color: C.danger)),
            ),
          ],
          const SizedBox(height: S.s5),
          Btn(
            _signUp ? 'Buat akun' : 'Masuk',
            kind: BtnKind.primary,
            expand: true,
            busy: _busy,
            onPressed: _submit,
          ),
          const SizedBox(height: S.s2),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  _signUp ? 'Sudah punya akun?' : 'Belum punya akun?',
                  style: T.small,
                ),
              ),
              TextLink(_signUp ? 'Masuk' : 'Daftar', onTap: _toggle),
            ],
          ),
        ],
      ),
    ),
  );
}
