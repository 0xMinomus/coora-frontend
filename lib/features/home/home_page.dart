import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../shared/blocks.dart';
import '../../shared/ui.dart';
import '../workspace/dialogs.dart';

/// F-02 (baru daftar) dan F-03 (sudah berjalan).
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Loader<HomeData>(
      cacheKey: 'home',
      load: scope.home.ensureLoaded,
      builder: (context, _, _) => ListenableBuilder(
        listenable: scope.home,
        builder: (context, _) {
          // Data dikosongkan saat keluar, sebelum router pindah ke halaman masuk.
          final d = scope.home.data;
          if (d == null) return const SkeletonPage();
          final name = scope.session.user?.displayName.split(' ').first ?? '';
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: pagePadding(context),
                sliver: SliverList.list(
                  children: [
                    RepaintBoundary(
                      child: Reveal(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                tr('Halo, $name', 'Hi, $name'),
                                style: T.title,
                              ),
                            ),
                            const SizedBox(height: S.s2),
                            Text(
                              _summary(d),
                              style: T.body.copyWith(
                                color: C.textSecondary,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: S.s5),
                    RepaintBoundary(
                      child: Reveal(
                        order: 2,
                        child: d.hasWorkspace ? _Running(d: d) : _Fresh(d: d),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _summary(HomeData d) {
    final today = longDate(DateTime.now()).split(' ').take(3).join(' ');
    if (!d.hasWorkspace) {
      return tr(
        '$today. Akunmu sudah siap. Mulai dari kelompok pertamamu, atau gabung lewat link dari temanmu.',
        '$today. Your account is ready. Start your first group workspace or join with a link from a teammate.',
      );
    }
    return tr(
      '$today. Ini yang perlu kamu kerjakan dan pantau di kelompokmu.',
      '$today. Here is what needs your attention across your workspaces.',
    );
  }
}

Widget _twoCol(BuildContext context, Widget main, Widget side) {
  if (MediaQuery.sizeOf(context).width < 1180) {
    return Column(
      children: [
        main,
        const SizedBox(height: S.s5),
        side,
      ],
    );
  }
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(flex: 16, child: main),
      const SizedBox(width: S.s4),
      Expanded(flex: 10, child: side),
    ],
  );
}

/// Satu tugas paling mendesak, supaya pengguna langsung tahu harus mulai dari mana.
class _NextUp extends StatelessWidget {
  const _NextUp(this.t);
  final HomeTask t;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            tr('Kerjakan dulu: ${t.title}', 'Up next: ${t.title}'),
            style: T.heading.copyWith(
              color: Colors.white,
              fontSize: compact ? 20 : 24,
              height: 1.2,
              letterSpacing: -.4,
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: S.s2),
        Text(
          tr(
            '${_dueSentence(t)} di ${t.workspaceName}. Status: ${t.status.label.toLowerCase()}.',
            '${_dueSentence(t)} in ${t.workspaceName}. Status: ${t.status.label.toLowerCase()}.',
          ),
          style: T.body.copyWith(color: C.onPrimaryMuted, fontSize: 14),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    final open = Btn(
      tr('Buka tugas', 'Open task'),
      kind: BtnKind.onAccent,
      expand: compact,
      onPressed: () => context.go('/w/${t.workspaceId}/tasks?t=${t.id}'),
    );
    return Container(
      padding: const EdgeInsets.all(S.s5),
      decoration: BoxDecoration(
        color: C.primary,
        borderRadius: BorderRadius.circular(S.rLg),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                text,
                const SizedBox(height: S.s4),
                open,
              ],
            )
          : Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: S.s5),
                open,
              ],
            ),
    );
  }
}

class _Fresh extends StatelessWidget {
  const _Fresh({required this.d});
  final HomeData d;

  @override
  Widget build(BuildContext context) => _twoCol(
    context,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Checklist(d: d),
        const SizedBox(height: S.s5),
        Panel(
          color: C.subtle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Nanti beranda ini berisi', 'What you will see here'),
                style: T.heading,
              ),
              const SizedBox(height: S.s3),
              for (final (icon, title, body) in [
                (
                  Icons.check_circle_outline,
                  tr('Tugasmu', 'Your tasks'),
                  tr(
                    'Dari semua kelompok, urut deadline terdekat.',
                    'Across all groups, sorted by nearest deadline.',
                  ),
                ),
                (
                  Icons.calendar_today_outlined,
                  tr('Jadwal terdekat', 'Upcoming schedule'),
                  tr(
                    'Rapat, deadline, dan voice yang sedang aktif.',
                    'Meetings, deadlines, and active voice rooms.',
                  ),
                ),
                (
                  Icons.flag_outlined,
                  tr('Butuh perhatian', 'Needs attention'),
                  tr(
                    'Masalah dan tugas yang lewat deadline.',
                    'Problems and overdue tasks.',
                  ),
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: S.s3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 18, color: C.icon),
                      const SizedBox(width: S.s3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: T.bodyStrong),
                            Text(body, style: T.small),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
    const _JoinCard(),
  );
}

/// Langkah awal F-02 dan F-11. Anggota undangan tidak punya langkah undang.
class _Checklist extends StatelessWidget {
  const _Checklist({required this.d});
  final HomeData d;

  @override
  Widget build(BuildContext context) {
    final first = d.workspaces.firstOrNull;
    final canInvite = first == null || first.myRole == 'owner';
    final steps =
        <({
          String title,
          String body,
          bool done,
          String cta,
          IconData? icon,
          VoidCallback go,
        })>[
          (
            title: tr('Buat workspace kelompok', 'Create a group workspace'),
            body: tr(
              'Beri nama sesuai mata kuliah atau proyek.',
              'Name it after your course or project.',
            ),
            done: d.hasWorkspace,
            cta: tr('Buat workspace', 'Create workspace'),
            icon: Icons.add,
            go: () async {
              final id = await showCreateWorkspace(context);
              if (id != null && context.mounted) context.go('/w/$id');
            },
          ),
          if (canInvite)
            (
              title: tr('Undang anggota', 'Invite members'),
              body: tr(
                'Bagikan link ke grup WhatsApp kelompokmu.',
                'Share the invite link with your group chat.',
              ),
              done: d.hasInvited,
              cta: tr('Buka workspace', 'Open workspace'),
              icon: null,
              go: () => context.go('/w/${first?.id}'),
            ),
          if (!demoMode)
            (
              title: tr('Hubungkan file Google', 'Connect Google files'),
              body: tr(
                'Docs, Sheets, dan Slides yang sudah kelompok pakai.',
                'Docs, Sheets, and Slides your group uses.',
              ),
              done: d.googleConnected,
              cta: tr('Hubungkan Google', 'Connect Google'),
              icon: Icons.add,
              go: () => connectGoogle(context),
            ),
          (
            title: tr('Buat tugas pertama', 'Create first task'),
            body: tr(
              'Isi pemilik dan deadline supaya mudah dilacak.',
              'Assign an owner and deadline to keep track.',
            ),
            done: d.hasTask,
            cta: tr('Buka papan tugas', 'Open task board'),
            icon: null,
            go: () => context.go('/w/${first?.id}/tasks'),
          ),
        ];
    final next = steps.indexWhere((s) => !s.done);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Langkah awal', 'Getting started'),
                  style: T.heading,
                ),
              ),
              Text(
                tr(
                  '${steps.where((s) => s.done).length} dari ${steps.length}',
                  '${steps.where((s) => s.done).length} of ${steps.length}',
                ),
                style: T.small,
              ),
            ],
          ),
          const SizedBox(height: S.s3),
          for (final (i, s) in steps.indexed)
            _Step(
              title: s.title,
              body: s.body,
              done: s.done,
              active: i == next,
              action: i == next
                  ? Btn(
                      s.cta,
                      kind: BtnKind.primary,
                      icon: s.icon,
                      onPressed: s.go,
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.title,
    required this.body,
    this.active = false,
    this.done = false,
    this.action,
  });
  final String title, body;
  final bool active, done;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: T.bodyStrong.copyWith(
            color: active ? C.text : C.textSecondary,
          ),
        ),
        Text(body, style: T.small),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: S.s3),
      child: Row(
        children: [
          StatusRing(
            done
                ? TaskStatus.completed
                : active
                ? TaskStatus.inProgress
                : TaskStatus.notStarted,
            size: 20,
          ),
          const SizedBox(width: S.s3),
          Expanded(child: text),
          if (action != null && !isCompact(context)) action!,
        ],
      ),
    ).withCompactAction(context, action);
  }
}

extension on Widget {
  Widget withCompactAction(BuildContext c, Widget? action) {
    if (action == null || !isCompact(c)) return this;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        this,
        action,
        const SizedBox(height: S.s2),
      ],
    );
  }
}

class _JoinCard extends StatefulWidget {
  const _JoinCard();
  @override
  State<_JoinCard> createState() => _JoinCardState();
}

class _JoinCardState extends State<_JoinCard> {
  final _link = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _join() {
    final raw = _link.text.trim();
    final token = Uri.tryParse(raw)?.queryParameters['token'] ?? '';
    if (token.isEmpty) {
      setState(
        () => _error = tr(
          'Tempel link undangan yang lengkap.',
          'Paste the full invite link.',
        ),
      );
      return;
    }
    context.go(
      Uri(path: '/invite', queryParameters: {'token': token}).toString(),
    );
  }

  @override
  Widget build(BuildContext context) => Panel(
    color: C.accentSubtle,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Diundang ke kelompok?', 'Invited to a group?'), style: T.heading),
        const SizedBox(height: S.s4),
        FieldLabel(tr('Link undangan', 'Invite link')),
        TextField(
          controller: _link,
          style: T.body,
          onSubmitted: (_) => _join(),
          decoration: InputDecoration(
            hintText: tr(
              'Tempel link dari grup kelompokmu',
              'Paste the link from your group chat',
            ),
            errorText: _error,
          ),
        ),
        const SizedBox(height: S.s2),
        Btn(tr('Gabung', 'Join'), onPressed: _join),
      ],
    ),
  );
}

class _Running extends StatelessWidget {
  const _Running({required this.d});
  final HomeData d;

  static int _rank(HomeTask t) => switch (t.urgency) {
    'overdue' => 0,
    'due_soon' => 1,
    _ => 2,
  };

  @override
  Widget build(BuildContext context) {
    final sorted = [...d.myTasks]
      ..sort((a, b) {
        final byRank = _rank(a) - _rank(b);
        if (byRank != 0) return byRank;
        return (a.dueAt ?? DateTime(9999)).compareTo(b.dueAt ?? DateTime(9999));
      });
    final next = sorted.firstOrNull;
    final rest = sorted.skip(1).take(6).toList();
    final firstWorkspace = d.workspaces.firstOrNull;
    final showSetup =
        !d.googleConnected ||
        !d.hasTask ||
        (!d.hasInvited && firstWorkspace?.myRole == 'owner');
    final allTasks = firstWorkspace == null
        ? null
        : TextLink(
            tr('Lihat semua', 'View all'),
            onTap: () => context.go('/w/${firstWorkspace.id}/tasks'),
          );

    return _twoCol(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showSetup) ...[
            _Checklist(d: d),
            const SizedBox(height: S.s4),
          ],
          if (next != null)
            _NextUp(next)
          else
            SectionCard(
              title: tr('Tugasmu', 'Your tasks'),
              action: allTasks,
              child: EmptyNote(
                icon: Icons.check_circle_outline,
                title: tr(
                  'Belum ada tugas atas namamu',
                  'No tasks assigned to you',
                ),
                body: tr(
                  'Ambil satu atau buat tugas baru di papan tugas kelompok.',
                  'Claim a task or create one on your group board.',
                ),
                action: firstWorkspace == null
                    ? null
                    : Btn(
                        tr('Buka papan tugas', 'Open task board'),
                        onPressed: () =>
                            context.go('/w/${firstWorkspace.id}/tasks'),
                      ),
              ),
            ),
          if (rest.isNotEmpty) ...[
            const SizedBox(height: S.s4),
            SectionCard(
              title: tr('Tugas lainnya', 'Other tasks'),
              count: rest.length,
              action: allTasks,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: withDividers(rest.map(_TaskRow.new)),
              ),
            ),
          ],
          const SizedBox(height: S.s4),
          SectionCard(
            title: tr('Workspace-mu', 'Your workspaces'),
            count: d.workspaces.length,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: withDividers(d.workspaces.map(_WorkspaceCard.new)),
            ),
          ),
          const SizedBox(height: S.s4),
          const _RecentActivity(),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (d.voice.isNotEmpty) _VoiceNow(d.voice.first),
          _CalendarCard(schedules: d.schedules, tasks: d.myTasks),
          const SizedBox(height: S.s4),
          _Attention(d.attention),
          const SizedBox(height: S.s4),
          _Guide(workspaceId: firstWorkspace?.id),
        ],
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow(this.t);
  final HomeTask t;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = dueChip(t.dueAt);
    return ListRow(
      label: '${t.title}, ${t.workspaceName}, ${t.status.label}, $label',
      onTap: () => context.go('/w/${t.workspaceId}/tasks?t=${t.id}'),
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
                  tr(
                    '${t.status.label} di ${t.workspaceName}',
                    '${t.status.label} in ${t.workspaceName}',
                  ),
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
    );
  }
}

class _WorkspaceCard extends StatelessWidget {
  const _WorkspaceCard(this.w);
  final WorkspaceSummary w;

  @override
  Widget build(BuildContext context) => ListRow(
    label: tr(
      '${w.name}, ${w.completedTasks} dari ${w.totalTasks} selesai',
      '${w.name}, ${w.completedTasks} of ${w.totalTasks} done',
    ),
    onTap: () => context.go('/w/${w.id}'),
    child: Row(
      children: [
        WorkspaceMark(w.name, size: 36, url: w.avatarUrl),
        const SizedBox(width: S.s3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      w.name,
                      style: T.bodyStrong,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: S.s2),
                  Text('${w.progress}%', style: T.smallStrong),
                ],
              ),
              const SizedBox(height: 6),
              ProgressLine(value: w.progress, height: 4),
              const SizedBox(height: 6),
              Text(
                [
                  tr(
                    '${w.completedTasks} dari ${w.totalTasks} selesai',
                    '${w.completedTasks} of ${w.totalTasks} done',
                  ),
                  tr('${w.memberCount} anggota', enCount(w.memberCount, 'member')),
                  if (w.openBlockers > 0)
                    tr('${w.openBlockers} masalah', enCount(w.openBlockers, 'problem')),
                ].join(', '),
                style: T.small,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _VoiceNow extends StatelessWidget {
  const _VoiceNow(this.v);
  final VoiceNow v;

  @override
  Widget build(BuildContext context) {
    final presence = AppScope.of(context).voicePresence;
    return ListenableBuilder(
      listenable: presence,
      builder: (context, _) {
        final live = presence.statusOf(v.workspaceId);
        final count = live == null ? v.count : live.participants.length;
        if (count <= 0) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: S.s4),
          child: Panel(
            color: C.accentSubtle,
            padding: S.s4,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => context.go('/w/${v.workspaceId}/voice'),
                child: Row(
                  children: [
                    Icon(Icons.mic_none, size: 20, color: C.accentText),
                    const SizedBox(width: S.s3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('$count orang di voice', '$count in voice'),
                            style: T.bodyStrong,
                          ),
                          Text(
                            v.workspaceName,
                            style: T.small.copyWith(color: C.accentText),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({required this.schedules, required this.tasks});
  final List<Schedule> schedules;
  final List<HomeTask> tasks;

  @override
  Widget build(BuildContext context) {
    final busy = <DateTime>[
      for (final s in schedules) s.startsAt,
      for (final t in tasks)
        if (t.dueAt != null) t.dueAt!,
    ];
    return SectionCard(
      title: tr('Kalender saya', 'My calendar'),
      action: TextLink(
        tr('Buka kalender', 'Open calendar'),
        onTap: () => context.go('/calendar'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(S.s3, S.s3, S.s3, S.s2),
            child: WeekStrip(markedDays: busy),
          ),
          const Divider(height: 1),
          if (schedules.isEmpty)
            EmptyNote(
              icon: Icons.event_outlined,
              title: tr('Belum ada jadwal', 'No schedules yet'),
              body: tr(
                'Jadwal kelompok terdekat akan muncul di sini.',
                'Upcoming group events will show up here.',
              ),
            ),
          ...withDividers(schedules.take(3).map(ScheduleRow.new)),
        ],
      ),
    );
  }
}

/// Strip 7 hari (Sen sampai Min) dipakai di Beranda dan Ringkasan workspace.
class WeekStrip extends StatelessWidget {
  const WeekStrip({super.key, required this.markedDays});
  final List<DateTime> markedDays;

  static const _namesId = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
  static const _namesEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final names = L10n.isEn ? _namesEn : _namesId;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final mon = today.subtract(Duration(days: today.weekday - 1));
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Builder(
              builder: (_) {
                final d = DateTime(mon.year, mon.month, mon.day + i);
                final isToday = _sameDay(d, today);
                final past = d.isBefore(today);
                final hasEvent = markedDays.any((m) => _sameDay(m, d));
                return Column(
                  children: [
                    Text(names[i], style: T.small.copyWith(fontSize: 12)),
                    const SizedBox(height: 4),
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isToday ? C.primary : C.clear,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${d.day}',
                        style: T.smallStrong.copyWith(
                          color: isToday
                              ? Colors.white
                              : (past ? C.textSecondary : C.text),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: hasEvent ? C.primary : C.clear,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

class ScheduleRow extends StatelessWidget {
  const ScheduleRow(this.s, {super.key});
  final Schedule s;

  @override
  Widget build(BuildContext context) {
    final tint = ScheduleColors.of(s.color);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.s4 + 4, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tint.bg,
              borderRadius: BorderRadius.circular(S.rSm),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${s.startsAt.day}',
                  style: T.bodyStrong.copyWith(height: 1.1, color: tint.title),
                ),
                Text(
                  monthShort(s.startsAt),
                  style: T.small.copyWith(
                    fontSize: 12,
                    height: 1.1,
                    color: tint.meta,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: S.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.title,
                  style: T.bodyStrong,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  [
                    tr(
                      '${hhmm(s.startsAt)} sampai ${hhmm(s.endsAt)}',
                      '${hhmm(s.startsAt)} to ${hhmm(s.endsAt)}',
                    ),
                    if (s.workspaceName.isNotEmpty)
                      s.workspaceName
                    else if (s.location.isNotEmpty)
                      s.location,
                  ].join(', '),
                  style: T.small,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Attention extends StatelessWidget {
  const _Attention(this.items);
  final List<AttentionItem> items;

  @override
  Widget build(BuildContext context) => SectionCard(
    title: tr('Butuh perhatian', 'Needs attention'),
    count: items.isEmpty ? null : items.length,
    alert: true,
    child: items.isEmpty
        ? EmptyNote(
            icon: Icons.check,
            tone: Tone.success,
            title: tr('Belum ada masalah', 'No problems yet'),
            body: tr(
              'Kalau ada kendala, tandai lewat progress tugas.',
              'If you have a problem, flag it from your task progress form.',
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: withDividers(
              items
                  .take(4)
                  .map(
                    (a) => ListRow(
                      label: '${a.taskTitle}. ${a.detail}',
                      onTap: () =>
                          context.go('/w/${a.workspaceId}/tasks?t=${a.taskId}'),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(
                              Icons.flag_outlined,
                              size: 18,
                              color: C.warning,
                            ),
                          ),
                          const SizedBox(width: S.s3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.detail.isEmpty ? a.taskTitle : a.detail,
                                  style: T.bodyStrong,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  tr(
                                    '${a.taskTitle} di ${a.workspaceName}',
                                    '${a.taskTitle} in ${a.workspaceName}',
                                  ),
                                  style: T.small,
                                  overflow: TextOverflow.ellipsis,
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
  );
}

String _dueSentence(HomeTask t) {
  final d = t.dueAt;
  if (d == null) return tr('Belum ada tenggat', 'No deadline yet');
  final n = daysFromToday(d);
  if (n < 0) return tr('Terlambat ${-n} hari', '${enCount(-n, 'day')} overdue');
  if (n == 0) return tr('Tenggat hari ini', 'Due today');
  if (n == 1) return tr('Tenggat besok', 'Due tomorrow');
  return tr('Tenggat ${dayMonth(d)}', 'Due ${dayMonth(d)}');
}

/// Pembaruan terbaru dari semua kelompok, diambil dari notifikasi.
class _RecentActivity extends StatefulWidget {
  const _RecentActivity();
  @override
  State<_RecentActivity> createState() => _RecentActivityState();
}

class _RecentActivityState extends State<_RecentActivity> {
  List<AppNotification>? _items;
  bool _failed = false;
  HomeStore? _home;
  MentionNotificationStore? _mentions;
  HomeData? _lastHomeData;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    final home = scope.home;
    if (_home != home) {
      _home?.removeListener(_onHomeChanged);
      _home = home;
      _lastHomeData = home.data;
      home.addListener(_onHomeChanged);
    }
    if (_mentions != scope.mentions) {
      _mentions?.removeListener(_onMentionsChanged);
      _mentions = scope.mentions;
      scope.mentions.addListener(_onMentionsChanged);
    }
  }

  void _onHomeChanged() {
    final next = _home?.data;
    if (next == null || identical(next, _lastHomeData)) return;
    _lastHomeData = next;
    _load();
  }

  void _onMentionsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _home?.removeListener(_onHomeChanged);
    _mentions?.removeListener(_onMentionsChanged);
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    try {
      final p = await AppScope.of(context).session.api.notifications();
      final list = [...p.items]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (mounted && seq == _loadSeq) {
        setState(() {
          _items = list.take(5).toList();
          _failed = false;
        });
      }
    } on ApiError {
      if (mounted && seq == _loadSeq && _items == null) {
        setState(() => _failed = true);
      }
    }
  }

  IconData _icon(String kind) {
    if (kind == 'chat_mention') return Icons.alternate_email;
    if (kind.contains('blocker')) return Icons.flag_outlined;
    if (kind.contains('deadline') || kind.contains('reminder')) {
      return Icons.event_outlined;
    }
    return Icons.check_circle_outline;
  }

  @override
  Widget build(BuildContext context) {
    final serverItems = _items;
    final mentions = (_mentions ?? AppScope.of(context).mentions).items();
    final List<AppNotification>? items;
    if (serverItems == null && mentions.isEmpty) {
      items = null;
    } else {
      final serverList = serverItems ?? const <AppNotification>[];
      final serverKeys = {
        for (final s in serverList)
          if (s.kind == 'chat_mention') '${s.workspaceId}|${s.body}',
      };
      final merged = [
        ...mentions.where(
          (m) => !serverKeys.contains('${m.workspaceId}|${m.body}'),
        ),
        ...serverList,
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      items = merged.take(5).toList();
    }
    return SectionCard(
      title: tr('Aktivitas terbaru', 'Recent activity'),
      action: TextLink(
        tr('Lihat semua', 'View all'),
        onTap: () => context.go('/notifications'),
      ),
      child: _failed
          ? EmptyNote(
              icon: Icons.cloud_off_outlined,
              title: tr('Aktivitas belum bisa dimuat', 'Could not load activity'),
              body: tr(
                'Periksa koneksimu, lalu coba lagi.',
                'Check your connection and try again.',
              ),
              action: Btn(
                tr('Coba lagi', 'Try again'),
                onPressed: () {
                  setState(() => _failed = false);
                  _load();
                },
              ),
            )
          : items == null
          ? const Padding(
              padding: EdgeInsets.all(S.s4 + 4),
              child: SkeletonBar(height: 44),
            )
          : items.isEmpty
          ? EmptyNote(
              icon: Icons.notifications_none,
              title: tr('Belum ada aktivitas', 'No activity yet'),
              body: tr(
                'Pembaruan tugas, jadwal, dan masalah dari kelompokmu akan muncul di sini.',
                'Task updates, schedules, and problems from your groups will appear here.',
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: withDividers(
                items.map(
                  (n) => ListRow(
                    label: '${n.title}. ${n.body}',
                    onTap: () {
                      final scope = AppScope.of(context);
                      if (n.kind == 'chat_mention') {
                        scope.mentions.markRead(n.id);
                        context.go('/w/${n.workspaceId}/chat');
                        return;
                      }
                      if (!n.isRead) {
                        scope.session.api.markRead(n.id).then((_) {}, onError: (_) {});
                        scope.home.markNotificationReadLocal();
                        scope.home.scheduleRefresh();
                      }
                      context.go(
                        n.taskId == null
                            ? '/w/${n.workspaceId}'
                            : '/w/${n.workspaceId}/tasks?t=${n.taskId}',
                      );
                    },
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            _icon(n.kind),
                            size: 18,
                            color: n.kind == 'chat_mention'
                                ? C.primary
                                : (n.kind.contains('blocker')
                                      ? C.warning
                                      : C.icon),
                          ),
                        ),
                        const SizedBox(width: S.s3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                n.title,
                                style: T.bodyStrong,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                n.body,
                                style: T.small,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: S.s2),
                        Text(
                          relativeTime(n.createdAt),
                          style: T.small.copyWith(fontSize: 12),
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

/// Langkah kerja inti Coora, masing-masing langsung membuka halamannya.
class _Guide extends StatelessWidget {
  const _Guide({required this.workspaceId});
  final String? workspaceId;

  @override
  Widget build(BuildContext context) {
    final base = workspaceId == null ? null : '/w/$workspaceId';
    final steps = [
      (
        Icons.check,
        tr(
          'Bagi tugas dengan pemilik dan tenggat',
          'Assign tasks with owners and deadlines',
        ),
        tr(
          'Satu tugas, satu penanggung jawab, supaya tidak saling menunggu.',
          'One task, one owner, so nobody is stuck waiting.',
        ),
        '/tasks',
      ),
      (
        Icons.show_chart,
        tr('Kirim progress', 'Send progress'),
        tr(
          'Persentase dan catatan singkat. Tandai masalah kalau butuh bantuan.',
          'Share percentage and a short note. Flag a problem if you need help.',
        ),
        '/tasks',
      ),
      (
        Icons.event_outlined,
        tr('Jadwalkan rapat kelompok', 'Schedule group meetings'),
        tr(
          'Semua anggota melihat jam yang sama di kalender bersama.',
          'Everyone sees the same time on the shared calendar.',
        ),
        '/calendar',
      ),
      (
        Icons.insert_drive_file_outlined,
        tr('Tautkan file kelompok', 'Link group files'),
        tr(
          'Docs, Sheets, dan Slides terbuka dari satu tempat.',
          'Docs, Sheets, and Slides open from one place.',
        ),
        '/files',
      ),
    ];
    return SectionCard(
      title: tr('Cara kerja di Coora', 'How Coora works'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: withDividers(
          steps.map(
            (s) => ListRow(
              label: '${s.$2}. ${s.$3}',
              onTap: () => context.go(base == null ? '/' : '$base${s.$4}'),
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
                    child: Icon(s.$1, size: 18, color: C.accentText),
                  ),
                  const SizedBox(width: S.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.$2, style: T.bodyStrong),
                        Text(s.$3, style: T.small),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: C.icon),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
