import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/web_media.dart';
import '../../shared/ui.dart';
import 'login_page.dart';

/// Halaman callback OAuth Google untuk menukar kode masuk sekali pakai.
class AuthCallbackPage extends StatefulWidget {
  const AuthCallbackPage({super.key, required this.code, this.error = ''});

  final String code;
  final String error;

  @override
  State<AuthCallbackPage> createState() => _AuthCallbackPageState();
}

class _AuthCallbackPageState extends State<AuthCallbackPage> {
  static const _kPkceVerifier = 'coora.pkce_verifier';
  String? _error;
  late final String _code;

  @override
  void initState() {
    super.initState();
    _code = widget.code.trim();
    // Hapus parameter ?code= dari URL seketika sebelum async agar tidak bocor di Referer/history.
    replaceBrowserPath('/login');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _exchange();
    });
  }

  Future<void> _exchange() async {
    final session = AppScope.of(context).session;
    if (session.isSignedIn) {
      takeSessionStorage(_kPkceVerifier);
      await finishSignIn(context);
      return;
    }
    if (widget.error.trim().isNotEmpty) {
      takeSessionStorage(_kPkceVerifier);
      setState(
        () => _error = tr(
          'Login Google dibatalkan atau gagal.',
          'Google sign-in was canceled or failed.',
        ),
      );
      return;
    }
    if (_code.isEmpty) {
      takeSessionStorage(_kPkceVerifier);
      setState(
        () => _error = tr(
          'Kode masuk dari Google tidak ditemukan.',
          'Sign-in code from Google was not found.',
        ),
      );
      return;
    }
    final verifier = takeSessionStorage(_kPkceVerifier);
    try {
      await session.signInWithCode(_code, codeVerifier: verifier);
      if (mounted) await finishSignIn(context);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.code == 'invalid_code'
            ? tr(
                'Kode masuk sudah kedaluwarsa atau pernah dipakai. Coba masuk lagi.',
                'The sign-in code has expired or was already used. Please try signing in again.',
              )
            : errorText(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final err = _error;
    return Scaffold(
      backgroundColor: C.surface,
      body: SafeArea(
        child: err != null
            ? StateView(
                icon: Icons.error_outline,
                title: tr('Gagal masuk dengan Google', 'Failed to sign in with Google'),
                body: err,
                action: Btn(
                  tr('Kembali ke halaman masuk', 'Back to sign in'),
                  kind: BtnKind.primary,
                  onPressed: () => context.go('/login'),
                ),
              )
            : Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      label: tr(
                        'Menyelesaikan masuk dengan Google',
                        'Completing Google sign-in',
                      ),
                      child: const CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(height: S.s4),
                    Text(
                      tr(
                        'Menyelesaikan masuk dengan Google...',
                        'Completing Google sign-in...',
                      ),
                      style: T.body.copyWith(color: C.textSecondary),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
