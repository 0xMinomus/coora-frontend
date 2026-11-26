import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../shared/ui.dart';
import 'invite_view.dart';
import 'login_page.dart';

/// F-08, F-09, F-10: pratinjau undangan, bisa dibuka sebelum login.
class InvitePage extends StatelessWidget {
  const InvitePage({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).session.api;
    return Scaffold(
      backgroundColor: C.canvas,
      body: SafeArea(
        child: Loader<InvitePreview?>(
          load: () async {
            if (token.isEmpty) return null;
            try {
              return await api.invitePreview(token);
            } on ApiError catch (e) {
              if (e.isNotFound || e.status == 400) return null;
              rethrow;
            }
          },
          builder: (context, p, _) => _InviteContent(token: token, preview: p),
        ),
      ),
    );
  }
}

class _InviteContent extends StatefulWidget {
  const _InviteContent({required this.token, required this.preview});
  final String token;
  final InvitePreview? preview;

  @override
  State<_InviteContent> createState() => _InviteContentState();
}

class _InviteContentState extends State<_InviteContent> {
  bool _busy = false;

  Future<void> _join() async {
    final session = AppScope.of(context).session;
    setState(() => _busy = true);
    await session.setPendingInvite(widget.token);
    if (!mounted) return;
    if (session.isSignedIn) {
      await finishSignIn(context);
    } else {
      context.go('/login');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = AppScope.of(context).session.isSignedIn;
    return InviteView(
      preview: widget.preview,
      signedIn: signedIn,
      busy: _busy,
      onJoin: _join,
      onGoLogin: () => context.go('/login'),
      onGoHome: () => context.go('/'),
    );
  }
}
