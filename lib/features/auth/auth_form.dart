import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/pkce.dart';
import '../../core/session.dart';
import '../../core/web_media.dart';
import '../../shared/google_logo.dart';
import '../../shared/ui.dart';

/// F-01: alur masuk Google-only melalui redirect backend dengan PKCE S256.
class AuthForm extends StatefulWidget {
  const AuthForm({super.key});

  @override
  State<AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<AuthForm> {
  static const _kPkceVerifier = 'coora.pkce_verifier';

  bool _busy = false;
  String? _error;

  Future<void> _continueWithGoogle() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    if (demoMode) {
      try {
        await AppScope.of(context).session.signInWithCode('demo');
      } catch (e) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = errorText(e);
          });
        }
      }
      return;
    }
    final verifier = generatePkceVerifier();
    final challenge = computePkceChallengeS256(verifier);
    saveSessionStorage(_kPkceVerifier, verifier);
    final redirectTo = Uri.base.resolve('/auth/callback').toString();
    web.window.location.assign(
      googleLoginStartUrl(redirectTo: redirectTo, codeChallenge: challenge),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Semantics(
        header: true,
        child: Text(
          tr('Masuk ke Coora', 'Sign in to Coora'),
          style: T.display.copyWith(letterSpacing: -1.2),
        ),
      ),
      const SizedBox(height: S.s3),
      Text(
        tr(
          'Pakai akun Google untuk mengakses workspace kelompokmu.',
          'Use your Google account to access your group workspaces.',
        ),
        style: T.body.copyWith(color: C.textSecondary, fontSize: 16),
      ),
      if (_error != null) ...[
        const SizedBox(height: S.s4),
        Semantics(
          liveRegion: true,
          child: Text(_error!, style: T.small.copyWith(color: C.danger)),
        ),
      ],
      const SizedBox(height: S.s6),
      Btn(
        tr('Lanjutkan dengan Google', 'Continue with Google'),
        kind: BtnKind.primary,
        leading: const GoogleGBadge(size: 22),
        expand: true,
        busy: _busy,
        onPressed: _continueWithGoogle,
      ),
      const SizedBox(height: S.s3),
      Text(
        tr(
          'Akun Coora otomatis dibuat saat kamu pertama kali masuk dengan Google.',
          'A Coora account is created automatically on your first Google sign-in.',
        ),
        style: T.small,
      ),
      if (demoMode) ...[
        const SizedBox(height: S.s2),
        Text(
          tr(
            'Mode uji aktif: masuk memakai akun contoh tanpa autentikasi Google.',
            'Demo mode active: sign in with a sample account without Google auth.',
          ),
          style: T.small.copyWith(color: C.textSecondary),
        ),
      ],
    ],
  );
}
