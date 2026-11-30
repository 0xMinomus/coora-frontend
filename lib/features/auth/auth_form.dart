import 'package:flutter/gestures.dart';
import 'package:go_router/go_router.dart';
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

/// F-01: alur masuk Google-only melalui redirect backend dengan PKCE S256,
/// dilengkapi persetujuan Privacy Policy/ToS wajib dan jalur Demo lokal.
class AuthForm extends StatefulWidget {
  const AuthForm({super.key});

  @override
  State<AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<AuthForm> {
  static const _kPkceVerifier = 'coora.pkce_verifier';

  late final TapGestureRecognizer _termsTap = TapGestureRecognizer()
    ..onTap = () => context.push('/terms');
  late final TapGestureRecognizer _privacyTap = TapGestureRecognizer()
    ..onTap = () => context.push('/privacy');

  bool _agreed = false;
  bool _busy = false;
  bool _demoBusy = false;
  String? _error;

  @override
  void dispose() {
    _termsTap.dispose();
    _privacyTap.dispose();
    super.dispose();
  }

  Future<void> _continueWithGoogle() async {
    if (!_agreed || _busy || _demoBusy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    if (compileTimeDemoMode) {
      await _continueAsDemo();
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

  Future<void> _continueAsDemo() async {
    if (!_agreed || _busy || _demoBusy) return;
    setState(() {
      _demoBusy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).session.enterDemo();
      if (mounted) context.go('/w/demo-rpl');
    } catch (e) {
      if (mounted) {
        setState(() {
          _demoBusy = false;
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canAct = _agreed && !_busy && !_demoBusy;
    return Column(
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
            'Pakai akun Google untuk mengakses workspace kelompokmu, atau coba mode demo lokal.',
            'Use your Google account to access your group workspaces, or explore in local demo mode.',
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
        const SizedBox(height: S.s5),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                value: _agreed,
                activeColor: C.primary,
                checkColor: Colors.white,
                side: BorderSide(color: C.borderStrong, width: 1.5),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (v) => setState(() => _agreed = v ?? false),
              ),
            ),
            const SizedBox(width: S.s2),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _agreed = !_agreed),
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text.rich(
                    TextSpan(
                      style: T.small.copyWith(color: C.textSecondary),
                      children: [
                        TextSpan(
                          text: tr(
                            'Saya menyetujui ',
                            'I agree to the ',
                          ),
                        ),
                        TextSpan(
                          text: 'Terms of Service',
                          style: T.smallStrong.copyWith(
                            color: C.primaryText,
                            decoration: TextDecoration.underline,
                            decorationColor: C.primaryText,
                          ),
                          recognizer: _termsTap,
                        ),
                        TextSpan(text: tr(' dan ', ' and ')),
                        TextSpan(
                          text: 'Privacy Policy',
                          style: T.smallStrong.copyWith(
                            color: C.primaryText,
                            decoration: TextDecoration.underline,
                            decorationColor: C.primaryText,
                          ),
                          recognizer: _privacyTap,
                        ),
                        const TextSpan(text: '.'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: S.s4),
        Btn(
          tr('Lanjutkan dengan Google', 'Continue with Google'),
          kind: BtnKind.primary,
          leading: const GoogleGBadge(size: 22),
          expand: true,
          busy: _busy,
          onPressed: canAct ? _continueWithGoogle : null,
        ),
        const SizedBox(height: S.s3),
        Btn(
          tr('Lanjutkan sebagai Demo', 'Continue as Demo'),
          kind: BtnKind.secondary,
          icon: Icons.play_arrow_outlined,
          expand: true,
          busy: _demoBusy,
          onPressed: canAct ? _continueAsDemo : null,
        ),
        const SizedBox(height: S.s3),
        Text(
          tr(
            'Akun Google otomatis terdaftar saat masuk pertama kali. Mode Demo berjalan 100% lokal di browser dengan workspace contoh siap pakai.',
            'A Google account is registered automatically on first sign-in. Demo mode runs 100% locally in your browser with a pre-seeded sample workspace.',
          ),
          style: T.small,
        ),
      ],
    );
  }
}
