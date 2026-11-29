import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../shared/ui.dart';
import 'login_page.dart';

/// Input nama tampilan dan username setelah login pertama kali.
class ProfileSetupPage extends StatefulWidget {
  const ProfileSetupPage({super.key});

  @override
  State<ProfileSetupPage> createState() => _ProfileSetupPageState();
}

class _ProfileSetupPageState extends State<ProfileSetupPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _username;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final u = AppScope.of(context).session.user;
    _name = TextEditingController(text: u?.displayName ?? '');
    _username = TextEditingController(
      text: (u?.username.isNotEmpty ?? false)
          ? u!.username
          : suggestUsername(u?.email ?? '', u?.displayName ?? ''),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final session = AppScope.of(context).session;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await session.completeProfile(
        displayName: _name.text,
        username: _username.text,
      );
      if (mounted) await finishSignIn(context);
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
    final avatarUrl = AppScope.of(context).session.user?.avatarUrl;

    return Scaffold(
      backgroundColor: C.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(S.s5),
          child: Column(
            children: [
              const Align(alignment: Alignment.centerLeft, child: CooraLogo()),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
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
                                tr('Lengkapi profilmu', 'Complete your profile'),
                                style: T.title,
                              ),
                            ),
                            const SizedBox(height: S.s2),
                            Text(
                              tr(
                                'Atur nama tampilan dan username yang akan dilihat anggota kelompokmu.',
                                'Set the display name and username your teammates will see.',
                              ),
                              style: T.body.copyWith(
                                color: C.textSecondary,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: S.s5),
                            ListenableBuilder(
                              listenable: Listenable.merge([_name, _username]),
                              builder: (context, _) {
                                final previewName = _name.text.trim().isNotEmpty
                                    ? _name.text.trim()
                                    : tr('Nama tampilan', 'Display name');
                                final rawHandle =
                                    _username.text.trim().toLowerCase();
                                final previewHandle =
                                    '@${rawHandle.isNotEmpty ? rawHandle : 'username'}';
                                return Panel(
                                  color: C.subtle,
                                  padding: S.s3,
                                  child: Row(
                                    children: [
                                      Avatar(
                                        previewName,
                                        size: 40,
                                        url: avatarUrl,
                                      ),
                                      const SizedBox(width: S.s3),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              previewName,
                                              style: T.bodyStrong,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            Text(
                                              previewHandle,
                                              style: T.small,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: S.s5),
                            FieldLabel(tr('Nama tampilan', 'Display name')),
                            TextFormField(
                              controller: _name,
                              autofocus: allowAutofocus,
                              style: T.body,
                              maxLength: 60,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                hintText: tr(
                                  'Contoh: Anggra Krishna',
                                  'Example: Anggra Krishna',
                                ),
                                counterText: '',
                              ),
                              validator: (v) => (v ?? '').trim().isEmpty
                                  ? tr('Nama wajib diisi.', 'Name is required.')
                                  : null,
                            ),
                            const SizedBox(height: S.s4),
                            const FieldLabel('Username'),
                            TextFormField(
                              controller: _username,
                              style: T.body,
                              autocorrect: false,
                              enableSuggestions: false,
                              maxLength: 20,
                              onFieldSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                prefixText: '@',
                                hintText: tr('contoh: anggra.k', 'e.g. anggra.k'),
                                counterText: '',
                              ),
                              validator: validateUsername,
                            ),
                            const SizedBox(height: S.s2),
                            Text(
                              tr(
                                '3 sampai 20 karakter. Pakai huruf kecil, angka, titik, atau garis bawah. Username unik dan hanya bisa diubah kembali setelah 7 hari.',
                                '3 to 20 characters. Use lowercase letters, numbers, dots, or underscores. Usernames are unique and can only be changed again after 7 days.',
                              ),
                              style: T.small,
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: S.s3),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  _error!,
                                  style: T.small.copyWith(color: C.danger),
                                ),
                              ),
                            ],
                            const SizedBox(height: S.s5),
                            Btn(
                              tr('Simpan dan lanjutkan', 'Save and continue'),
                              kind: BtnKind.primary,
                              expand: true,
                              busy: _busy,
                              onPressed: _submit,
                            ),
                          ],
                        ),
                      ),
                    ),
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
