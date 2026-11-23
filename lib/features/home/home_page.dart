import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../core/session.dart';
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
                        child: Text(
                          'Halo, $name',
                          style: isCompact(context) ? T.title : T.display,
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
                const SizedBox(height: S.s5),
                if (d.hasWorkspace) ...[
                  Reveal(order: 1, child: _Pulse(d: d)),
                  const SizedBox(height: S.s5),
                ],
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
    final n = d.myTasks.length;
    if (n == 0) return '$today. Tidak ada tugas aktif atas namamu.';
    final late = d.myTasks.where((t) => t.urgency == 'overdue').length;
    final soon = d.myTasks.where((t) => t.urgency == 'due_soon').length;
    final parts = [
      if (late > 0) '$late terlambat',
      if (soon > 0) '$soon segera jatuh tempo',
    ];
    return parts.isEmpty
        ? '$today. Ada $n tugas aktif atas namamu.'
        : '$today. Ada $n tugasmu: ${parts.join(' dan ')}.';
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
      const SizedBox(width: S.s5),
      Expanded(flex: 9, child: side),
    ],
  );
}

/// Keadaan kerja hari ini dalam satu baris, dihitung dari tugas dan hambatan.
class _Pulse extends StatelessWidget {
  const _Pulse({required this.d});
  final HomeData d;

  @override
  Widget build(BuildContext context) {
    final late = d.myTasks.where((t) => t.urgency == 'overdue').length;
    final soon = d.myTasks.where((t) => t.urgency == 'due_soon').length;
    final items = [
      ('Tugas aktif', d.myTasks.length, C.text),
      ('Terlambat', late, late > 0 ? C.danger : C.text),
      ('Segera jatuh tempo', soon, soon > 0 ? C.warning : C.text),
      (
        'Butuh perhatian',
        d.attention.length,
        d.attention.isNotEmpty ? C.warning : C.text,
      ),
    ];
    Widget cell((String, int, Color) i) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.s4, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${i.$2}', style: T.stat.copyWith(color: i.$3)),
          const SizedBox(height: 2),
          Text(i.$1, style: T.small, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
    const line = VerticalDivider(width: 1, color: C.border);
    Widget row(List<(String, int, Color)> list) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (n, i) in list.indexed) ...[
            if (n > 0) line,
            Expanded(child: cell(i)),
          ],
        ],
      ),
    );
    return Semantics(
      container: true,
      label: items.map((i) => '${i.$1} ${i.$2}').join(', '),
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(S.rLg),
          border: Border.all(color: C.border),
        ),
        child: isCompact(context)
            ? Column(
                children: [
                  row(items.sublist(0, 2)),
                  const Divider(height: 1),
                  row(items.sublist(2)),
                ],
              )
            : row(items),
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

  @override
  Widget build(BuildContext context) => _twoCol(
    context,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!d.googleConnected ||
            !d.hasTask ||
            (!d.hasInvited && d.workspaces.firstOrNull?.myRole == 'owner')) ...[
          _Checklist(d: d),
          const SizedBox(height: S.s5),
        ],
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Tugasmu', style: T.heading)),
                  if (d.workspaces.isNotEmpty)
                    TextLink(
                      'Lihat semua',
                      onTap: () =>
                          context.go('/w/${d.workspaces.first.id}/tugas'),
                    ),
                ],
              ),
              const SizedBox(height: S.s3),
              if (d.myTasks.isEmpty)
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
                      const Icon(
                        Icons.check_circle_outline,
                        size: 20,
                        color: C.icon,
                      ),
                      const SizedBox(height: S.s2),
                      Text('Belum ada tugas atas namamu', style: T.bodyStrong),
                      const SizedBox(height: S.s1),
                      Text(
                        'Ambil satu atau buat tugas baru di papan tugas kelompok.',
                        style: T.small,
                      ),
                      if (d.workspaces.isNotEmpty) ...[
                        const SizedBox(height: S.s3),
                        Btn(
                          'Buka papan tugas',
                          onPressed: () =>
                              context.go('/w/${d.workspaces.first.id}/tugas'),
                        ),
                      ],
                    ],
                  ),
                ),
              for (final t in d.myTasks.take(6)) _TaskRow(t),
            ],
          ),
        ),
        const SizedBox(height: S.s5),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PanelHead('Workspace-mu', count: d.workspaces.length),
              const SizedBox(height: S.s2),
              for (final w in d.workspaces) _WorkspaceCard(w),
            ],
          ),
        ),
      ],
    ),
    Column(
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
  );
}

class _Row extends StatefulWidget {
  const _Row({required this.onTap, required this.label, required this.child});
  final VoidCallback onTap;
  final String label;
  final Widget child;
  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false, _focus = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    excludeSemantics: true,
    onTap: widget.onTap,
    child: FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.symmetric(horizontal: S.s2, vertical: 10),
          decoration: BoxDecoration(
            color: _hover ? C.canvas : C.clear,
            borderRadius: BorderRadius.circular(S.rSm),
            border: Border.all(
              color: _focus ? C.text : Colors.transparent,
              width: 2,
            ),
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

class _TaskRow extends StatelessWidget {
  const _TaskRow(this.t);
  final HomeTask t;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = dueChip(t.dueAt);
    return _Row(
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
                  '${t.workspaceName} · ${t.status.label}',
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
  Widget build(BuildContext context) => _Row(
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
                  if (!isCompact(context)) ...[
                    Text(
                      '${w.completedTasks} dari ${w.totalTasks} selesai',
                      style: T.small,
                    ),
                    const SizedBox(width: S.s3),
                  ],
                  Text('${w.progress}%', style: T.smallStrong),
                ],
              ),
              const SizedBox(height: 6),
              ProgressLine(value: w.progress),
              if (isCompact(context)) ...[
                const SizedBox(height: 6),
                Text(
                  '${w.completedTasks} dari ${w.totalTasks} selesai',
                  style: T.small,
                ),
              ],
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
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Kalender saya', style: T.heading)),
              TextLink('Buka kalender', onTap: () => context.go('/kalender')),
            ],
          ),
          const SizedBox(height: S.s3),
          WeekStrip(markedDays: busy),
          const SizedBox(height: S.s3),
          if (schedules.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(S.s3),
              decoration: BoxDecoration(
                color: C.canvas,
                borderRadius: BorderRadius.circular(S.rSm),
              ),
              child: Text(
                'Belum ada jadwal kelompok terdekat.',
                style: T.small,
              ),
            ),
          for (final s in schedules.take(3)) ScheduleRow(s),
        ],
      ),
    );
  }
}

/// Strip 7 hari (Sen–Min) dipakai di Beranda dan Ringkasan workspace.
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
                final hasEvent = markedDays.any((m) => _sameDay(m, d));
                return Column(
                  children: [
                    Text(_names[i], style: T.small.copyWith(fontSize: 11)),
                    const SizedBox(height: 4),
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isToday ? C.primary : C.subtle,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${d.day}',
                        style: T.smallStrong.copyWith(
                          fontSize: 12,
                          color: isToday ? Colors.white : C.text,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: hasEvent ? C.primary : Colors.transparent,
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: S.s2),
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: C.subtle,
            borderRadius: BorderRadius.circular(S.rSm),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${s.startsAt.day}',
                style: T.bodyStrong.copyWith(height: 1.1),
              ),
              Text(
                monthShort(s.startsAt),
                style: T.small.copyWith(fontSize: 11, height: 1.1),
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
                  hhmm(s.startsAt),
                  if (s.workspaceName.isNotEmpty)
                    s.workspaceName
                  else if (s.location.isNotEmpty)
                    s.location,
                ].join(' · '),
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

class _Attention extends StatelessWidget {
  const _Attention(this.items);
  final List<AttentionItem> items;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Butuh perhatian', style: T.heading),
        const SizedBox(height: S.s2),
        if (items.isEmpty)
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
                    'Belum ada hambatan di kelompokmu. Kalau terhambat, tandai lewat check-in tugas.',
                    style: T.small.copyWith(color: C.success),
                  ),
                ),
              ],
            ),
          ),
        for (final a in items.take(4))
          _Row(
            label: '${a.taskTitle}. ${a.detail}',
            onTap: () => context.go('/w/${a.workspaceId}/tugas?t=${a.taskId}'),
            child: Row(
              children: [
                const Icon(Icons.flag_outlined, size: 18, color: C.warning),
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
                        '${a.taskTitle} · ${a.workspaceName}',
                        style: T.small,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Dipakai juga di Ringkasan workspace.
Future<void> openConnectGoogle(BuildContext c) => connectGoogle(c);
