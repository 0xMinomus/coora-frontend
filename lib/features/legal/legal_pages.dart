import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../shared/ui.dart';

class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) => const _LegalDocumentScaffold(
    activePath: '/privacy',
    title: 'Privacy Policy',
    subtitle:
        'Effective Date: November 30, 2026 · Team 0xAlpha · STACK 2026 (GDGoC ITB)',
    sections: [
      _LegalSection(
        heading: '1. Overview',
        paragraphs: [
          'Coora Student Space ("Coora") is a web workspace built by Team 0xAlpha (Universitas Udayana) for student coursework coordination. It brings Kanban tasks, check-ins, calendars, availability scheduling, real-time chat, live voice rooms, and Google Workspace embeds into a single workspace at https://www.coora.tech.',
          'This Privacy Policy explains what data Coora collects, how it is processed and protected, and what controls you have over your account and workspace content.',
        ],
      ),
      _LegalSection(
        heading: '2. Information We Collect',
        paragraphs: [
          'Account identity (Google Sign-In only): Coora authenticates users exclusively through Google Sign-In using Authorization Code flow with PKCE S256. We store your email address, display name, unique username handle, and optional profile avatar URL. Coora does not use or store account passwords.',
          'Workspace content you create: To deliver group collaboration features, our backend (https://api.coora.tech) stores workspaces, memberships, invite tokens, Kanban tasks, progress percentages, blocker check-ins, calendar schedules, availability slots, chat messages, and quota-capped file attachments and voice notes uploaded directly in chat.',
        ],
      ),
      _LegalSection(
        heading: '3. Google Workspace and Google Drive Usage',
        paragraphs: [
          'Connecting Google Drive is requested separately from sign-in and only when you choose to create or link a Google Docs, Sheets, or Slides file.',
          'Coora requests only the minimal https://www.googleapis.com/auth/drive.file scope, which limits access strictly to files you create or explicitly open with Coora. Coora stores only the Google file link metadata and your OAuth tokens encrypted at rest with AES-256-GCM.',
          'Your Google Docs, Sheets, and Slides document contents remain inside your own Google Drive and are rendered inside Coora using Google embed URLs. Document bodies are never copied into Coora PostgreSQL storage.',
        ],
      ),
      _LegalSection(
        heading: '4. Voice Rooms and YouTube Music Jam',
        paragraphs: [
          'Group voice rooms stream real-time WebRTC audio through LiveKit Cloud. Coora does not record voice room audio to PostgreSQL; only temporary active room presence is tracked while members are in a call.',
          'If you use the optional YouTube Music Jam panel inside a voice room, playback runs inside an embedded player with per-user mute and volume controls.',
        ],
      ),
      _LegalSection(
        heading: '5. Interactive Demo Mode (Local Browser Only)',
        paragraphs: [
          'Coora provides a "Continue as Demo" option from the sign-in screen so visitors can explore a pre-seeded sample workspace ("RPL Kelompok 3") without a Google account.',
          'Demo Mode runs 100% locally in your browser. Actions taken in Demo Mode are stored only in browser local storage and are never transmitted to Coora backend servers or PostgreSQL.',
        ],
      ),
      _LegalSection(
        heading: '6. Notifications and Essential Cookies',
        paragraphs: [
          'Optional Web Push notifications use standard browser push subscriptions managed in Settings so you can receive mention and deadline alerts. Outbound push endpoints are validated against SSRF IP allowlists.',
          'Coora sets a minimal session-state cookie (coora_auth) for edge origin header handling and uses no third-party advertising trackers.',
        ],
      ),
      _LegalSection(
        heading: '7. Security, Retention, and Account Deletion',
        paragraphs: [
          'All production traffic runs over HTTPS/TLS with short-lived HS256 JWT access tokens, hashed refresh tokens in PostgreSQL, single-use WebSocket tickets, and AES-256-GCM encryption for stored Google OAuth tokens.',
          'You can permanently delete your Coora account at any time from Settings (confirmed by email). Deletion revokes active sessions, removes workspace memberships, deletes stored Google OAuth tokens, and replaces personal profile fields with "Deleted Account" so teammates retain shared task history. If you are the sole owner of a workspace, you must transfer ownership or delete that workspace first.',
        ],
      ),
      _LegalSection(
        heading: '8. Contact',
        paragraphs: [
          'Questions or privacy concerns may be reported through our public repositories at https://github.com/0xMinomus/coora-frontend or via GitHub Private Security Advisories.',
        ],
      ),
    ],
  );
}

class TermsOfServicePage extends StatelessWidget {
  const TermsOfServicePage({super.key});

  @override
  Widget build(BuildContext context) => const _LegalDocumentScaffold(
    activePath: '/terms',
    title: 'Terms of Service',
    subtitle:
        'Effective Date: November 30, 2026 · Team 0xAlpha · STACK 2026 (GDGoC ITB)',
    sections: [
      _LegalSection(
        heading: '1. Acceptance of Terms',
        paragraphs: [
          'By accessing or using Coora Student Space ("Coora") at https://www.coora.tech, including signing in with Google or entering Interactive Demo Mode, you agree to these Terms of Service and our Privacy Policy.',
        ],
      ),
      _LegalSection(
        heading: '2. Eligibility and Accounts',
        paragraphs: [
          'Coora is designed free of charge for university students, coursework groups, and campus organizations.',
          'Live accounts authenticate exclusively via Google Sign-In. You are responsible for maintaining access to your Google account and for activities performed under your profile.',
        ],
      ),
      _LegalSection(
        heading: '3. Workspaces and Acceptable Use',
        paragraphs: [
          'Workspace owners manage member roles and invitations. Invited users can preview a workspace name before joining.',
          'You agree not to upload unlawful, abusive, or infringing content, abuse chat upload or WebSocket rate limits, attempt unauthorized access to another workspace or user data, or disrupt live services.',
        ],
      ),
      _LegalSection(
        heading: '4. Third-Party Services and Content Ownership',
        paragraphs: [
          'You retain full ownership of the tasks, messages, schedules, and Google Workspace files you create or link in Coora.',
          'Google Sign-In, Google Drive/Docs/Sheets/Slides embeds (drive.file scope), LiveKit voice rooms, and YouTube Music Jam embeds remain subject to their respective providers\' terms of service.',
        ],
      ),
      _LegalSection(
        heading: '5. Interactive Demo Mode and Competition Notice',
        paragraphs: [
          'Coora was created for STACK 2026 (Case 1: Smarter Campus and Learning) organized by GDGoC ITB. "Continue as Demo" uses simulated local sample data in your browser for evaluation and preview purposes and may be reset or cleared at any time.',
        ],
      ),
      _LegalSection(
        heading: '6. Availability, Termination, and License',
        paragraphs: [
          'Coora is provided free "as is" and "as available" without uptime guarantees. We may remove abusive accounts or limit service traffic to keep the system stable.',
          'You may stop using Coora and delete your account anytime in Settings. Original application source code is published under the Apache License, Version 2.0 at https://github.com/0xMinomus/coora-frontend and https://github.com/0xMinomus/coora-backend.',
        ],
      ),
      _LegalSection(
        heading: '7. Changes and Contact',
        paragraphs: [
          'We may update these Terms of Service as Coora evolves between competition stages and future releases. Updates take effect when published on this page. Questions can be raised via https://github.com/0xMinomus/coora-frontend.',
        ],
      ),
    ],
  );
}

class _LegalSection {
  const _LegalSection({required this.heading, required this.paragraphs});
  final String heading;
  final List<String> paragraphs;
}

class _LegalDocumentScaffold extends StatelessWidget {
  const _LegalDocumentScaffold({
    required this.activePath,
    required this.title,
    required this.subtitle,
    required this.sections,
  });

  final String activePath;
  final String title;
  final String subtitle;
  final List<_LegalSection> sections;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final signedIn = AppScope.maybeOf(context)?.session.isSignedIn ?? false;
    final onPrivacy = activePath == '/privacy';

    return Scaffold(
      backgroundColor: C.page,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? S.s4 : S.s6,
                vertical: S.s3,
              ),
              decoration: BoxDecoration(
                color: C.surface,
                border: Border(bottom: BorderSide(color: C.border)),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: S.s2,
                      runSpacing: S.s2,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        CooraLogo(
                          onTap: () =>
                              context.go(signedIn ? '/' : '/welcome'),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Btn(
                              compact
                                  ? (onPrivacy ? 'Terms' : 'Privacy')
                                  : (onPrivacy
                                        ? 'Terms of Service'
                                        : 'Privacy Policy'),
                              kind: BtnKind.ghost,
                              onPressed: () =>
                                  context.go(onPrivacy ? '/terms' : '/privacy'),
                            ),
                            const SizedBox(width: S.s2),
                            Btn(
                              signedIn ? 'Back to app' : 'Sign in',
                              kind: BtnKind.secondary,
                              onPressed: () =>
                                  context.go(signedIn ? '/' : '/login'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? S.s4 : S.s6,
                  vertical: compact ? S.s5 : S.s7,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Panel(
                      padding: S.s7,
                      child: SelectionArea(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: T.display.copyWith(
                                fontSize: compact ? 28 : 34,
                                letterSpacing: -0.9,
                              ),
                            ),
                            const SizedBox(height: S.s2),
                            Text(
                              subtitle,
                              style: T.small.copyWith(color: C.textSecondary),
                            ),
                            const SizedBox(height: S.s5),
                            Divider(height: 1, color: C.border),
                            const SizedBox(height: S.s5),
                            for (final section in sections) ...[
                              Text(section.heading, style: T.heading),
                              const SizedBox(height: S.s2),
                              for (final p in section.paragraphs) ...[
                                Text(
                                  p,
                                  style: T.body.copyWith(
                                    color: C.textSecondary,
                                    height: 1.6,
                                  ),
                                ),
                                const SizedBox(height: S.s3),
                              ],
                              const SizedBox(height: S.s3),
                            ],
                            Divider(height: 1, color: C.border),
                            const SizedBox(height: S.s4),
                            Wrap(
                              spacing: S.s4,
                              runSpacing: S.s2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('© 2026 Coora', style: T.small),
                                LegalLink(
                                  onPrivacy
                                      ? 'Read Terms of Service'
                                      : 'Read Privacy Policy',
                                  onTap: () => context.go(
                                    onPrivacy ? '/terms' : '/privacy',
                                  ),
                                ),
                                LegalLink(
                                  signedIn ? 'Back to app' : 'Back to Sign in',
                                  onTap: () =>
                                      context.go(signedIn ? '/' : '/login'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LegalLink extends StatelessWidget {
  const LegalLink(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    mouseCursor: SystemMouseCursors.click,
    borderRadius: BorderRadius.circular(4),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
      child: Text(
        label,
        style: T.smallStrong.copyWith(
          color: C.primaryText,
          decoration: TextDecoration.underline,
          decorationColor: C.primaryText,
        ),
      ),
    ),
  );
}
