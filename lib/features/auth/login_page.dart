import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../shared/ui.dart';
import '../legal/legal_pages.dart';
import 'auth_form.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final form = _FormSide(expired: session.expired);
    return Scaffold(
      backgroundColor: C.surface,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth < 1000) return form;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 5, child: form),
                const Expanded(flex: 7, child: _AnswerPanel()),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Sisi kiri: logo kembali ke landing, form Google, dan tiga fakta singkat
/// yang benar tentang izin dan data.
class _FormSide extends StatelessWidget {
  const _FormSide({required this.expired});
  final bool expired;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final facts = [
      (
        Icons.check_circle_outline,
        tr('Gratis untuk kelompok mahasiswa', 'Free for student groups'),
      ),
      (
        Icons.folder_shared_outlined,
        tr(
          'Izin Google Drive diminta terpisah, hanya saat perlu',
          'Google Drive access is asked for separately, only when needed',
        ),
      ),
      (
        Icons.mic_off_outlined,
        tr('Audio voice room tidak direkam', 'Voice room audio is not recorded'),
      ),
    ];
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? S.s5 : S.s7,
        vertical: S.s5,
      ),
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: CooraLogo(onTap: () => context.go('/welcome')),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: S.s5),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (expired) ...[
                        Container(
                          padding: const EdgeInsets.all(S.s3),
                          decoration: BoxDecoration(
                            color: C.warningBg,
                            borderRadius: BorderRadius.circular(S.rSm),
                          ),
                          child: Text(
                            tr(
                              'Sesimu berakhir. Masuk lagi untuk lanjut.',
                              'Your session expired. Sign in again to continue.',
                            ),
                            style: T.smallStrong.copyWith(color: C.warning),
                          ),
                        ),
                        const SizedBox(height: S.s5),
                      ],
                      const AuthForm(),
                      const SizedBox(height: S.s6),
                      Divider(height: 1, color: C.border),
                      const SizedBox(height: S.s5),
                      for (final (icon, text) in facts)
                        Padding(
                          padding: const EdgeInsets.only(bottom: S.s3),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(icon, size: 18, color: C.primaryText),
                              const SizedBox(width: S.s3),
                              Expanded(
                                child: Text(
                                  text,
                                  style: T.body.copyWith(
                                    fontSize: 14,
                                    color: C.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: S.s4,
              runSpacing: S.s2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('© 2026 Coora', style: T.small),
                LegalLink(
                  'Privacy Policy',
                  onTap: () => context.push('/privacy'),
                ),
                LegalLink(
                  'Terms of Service',
                  onTap: () => context.push('/terms'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Panel kanan: pertanyaan grup chat dijawab oleh fitur nyata (desain F-01),
/// di atas biru merek yang sama dengan landing page.
class _AnswerPanel extends StatelessWidget {
  const _AnswerPanel();

  @override
  Widget build(BuildContext context) => Container(
    color: C.brandBand,
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: S.s7, vertical: S.s7),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'Nggak perlu tanya ulang di grup chat.',
                  'No need to ask twice in the group chat.',
                ),
                style: T.display.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -1.2,
                ),
              ),
              const SizedBox(height: S.s3),
              Text(
                tr(
                  'Tugas, jadwal, dan file kelompok jelas di satu workspace.',
                  'Group tasks, schedules, and files, clear in one workspace.',
                ),
                style: T.body.copyWith(
                  color: Colors.white,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: S.s6),
              _QA(
                order: 1,
                who: 'Dewi',
                ask: tr(
                  'Bagian query jadi siapa yang pegang? Udah sampai mana?',
                  'Who is handling the query part? How far along is it?',
                ),
                icon: Icons.check,
                label: tr('Papan tugas', 'Task board'),
                badge: tr('Sedang dikerjakan', 'In progress'),
                title: tr('Query agregasi penjualan', 'Sales aggregation query'),
                meta: tr(
                  'Raka, tenggat besok. Progres: butuh akses dataset.',
                  'Raka, due tomorrow. Progress: needs dataset access.',
                ),
              ),
              _QA(
                order: 2,
                who: 'Sinta',
                ask: tr(
                  'Rapat progresnya jadi jam berapa?',
                  'What time is the progress meeting?',
                ),
                icon: Icons.calendar_today_outlined,
                label: tr('Kalender bersama', 'Shared calendar'),
                badge: tr('Sab 21', 'Sat 21'),
                title: tr('Rapat progres mingguan', 'Weekly progress sync'),
                meta: tr(
                  'Sabtu, 19.00 sampai 20.00 di voice room kelompok',
                  'Saturday, 19:00 to 20:00 in the group voice room',
                ),
              ),
              _QA(
                order: 3,
                who: 'Bayu',
                ask: tr(
                  'Link Docs laporan yang terbaru yang mana ya?',
                  'Which Docs link is the latest report?',
                ),
                icon: Icons.insert_drive_file_outlined,
                label: tr('File Google', 'Google files'),
                badge: 'Docs',
                title: tr('Laporan akhir Basis Data', 'Database final report'),
                meta: tr(
                  'Google Docs, diedit Sinta 5 menit lalu',
                  'Google Docs, edited by Sinta 5 min ago',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _QA extends StatelessWidget {
  const _QA({
    required this.order,
    required this.who,
    required this.ask,
    required this.icon,
    required this.label,
    required this.badge,
    required this.title,
    required this.meta,
  });
  final int order;
  final String who, ask, label, badge, title, meta;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Reveal(
    order: order,
    child: Padding(
      padding: const EdgeInsets.only(bottom: S.s5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(
              color: Color(0xFFFFFFFF),
              shape: BoxShape.circle,
            ),
            child: Avatar(who, size: 30),
          ),
          const SizedBox(width: S.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Pertanyaan: gelembung gelap tembus pandang di atas biru
                // merek (teks putih 6,8:1; versi putih tembus hanya 4:1).
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .16),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(4),
                      topRight: Radius.circular(14),
                      bottomLeft: Radius.circular(14),
                      bottomRight: Radius.circular(14),
                    ),
                  ),
                  child: Text(
                    '$who: $ask',
                    style: T.small.copyWith(color: Colors.white, fontSize: 14),
                  ),
                ),
                const SizedBox(height: S.s2),
                // Jawaban: kartu fitur yang terangkat.
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(S.s4),
                  decoration: BoxDecoration(
                    color: C.surface,
                    borderRadius: BorderRadius.circular(S.rMd),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33081638),
                        blurRadius: 24,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(icon, size: 14, color: C.accentText),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              label,
                              style: T.smallStrong.copyWith(
                                color: C.accentText,
                              ),
                            ),
                          ),
                          Chip2(badge),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(title, style: T.bodyStrong),
                      Text(meta, style: T.small),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Dipakai setelah login: gabung ke undangan yang tertunda bila ada.
Future<void> finishSignIn(BuildContext context) async {
  final scope = AppScope.of(context);
  if (scope.session.needsProfileSetup) {
    if (context.mounted) context.go('/complete-profile');
    return;
  }
  final invite = scope.session.pendingInvite;
  if (invite == null) {
    if (context.mounted) context.go('/');
    return;
  }
  await scope.session.setPendingInvite(null);
  try {
    final w = await scope.session.api.acceptInvite(invite);
    await scope.home.refresh();
    if (context.mounted) {
      context.go('/w/${w.id}');
      toast(
        context,
        tr('Kamu sudah bergabung ke ${w.name}.', 'You joined ${w.name}.'),
      );
    }
  } catch (e) {
    if (context.mounted) {
      context.go('/');
      toast(
        context,
        tr('Gagal bergabung: ${errorText(e)}', 'Failed to join: ${errorText(e)}'),
      );
    }
  }
}
