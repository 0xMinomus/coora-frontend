import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../shared/ui.dart';
import '../home/home_page.dart';
import 'dialogs.dart';
import 'workspace_frame.dart';
import 'workspace_header.dart';

class _Data {
  _Data(
    this.w,
    this.members,
    this.tasks,
    this.schedules,
    this.files,
    this.blockers,
    this.google,
  );
  final Workspace w;
  final List<Member> members;
  final List<Task> tasks;
  final List<Schedule> schedules;
  final List<GoogleFile> files;
  final List<Checkin> blockers;
  final bool google;
}

/// F-12: ringkasan workspace.
class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key, required this.id});
  final String id;

  Future<_Data> _load(CooraApi api) async {
    final w = await api.workspace(id);
    final r = await Future.wait<Object>([
      api.members(id),
      api.tasks(id),
      api.schedules(id),
      api.blockers(id),
    ]);
    // File dan status Google opsional: kegagalannya tidak boleh menjatuhkan halaman.
    var files = <GoogleFile>[];
    var google = false;
    try {
      files = await api.googleFiles(id);
      google = await api.googleConnected();
    } on ApiError {
      // Kartu file menampilkan keadaan belum terhubung.
    }
    return _Data(
      w,
      r[0] as List<Member>,
      r[1] as List<Task>,
      r[2] as List<Schedule>,
      files,
      (r[3] as List<Checkin>).where((c) => c.isOpenBlocker).toList(),
      google,
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).session.api;
    return Loader<_Data>(
      cacheKey: 'overview-$id',
      skeleton: WorkspaceLoading(id: id),
      load: () async {
        final d = await _load(api);
        pageCache['frame-$id'] = (d.w, d.members);
        return d;
      },
      builder: (context, d, reload) {
        final wide = MediaQuery.sizeOf(context).width >= 1180;
        final names = {for (final m in d.members) m.userId: m.displayName};
        final now = DateTime.now();
        final open =
            d.tasks.where((t) => t.status != TaskStatus.completed).toList()
              ..sort(
                (a, b) => (a.dueAt ?? DateTime(9999)).compareTo(
                  b.dueAt ?? DateTime(9999),
                ),
              );
        final upcoming = d.schedules
            .where((s) => s.endsAt.isAfter(now))
            .toList();

        final done = d.tasks
            .where((t) => t.status == TaskStatus.completed)
            .length;
        final doing = d.tasks
            .where((t) => t.status == TaskStatus.inProgress)
            .length;

        final main = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PanelHead(
                    'Progres kelompok',
                    action: Text(
                      '$done dari ${d.tasks.length} selesai',
                      style: T.smallStrong.copyWith(color: C.textSecondary),
                    ),
                  ),
                  const SizedBox(height: S.s4),
                  StatusSplit(
                    done: done,
                    doing: doing,
                    todo: d.tasks.length - done - doing,
                  ),
                ],
              ),
            ),
            const SizedBox(height: S.s5),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Tugas kelompok', style: T.heading)),
                      TextLink(
                        'Buka papan tugas',
                        onTap: () => context.go('/w/$id/tugas'),
                      ),
                    ],
                  ),
                  const SizedBox(height: S.s3),
                  if (open.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(S.s4),
                      decoration: BoxDecoration(
                        color: C.canvas,
                        borderRadius: BorderRadius.circular(S.rMd),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.tasks.isEmpty
                                ? 'Belum ada tugas di workspace ini'
                                : 'Semua tugas sudah selesai',
                            style: T.bodyStrong,
                          ),
                          const SizedBox(height: S.s1),
                          Text(
                            d.tasks.isEmpty
                                ? 'Buat tugas pertama dari papan tugas supaya pembagian kerja jelas.'
                                : 'Bagus! Buat tugas baru kalau ada langkah berikutnya.',
                            style: T.small,
                          ),
                          const SizedBox(height: S.s3),
                          Btn(
                            'Buat tugas',
                            onPressed: () => context.go('/w/$id/tugas'),
                          ),
                        ],
                      ),
                    ),
                  for (final t in open.take(4))
                    _OpenRow(
                      t: t,
                      owner: names[t.assigneeId] ?? 'Belum ada pemilik',
                      onTap: () => context.go('/w/$id/tugas?t=${t.id}'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: S.s5),
            _FilesCard(
              id: id,
              files: d.files,
              google: d.google,
              reload: reload,
            ),
          ],
        );

        final busyDays = <DateTime>[
          for (final s in d.schedules) s.startsAt,
          for (final t in open)
            if (t.dueAt != null) t.dueAt!,
        ];

        final side = Column(
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Minggu ini', style: T.heading)),
                      TextLink(
                        'Buka kalender',
                        onTap: () => context.go('/w/$id/kalender'),
                      ),
                    ],
                  ),
                  const SizedBox(height: S.s3),
                  WeekStrip(markedDays: busyDays),
                  const SizedBox(height: S.s3),
                  if (upcoming.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(S.s3),
                      decoration: BoxDecoration(
                        color: C.canvas,
                        borderRadius: BorderRadius.circular(S.rSm),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Belum ada jadwal mendatang.',
                              style: T.small,
                            ),
                          ),
                          TextLink(
                            'Buat jadwal',
                            onTap: () => context.go('/w/$id/kalender'),
                          ),
                        ],
                      ),
                    ),
                  for (final s in upcoming.take(3)) ScheduleRow(s),
                ],
              ),
            ),
            const SizedBox(height: S.s4),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Butuh perhatian', style: T.heading),
                  const SizedBox(height: S.s3),
                  if (d.blockers.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(S.s3),
                      decoration: BoxDecoration(
                        color: C.successBg,
                        borderRadius: BorderRadius.circular(S.rSm),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.check_circle_outline,
                            size: 18,
                            color: C.success,
                          ),
                          const SizedBox(width: S.s2),
                          Expanded(
                            child: Text(
                              'Belum ada hambatan terbuka di workspace ini.',
                              style: T.small.copyWith(color: C.success),
                            ),
                          ),
                        ],
                      ),
                    ),
                  for (final b in d.blockers.take(4))
                    Padding(
                      padding: const EdgeInsets.only(bottom: S.s2),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.flag_outlined,
                            size: 18,
                            color: C.warning,
                          ),
                          const SizedBox(width: S.s3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${b.authorName}: ${b.blockerText}',
                                  style: T.bodyStrong,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${b.taskTitle} · ${relativeTime(b.createdAt)}',
                                  style: T.small,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          TextLink(
                            'Bantu',
                            onTap: () =>
                                context.go('/w/$id/tugas?t=${b.taskId}'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );

        return SingleChildScrollView(
          padding: pagePadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WorkspaceHeader(w: d.w, members: d.members),
              const SizedBox(height: S.s5),
              PageEnter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!d.google) ...[
                      _GoogleBanner(fileCount: d.files.length, reload: reload),
                      const SizedBox(height: S.s5),
                    ],
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 16, child: main),
                          const SizedBox(width: S.s5),
                          Expanded(flex: 9, child: side),
                        ],
                      )
                    else ...[
                      main,
                      const SizedBox(height: S.s5),
                      side,
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OpenRow extends StatelessWidget {
  const _OpenRow({required this.t, required this.owner, required this.onTap});
  final Task t;
  final String owner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = dueChip(t.dueAt);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(S.rSm),
      hoverColor: C.canvas,
      focusColor: C.selected,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: S.s2, vertical: 10),
        child: Row(
          children: [
            StatusRing(t.status),
            const SizedBox(width: S.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    style: T.bodyStrong,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '$owner · ${t.status.label}',
                    style: T.small,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: S.s2),
            Chip2(label, tone: tone),
          ],
        ),
      ),
    );
  }
}

class _GoogleBanner extends StatelessWidget {
  const _GoogleBanner({required this.fileCount, required this.reload});
  final int fileCount;
  final VoidCallback reload;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          fileCount > 0
              ? 'File kelompok butuh akses'
              : 'Hubungkan Google untuk file kelompok',
          style: T.bodyStrong,
        ),
        Text(
          fileCount > 0
              ? 'Hubungkan akun Google untuk membuka $fileCount file kelompok. Tugas tetap bisa dipakai.'
              : 'Docs, Sheets, dan Slides kelompok bisa dibuka dari sini. Tugas tetap bisa dipakai tanpa ini.',
          style: T.small,
        ),
      ],
    );
    final btn = Btn(
      'Hubungkan Google',
      onPressed: () async {
        await connectGoogle(context);
        reload();
      },
    );
    return Panel(
      color: C.warningBg,
      padding: S.s4,
      child: isCompact(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                text,
                const SizedBox(height: S.s3),
                btn,
              ],
            )
          : Row(
              children: [
                const Icon(Icons.insert_drive_file_outlined, color: C.warning),
                const SizedBox(width: S.s3),
                Expanded(child: text),
                const SizedBox(width: S.s3),
                btn,
              ],
            ),
    );
  }
}

class _FilesCard extends StatelessWidget {
  const _FilesCard({
    required this.id,
    required this.files,
    required this.google,
    required this.reload,
  });
  final String id;
  final List<GoogleFile> files;
  final bool google;
  final VoidCallback reload;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('File kelompok', style: T.heading)),
            TextLink('Kelola file', onTap: () => context.go('/w/$id/file')),
          ],
        ),
        const SizedBox(height: S.s3),
        if (files.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(S.s4),
            decoration: BoxDecoration(
              color: C.canvas,
              borderRadius: BorderRadius.circular(S.rMd),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Belum ada file Google yang ditautkan.',
                  style: T.body.copyWith(color: C.textSecondary),
                ),
                const SizedBox(height: S.s3),
                Btn('Tambah file', onPressed: () => context.go('/w/$id/file')),
              ],
            ),
          ),
        for (final f in files.take(4))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: S.s1),
            child: Row(
              children: [
                const Icon(
                  Icons.insert_drive_file_outlined,
                  size: 20,
                  color: C.icon,
                ),
                const SizedBox(width: S.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.title,
                        style: T.bodyStrong,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(f.typeLabel, style: T.small),
                    ],
                  ),
                ),
                if (!google) const Chip2('Butuh akses', tone: Tone.warning),
                if (f.webViewUrl.isNotEmpty)
                  TextLink(
                    'Buka di Google',
                    onTap: () => web.window.open(f.webViewUrl, '_blank'),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}
