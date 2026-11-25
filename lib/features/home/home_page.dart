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
      load: scope.home.refresh,
      builder: (context, _, _) => ListenableBuilder(
        listenable: scope.home,
        builder: (context, _) {
          // Data dikosongkan saat keluar, sebelum router pindah ke halaman masuk.
          final d = scope.home.data;
          if (d == null) return const SkeletonPage();
          final name = scope.session.user?.displayName.split(' ').first ?? '';
          return SingleChildScrollView(
            padding: pagePadding(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Reveal(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text('Halo, $name', style: T.title),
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
                const SizedBox(height: S.s5),
                Reveal(
                  order: 2,
                  child: d.hasWorkspace ? _Running(d: d) : _Fresh(d: d),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _summary(HomeData d) {
    final today = longDate(DateTime.now()).split(' ').take(3).join(' ');
    if (!d.hasWorkspace) {
      return '$today. Akunmu sudah siap. Mulai dari kelompok pertamamu, atau gabung lewat link dari temanmu.';
    }
    return '$today. Ini yang perlu kamu kerjakan dan pantau di kelompokmu.';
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
            'Kerjakan dulu: ${t.title}',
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
          '${_dueSentence(t)} di ${t.workspaceName}. Status: ${t.status.label.toLowerCase()}.',
          style: T.body.copyWith(color: C.accentSubtle, fontSize: 14),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    final open = Btn(
      'Buka tugas',
      kind: BtnKind.onAccent,
      expand: compact,
      onPressed: () => context.go('/w/${t.workspaceId}/tugas?t=${t.id}'),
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
              Text('Nanti beranda ini berisi', style: T.heading),
              const SizedBox(height: S.s3),
              for (final (icon, title, body) in const [
                (
                  Icons.check_circle_outline,
                  'Tugasmu',
                  'Dari semua kelompok, urut deadline terdekat.',
                ),
                (
                  Icons.calendar_today_outlined,
                  'Jadwal terdekat',
                  'Rapat, deadline, dan voice yang sedang aktif.',
                ),
                (
                  Icons.flag_outlined,
                  'Butuh perhatian',
                  'Hambatan dan tugas yang lewat deadline.',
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
        <({String title, String body, bool done, String cta, VoidCallback go})>[
          (
            title: 'Buat workspace kelompok',
            body: 'Beri nama sesuai mata kuliah atau proyek.',
            done: d.hasWorkspace,
            cta: 'Buat workspace',
            go: () async {
              final id = await showCreateWorkspace(context);
              if (id != null && context.mounted) context.go('/w/$id');
            },
          ),
          if (canInvite)
            (
              title: 'Undang anggota',
              body: 'Bagikan link ke grup WhatsApp kelompokmu.',
              done: d.hasInvited,
              cta: 'Buka workspace',
              go: () => context.go('/w/${first?.id}'),
            ),
          if (!demoMode)
            (
              title: 'Hubungkan file Google',
              body: 'Docs, Sheets, dan Slides yang sudah kelompok pakai.',
              done: d.googleConnected,
              cta: 'Hubungkan Google',
              go: () => connectGoogle(context),
            ),
          (
            title: 'Buat tugas pertama',
            body: 'Isi pemilik dan deadline supaya mudah dilacak.',
            done: d.hasTask,
            cta: 'Buka papan tugas',
            go: () => context.go('/w/${first?.id}/tugas'),
          ),
        ];
    final next = steps.indexWhere((s) => !s.done);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Langkah awal', style: T.heading)),
              Text(
                '${steps.where((s) => s.done).length} dari ${steps.length}',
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
                  ? Btn(s.cta, kind: BtnKind.primary, onPressed: s.go)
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
      setState(() => _error = 'Tempel link undangan yang lengkap.');
      return;
    }
    context.go(
      Uri(path: '/undangan', queryParameters: {'token': token}).toString(),
    );
  }

  @override
  Widget build(BuildContext context) => Panel(
    color: C.accentSubtle,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Diundang ke kelompok?', style: T.heading),
        const SizedBox(height: S.s4),
        const FieldLabel('Link undangan'),
        TextField(
          controller: _link,
          style: T.body,
          onSubmitted: (_) => _join(),
          decoration: InputDecoration(
            hintText: 'Tempel link dari grup kelompokmu',
            errorText: _error,
          ),
        ),
        const SizedBox(height: S.s2),
        Btn('Gabung', onPressed: _join),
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
            'Lihat semua',
            onTap: () => context.go('/w/${firstWorkspace.id}/tugas'),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _twoCol(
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
                  title: 'Tugasmu',
                  action: allTasks,
                  child: EmptyNote(
                    icon: Icons.check_circle_outline,
                    title: 'Belum ada tugas atas namamu',
                    body: 'Ambil satu atau buat tugas baru di papan tugas kelompok.',
                    action: firstWorkspace == null
                        ? null
                        : Btn(
                            'Buka papan tugas',
                            onPressed: () =>
                                context.go('/w/${firstWorkspace.id}/tugas'),
                          ),
                  ),
                ),
              if (rest.isNotEmpty) ...[
                const SizedBox(height: S.s4),
                SectionCard(
                  title: 'Tugas lainnya',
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
                title: 'Workspace-mu',
                count: d.workspaces.length,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: withDividers(d.workspaces.map(_WorkspaceCard.new)),
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (d.voice.isNotEmpty) ...[
                _VoiceNow(d.voice.first),
                const SizedBox(height: S.s4),
              ],
              _CalendarCard(schedules: d.schedules, tasks: d.myTasks),
              const SizedBox(height: S.s4),
              _Attention(d.attention),
            ],
          ),
        ),
        const SizedBox(height: S.s4),
        _twoCol(
          context,
          const _RecentActivity(),
          _Guide(workspaceId: firstWorkspace?.id),
        ),
      ],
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
      onTap: () => context.go('/w/${t.workspaceId}/tugas?t=${t.id}'),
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
                  '${t.status.label} di ${t.workspaceName}',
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
    label: '${w.name}, ${w.completedTasks} dari ${w.totalTasks} selesai',
    onTap: () => context.go('/w/${w.id}'),
    child: Row(
      children: [
        WorkspaceMark(w.name, size: 36),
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
                  '${w.completedTasks} dari ${w.totalTasks} selesai',
                  '${w.memberCount} anggota',
                  if (w.openBlockers > 0) '${w.openBlockers} hambatan',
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
  Widget build(BuildContext context) => Panel(
    color: C.accentSubtle,
    padding: S.s4,
    child: Row(
      children: [
        const Icon(Icons.mic_none, size: 20, color: C.accentText),
        const SizedBox(width: S.s3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${v.count} orang di voice', style: T.bodyStrong),
              Text(
                v.workspaceName,
                style: T.small.copyWith(color: C.accentText),
              ),
            ],
          ),
        ),
      ],
    ),
  );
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
      title: 'Kalender saya',
      action: TextLink('Buka kalender', onTap: () => context.go('/kalender')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(S.s3, S.s3, S.s3, S.s2),
            child: WeekStrip(markedDays: busy),
          ),
          const Divider(height: 1),
          if (schedules.isEmpty)
            const EmptyNote(
              icon: Icons.event_outlined,
              title: 'Belum ada jadwal',
              body: 'Jadwal kelompok terdekat akan muncul di sini.',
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

  static const _names = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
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
                    Text(_names[i], style: T.small.copyWith(fontSize: 12)),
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
                    '${hhmm(s.startsAt)} sampai ${hhmm(s.endsAt)}',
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
    title: 'Butuh perhatian',
    count: items.isEmpty ? null : items.length,
    alert: true,
    child: items.isEmpty
        ? const EmptyNote(
            icon: Icons.check,
            tone: Tone.success,
            title: 'Belum ada hambatan',
            body: 'Kalau terhambat, tandai lewat check-in tugas.',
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
                          context.go('/w/${a.workspaceId}/tugas?t=${a.taskId}'),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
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
                                  '${a.taskTitle} di ${a.workspaceName}',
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

/// Dipakai juga di Ringkasan workspace.
Future<void> openConnectGoogle(BuildContext c) => connectGoogle(c);

String _dueSentence(HomeTask t) {
  final d = t.dueAt;
  if (d == null) return 'Belum ada tenggat';
  final n = daysFromToday(d);
  if (n < 0) return 'Terlambat ${-n} hari';
  if (n == 0) return 'Tenggat hari ini';
  if (n == 1) return 'Tenggat besok';
  return 'Tenggat ${dayMonth(d)}';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final p = await AppScope.of(context).session.api.notifications();
      final list = [...p.items]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (mounted) setState(() => _items = list.take(5).toList());
    } on ApiError {
      if (mounted) setState(() => _failed = true);
    }
  }

  IconData _icon(String kind) {
    if (kind.contains('blocker')) return Icons.flag_outlined;
    if (kind.contains('deadline') || kind.contains('reminder')) {
      return Icons.event_outlined;
    }
    return Icons.check_circle_outline;
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return SectionCard(
      title: 'Aktivitas terbaru',
      action: TextLink('Lihat semua', onTap: () => context.go('/notifikasi')),
      child: _failed
          ? EmptyNote(
              icon: Icons.cloud_off_outlined,
              title: 'Aktivitas belum bisa dimuat',
              body: 'Periksa koneksimu, lalu coba lagi.',
              action: Btn(
                'Coba lagi',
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
          ? const EmptyNote(
              icon: Icons.notifications_none,
              title: 'Belum ada aktivitas',
              body: 'Pembaruan tugas, jadwal, dan hambatan dari kelompokmu akan muncul di sini.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: withDividers(
                items.map(
                  (n) => ListRow(
                    label: '${n.title}. ${n.body}',
                    onTap: () => context.go(
                      n.taskId == null
                          ? '/w/${n.workspaceId}'
                          : '/w/${n.workspaceId}/tugas?t=${n.taskId}',
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            _icon(n.kind),
                            size: 18,
                            color: n.kind.contains('blocker')
                                ? C.warning
                                : C.icon,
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
        'Bagi tugas dengan pemilik dan tenggat',
        'Satu tugas, satu penanggung jawab, supaya tidak saling menunggu.',
        '/tugas',
      ),
      (
        Icons.show_chart,
        'Kirim check-in progres',
        'Persentase dan catatan singkat. Tandai hambatan kalau butuh bantuan.',
        '/tugas',
      ),
      (
        Icons.event_outlined,
        'Jadwalkan rapat kelompok',
        'Semua anggota melihat jam yang sama di kalender bersama.',
        '/kalender',
      ),
      (
        Icons.insert_drive_file_outlined,
        'Tautkan file kelompok',
        'Docs, Sheets, dan Slides terbuka dari satu tempat.',
        '/file',
      ),
    ];
    return SectionCard(
      title: 'Cara kerja di Coora',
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
                  const Icon(Icons.chevron_right, size: 18, color: C.icon),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
