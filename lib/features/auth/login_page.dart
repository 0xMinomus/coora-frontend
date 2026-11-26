import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../shared/ui.dart';
import 'auth_form.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final form = Padding(
      padding: const EdgeInsets.all(S.s5),
      child: Column(
        children: [
          const Align(alignment: Alignment.centerLeft, child: CooraLogo()),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (session.expired) ...[
                        Container(
                          width: double.infinity,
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
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: C.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth < 1000) {
              return ColoredBox(color: C.surface, child: form);
            }
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: C.surface,
                        borderRadius: BorderRadius.circular(S.rLg),
                        border: Border.all(color: C.border),
                      ),
                      child: form,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(child: _AnswerPanel()),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Panel kanan: pertanyaan grup chat dijawab oleh fitur nyata (desain F-01).
class _AnswerPanel extends StatelessWidget {
  const _AnswerPanel();

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: C.accentDefault,
      borderRadius: BorderRadius.circular(S.rLg),
    ),
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(S.s7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'Nggak perlu tanya ulang di grup chat.',
              'No need to ask twice in group chat.',
            ),
            style: T.display,
          ),
          const SizedBox(height: S.s3),
          Text(
            tr(
              'Tugas, jadwal, dan file kelompok jelas di satu workspace.',
              'Group tasks, schedules, and files clear in one workspace.',
            ),
            style: T.body.copyWith(
              color: C.dark ? C.text : const Color(0xFF182A63),
              fontSize: 16,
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
              'Raka, tenggat besok. Progress: butuh akses dataset.',
              'Raka, due tomorrow. Progress: need dataset access.',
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
              'Saturday, 19:00 to 20:00 in group voice room',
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
            label: tr('File Google', 'Google Files'),
            badge: 'Docs',
            title: tr('Laporan akhir Basis Data', 'Database final report'),
            meta: tr(
              'Google Docs, diedit Sinta 5 menit lalu',
              'Google Docs, edited by Sinta 5m ago',
            ),
          ),
        ],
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
      padding: const EdgeInsets.only(bottom: S.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Avatar(who),
          const SizedBox(width: S.s2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: C.accentSubtle,
                    borderRadius: BorderRadius.circular(S.rMd),
                  ),
                  child: Text(
                    '$who: $ask',
                    style: T.small.copyWith(color: C.text),
                  ),
                ),
                const SizedBox(height: S.s1),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(S.s3),
                  decoration: BoxDecoration(
                    color: C.surface,
                    borderRadius: BorderRadius.circular(S.rMd),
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
