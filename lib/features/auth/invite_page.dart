import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../shared/ui.dart';
import 'login_page.dart';

/// F-08, F-09, F-10: pratinjau undangan, bisa dibuka sebelum login.
class InvitePage extends StatelessWidget {
  const InvitePage({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).session.api;
    return Scaffold(
      backgroundColor: C.surface,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(S.s5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: CooraLogo(),
                  ),
                  Expanded(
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
                      builder: (context, p, _) => p != null && p.valid
                          ? _Valid(token: token, p: p)
                          : const _Invalid(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Invalid extends StatelessWidget {
  const _Invalid();

  @override
  Widget build(BuildContext context) => StateView(
    icon: Icons.link_off,
    title: 'Undangan tidak berlaku',
    body: 'Link ini sudah kedaluwarsa atau dicabut. Minta link baru ke koordinator kelompokmu.',
    action: Btn('Ke halaman masuk', onPressed: () => context.go('/masuk')),
  );
}

class _Valid extends StatefulWidget {
  const _Valid({required this.token, required this.p});
  final String token;
  final InvitePreview p;

  @override
  State<_Valid> createState() => _ValidState();
}

class _ValidState extends State<_Valid> {
  bool _busy = false;

  Future<void> _join() async {
    final session = AppScope.of(context).session;
    setState(() => _busy = true);
    await session.setPendingInvite(widget.token);
    if (!mounted) return;
    if (session.isSignedIn) {
      await finishSignIn(context);
    } else {
      context.go('/masuk');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final signedIn = AppScope.of(context).session.isSignedIn;
    // Layar pendek harus bisa scroll; layar tinggi tetap menaruh tombol di bawah.
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(child: _content(p, signedIn)),
        ),
      ),
    );
  }

  Widget _content(InvitePreview p, bool signedIn) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: S.s5),
        const Spacer(),
        Align(
          alignment: Alignment.centerLeft,
          child: WorkspaceMark(p.workspaceName, size: 56),
        ),
        const SizedBox(height: S.s4),
        Text(
          '${p.inviterName} mengundangmu ke',
          style: T.body.copyWith(color: C.textSecondary),
        ),
        const SizedBox(height: S.s1),
        Semantics(header: true, child: Text(p.workspaceName, style: T.title)),
        if (p.description.isNotEmpty) ...[
          const SizedBox(height: S.s2),
          Text(p.description, style: T.body.copyWith(color: C.textSecondary)),
        ],
        const SizedBox(height: S.s2),
        Text('${p.memberCount} anggota sudah di sini', style: T.small),
        const SizedBox(height: S.s5),
        Panel(
          color: C.subtle,
          padding: S.s4,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Di dalamnya', style: T.small),
              const SizedBox(height: S.s3),
              for (final (i, t) in const [
                (Icons.chat_bubble_outline, 'Chat dan voice room kelompok'),
                (Icons.check, 'Papan tugas dengan pemilik dan deadline'),
                (Icons.calendar_today_outlined, 'Kalender rapat dan deadline'),
                (Icons.insert_drive_file_outlined, 'File Google kelompok'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: S.s2),
                  child: Row(
                    children: [
                      Icon(i, size: 18, color: C.accentText),
                      const SizedBox(width: S.s3),
                      Expanded(child: Text(t, style: T.body)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const Spacer(),
        Btn(
          'Gabung ke workspace',
          kind: BtnKind.primary,
          expand: true,
          busy: _busy,
          onPressed: _join,
        ),
        const SizedBox(height: S.s3),
        Text(
          [
            if (!signedIn)
              'Masuk atau daftar dulu, lalu kamu langsung bergabung.',
            if (p.expiresAt != null)
              'Link berlaku sampai ${longDate(p.expiresAt!)}.',
          ].join(' '),
          style: T.small,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
