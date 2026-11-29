import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/models.dart';
import '../../shared/ui.dart';

/// Tampilan responsif halaman undangan workspace (desktop & mobile).
class InviteView extends StatelessWidget {
  const InviteView({
    super.key,
    required this.preview,
    required this.signedIn,
    required this.busy,
    required this.onJoin,
    required this.onGoLogin,
    required this.onGoHome,
  });

  final InvitePreview? preview;
  final bool signedIn;
  final bool busy;
  final VoidCallback onJoin;
  final VoidCallback onGoLogin;
  final VoidCallback onGoHome;

  static const _desktopBreak = 920.0;

  @override
  Widget build(BuildContext context) {
    final p = preview;
    final valid = p != null && p.valid;

    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < _desktopBreak) {
          return ColoredBox(
            key: const ValueKey('invite-mobile-layout'),
            color: C.surface,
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
                        child: valid
                            ? LayoutBuilder(
                                builder: (context, inner) =>
                                    SingleChildScrollView(
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          minHeight: inner.maxHeight,
                                        ),
                                        child: IntrinsicHeight(
                                          child: _MobileValid(
                                            p: p,
                                            signedIn: signedIn,
                                            busy: busy,
                                            onJoin: onJoin,
                                          ),
                                        ),
                                      ),
                                    ),
                              )
                            : _InvalidView(preview: p, onGoLogin: onGoLogin),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return ColoredBox(
          color: C.canvas,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: S.s7,
                  vertical: S.s5,
                ),
                child: Row(
                  children: [
                    const CooraLogo(),
                    const Spacer(),
                    Btn(
                      signedIn ? tr('Ke Beranda', 'Go to Home') : tr('Masuk', 'Sign in'),
                      kind: BtnKind.ghost,
                      onPressed: signedIn ? onGoHome : onGoLogin,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      S.s7,
                      S.s2,
                      S.s7,
                      S.s7,
                    ),
                    child: valid
                        ? _DesktopValid(
                            p: p,
                            signedIn: signedIn,
                            busy: busy,
                            onJoin: onJoin,
                          )
                        : ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: Container(
                              padding: const EdgeInsets.all(S.s7),
                              decoration: BoxDecoration(
                                color: C.surface,
                                borderRadius: BorderRadius.circular(S.rLg),
                                border: Border.all(color: C.border),
                              ),
                              child: _InvalidView(
                                preview: p,
                                onGoLogin: onGoLogin,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InvalidView extends StatelessWidget {
  const _InvalidView({required this.preview, required this.onGoLogin});

  final InvitePreview? preview;
  final VoidCallback onGoLogin;

  @override
  Widget build(BuildContext context) {
    final (title, body) = switch (preview?.status) {
      'accepted' => (
        tr('Undangan sudah dipakai', 'Invitation already used'),
        tr(
          'Link undangan ini hanya berlaku satu kali dan sudah dipakai anggota lain. Minta link baru ke Owner atau koordinator kelompokmu.',
          'This one-time invite link was already used by another member. Ask the Owner or coordinator for a new link.',
        ),
      ),
      'revoked' => (
        tr('Undangan dicabut', 'Invitation revoked'),
        tr(
          'Link undangan ini sudah dicabut oleh pengelola workspace. Minta link baru bila masih perlu bergabung.',
          'This invite link has been revoked by a workspace manager. Request a new link if you still need to join.',
        ),
      ),
      _ => (
        tr('Undangan tidak berlaku', 'Invitation invalid'),
        tr(
          'Link ini sudah kedaluwarsa atau tidak ditemukan. Minta link baru ke Owner atau koordinator kelompokmu.',
          'This link has expired or was not found. Ask the Owner or coordinator for a new link.',
        ),
      ),
    };
    return StateView(
      icon: Icons.link_off,
      title: title,
      body: body,
      action: Btn(
        tr('Ke halaman masuk', 'Go to sign in'),
        kind: BtnKind.primary,
        onPressed: onGoLogin,
      ),
    );
  }
}

class _MobileValid extends StatelessWidget {
  const _MobileValid({
    required this.p,
    required this.signedIn,
    required this.busy,
    required this.onJoin,
  });

  final InvitePreview p;
  final bool signedIn;
  final bool busy;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: S.s5),
      const Spacer(),
      Align(
        alignment: Alignment.centerLeft,
        child: WorkspaceMark(p.workspaceName, size: 56, url: p.avatarUrl),
      ),
      const SizedBox(height: S.s4),
      Text(
        tr('${p.inviterName} mengundangmu ke', '${p.inviterName} invited you to'),
        style: T.body.copyWith(color: C.textSecondary),
      ),
      const SizedBox(height: S.s1),
      Semantics(header: true, child: Text(p.workspaceName, style: T.title)),
      if (p.description.isNotEmpty) ...[
        const SizedBox(height: S.s2),
        Text(p.description, style: T.body.copyWith(color: C.textSecondary)),
      ],
      const SizedBox(height: S.s2),
      Text(
        tr(
          '${p.memberCount} anggota sudah di sini',
          '${enCount(p.memberCount, 'member')} already here',
        ),
        style: T.small,
      ),
      const SizedBox(height: S.s5),
      Panel(
        color: C.subtle,
        padding: S.s4,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Di dalamnya', 'Inside'), style: T.small),
            const SizedBox(height: S.s3),
            for (final (icon, label, _) in _featureItems())
              Padding(
                padding: const EdgeInsets.only(bottom: S.s2),
                child: Row(
                  children: [
                    Icon(icon, size: 18, color: C.accentText),
                    const SizedBox(width: S.s3),
                    Expanded(child: Text(label, style: T.body)),
                  ],
                ),
              ),
          ],
        ),
      ),
      const Spacer(),
      Btn(
        tr('Gabung ke workspace', 'Join workspace'),
        kind: BtnKind.primary,
        expand: true,
        busy: busy,
        onPressed: onJoin,
      ),
      const SizedBox(height: S.s3),
      Text(
        _footnote(p, signedIn),
        style: T.small,
        textAlign: TextAlign.center,
      ),
    ],
  );
}

class _DesktopValid extends StatelessWidget {
  const _DesktopValid({
    required this.p,
    required this.signedIn,
    required this.busy,
    required this.onJoin,
  });

  final InvitePreview p;
  final bool signedIn;
  final bool busy;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final features = _featureItems();
    return ConstrainedBox(
      key: const ValueKey('invite-desktop-card'),
      constraints: const BoxConstraints(maxWidth: 940),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(S.rLg),
          border: Border.all(color: C.border),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 11,
                child: Padding(
                  padding: const EdgeInsets.all(S.s7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: C.accentSubtle,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.mail_outline,
                              size: 14,
                              color: C.accentText,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              tr('Undangan workspace', 'Workspace invitation'),
                              style: T.smallStrong.copyWith(
                                color: C.accentText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: S.s5),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          WorkspaceMark(p.workspaceName, size: 56, url: p.avatarUrl),
                          const SizedBox(width: S.s4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.inviterName.isEmpty
                                      ? tr(
                                          'Kamu diundang ke workspace',
                                          'You are invited to',
                                        )
                                      : tr(
                                          '${p.inviterName} mengundangmu ke',
                                          '${p.inviterName} invited you to',
                                        ),
                                  style: T.body.copyWith(
                                    color: C.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Semantics(
                                  header: true,
                                  child: Text(
                                    p.workspaceName,
                                    style: T.display,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (p.description.isNotEmpty) ...[
                        const SizedBox(height: S.s4),
                        Text(
                          p.description,
                          style: T.body.copyWith(
                            color: C.textSecondary,
                            fontSize: 15,
                          ),
                        ),
                      ],
                      const SizedBox(height: S.s5),
                      Wrap(
                        spacing: S.s2,
                        runSpacing: S.s2,
                        children: [
                          _MetaPill(
                            icon: Icons.people_outline,
                            label: tr(
                              '${p.memberCount} anggota sudah di sini',
                              '${enCount(p.memberCount, 'member')} already here',
                            ),
                          ),
                          if (p.expiresAt != null)
                            _MetaPill(
                              icon: Icons.schedule_outlined,
                              label: tr(
                                'Berlaku sampai ${dayMonth(p.expiresAt!)}, ${hhmm(p.expiresAt!)}',
                                'Valid until ${dayMonth(p.expiresAt!)}, ${hhmm(p.expiresAt!)}',
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: S.s6),
                      Btn(
                        tr('Gabung ke workspace', 'Join workspace'),
                        kind: BtnKind.primary,
                        expand: true,
                        busy: busy,
                        onPressed: onJoin,
                      ),
                      if (_footnote(p, signedIn).isNotEmpty) ...[
                        const SizedBox(height: S.s3),
                        Text(
                          _footnote(p, signedIn),
                          style: T.small,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                flex: 9,
                child: Container(
                  color: C.accentDefault,
                  padding: const EdgeInsets.all(S.s7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tr('Yang ada di workspace ini', 'Inside this workspace'),
                        style: T.heading,
                      ),
                      const SizedBox(height: S.s2),
                      Text(
                        tr(
                          'Semua komunikasi, tugas, jadwal, dan dokumen kelompok tersusun rapi di satu tempat.',
                          'Keep group chat, tasks, schedules, and shared docs organized in one place.',
                        ),
                        style: T.small.copyWith(
                          color: C.dark
                              ? C.textSecondary
                              : const Color(0xFF182A63),
                        ),
                      ),
                      const SizedBox(height: S.s5),
                      for (var i = 0; i < features.length; i++) ...[
                        if (i > 0) const SizedBox(height: S.s3),
                        _FeatureTile(
                          icon: features[i].$1,
                          title: features[i].$2,
                          subtitle: features[i].$3,
                        ),
                      ],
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

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: C.subtle,
      borderRadius: BorderRadius.circular(S.rSm),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: C.icon),
        const SizedBox(width: 6),
        Text(label, style: T.smallStrong),
      ],
    ),
  );
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(S.s3),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(S.rMd),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: C.accentSubtle,
            borderRadius: BorderRadius.circular(S.rSm),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 17, color: C.accentText),
        ),
        const SizedBox(width: S.s3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: T.bodyStrong),
              const SizedBox(height: 2),
              Text(subtitle, style: T.small),
            ],
          ),
        ),
      ],
    ),
  );
}

List<(IconData, String, String)> _featureItems() => [
  (
    Icons.chat_bubble_outline,
    tr('Chat & voice room', 'Group chat & voice room'),
    tr(
      'Diskusi dan panggilan suara kelompok langsung di satu ruang.',
      'Team discussions and instant voice rooms in one place.',
    ),
  ),
  (
    Icons.check,
    tr('Papan tugas', 'Task board'),
    tr(
      'Pemilik tugas, progres, dan deadline jelas untuk semua.',
      'Clear owners, progress tracking, and deadlines for everyone.',
    ),
  ),
  (
    Icons.calendar_today_outlined,
    tr('Kalender bersama', 'Shared calendar'),
    tr(
      'Jadwal rapat dan tenggat kelompok selalu terpantau.',
      'Keep meetings and upcoming deadlines on everyone’s radar.',
    ),
  ),
  (
    Icons.insert_drive_file_outlined,
    tr('File Google kelompok', 'Group Google files'),
    tr(
      'Buka Docs, Sheets, dan Slides langsung dari workspace.',
      'Open Docs, Sheets, and Slides directly inside the workspace.',
    ),
  ),
];

String _footnote(InvitePreview p, bool signedIn) => [
  if (!signedIn)
    tr(
      'Masuk dengan Google dulu, lalu kamu langsung bergabung.',
      'Sign in with Google first, then you will join automatically.',
    ),
  if (p.expiresAt != null)
    tr(
      'Link berlaku sampai ${longDate(p.expiresAt!)}, ${hhmm(p.expiresAt!)}.',
      'Link valid until ${longDate(p.expiresAt!)}, ${hhmm(p.expiresAt!)}.',
    ),
].join(' ');
