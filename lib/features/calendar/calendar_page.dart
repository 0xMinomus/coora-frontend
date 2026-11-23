import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/realtime.dart';
import '../../shared/ui.dart';
import '../workspace/workspace_frame.dart';

const _startHour = 7, _endHour = 23;
const _hourHeight = 44.0;
const _dayNames = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

DateTime _monday(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// F-17 dan F-18: kalender minggu kelompok.
class CalendarPage extends StatelessWidget {
  const CalendarPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => WorkspaceFrame(
    id: id,
    scroll: false,
    builder: (context, w, members, _) => _Week(w: w),
  );
}

class _Week extends StatefulWidget {
  const _Week({required this.w});
  final Workspace w;
  @override
  State<_Week> createState() => _WeekState();
}

class _WeekState extends State<_Week> {
  DateTime _start = _monday(DateTime.now());
  List<Schedule> _items = const [];
  List<Task> _tasks = const [];
  bool _loading = true;
  Object? _error;
  StreamSubscription<RealtimeEvent>? _sub;

  CooraApi get _api => AppScope.of(context).session.api;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _sub = AppScope.of(context).realtime.watch(widget.w.id).listen((e) {
        if (e.type.startsWith('schedule.') ||
            e.type.startsWith('task.') ||
            e.type == RealtimeEvent.reconnected) {
          _load();
        }
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<Object>([
        _api.schedules(widget.w.id),
        _api.tasks(widget.w.id),
      ]);
      if (!mounted) return;
      setState(() {
        _items = r[0] as List<Schedule>;
        _tasks = (r[1] as List<Task>)
            .where((t) => t.dueAt != null && t.status != TaskStatus.completed)
            .toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _open({Schedule? s, DateTime? at}) async {
    final changed = await showScheduleDialog(
      context,
      workspaceId: widget.w.id,
      schedule: s,
      at: at,
    );
    if (changed == true) {
      await _load();
      if (mounted) AppScope.of(context).home.refresh().ignore();
    }
  }

  String get _title {
    final end = _start.add(const Duration(days: 6));
    return _start.month == end.month
        ? '${_start.day}-${dayMonth(end)} ${end.year}'
        : '${dayMonth(_start)} - ${dayMonth(end)} ${end.year}';
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 1000;
    final nav = Wrap(
      spacing: S.s2,
      runSpacing: S.s2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconBtn(
          Icons.chevron_left,
          label: 'Minggu sebelumnya',
          onTap: () =>
              setState(() => _start = _start.subtract(const Duration(days: 7))),
        ),
        IconBtn(
          Icons.chevron_right,
          label: 'Minggu berikutnya',
          onTap: () =>
              setState(() => _start = _start.add(const Duration(days: 7))),
        ),
        Btn(
          'Hari ini',
          onPressed: () => setState(() => _start = _monday(DateTime.now())),
        ),
      ],
    );
    final toolbar = Wrap(
      spacing: S.s3,
      runSpacing: S.s2,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(_title, style: T.heading.copyWith(fontSize: 22)),
        nav,
        Btn('Jadwal baru', kind: BtnKind.primary, onPressed: () => _open()),
      ],
    );

    final Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator(strokeWidth: 2));
    } else if (_error != null && _items.isEmpty) {
      body = StateView(
        icon: Icons.cloud_off_outlined,
        title: 'Gagal memuat kalender',
        body: errorText(_error!),
        action: Btn('Coba lagi', onPressed: _load),
      );
    } else if (compact) {
      body = _Agenda(
        start: _start,
        items: _items,
        tasks: _tasks,
        onOpen: (s) => _open(s: s),
        workspaceId: widget.w.id,
      );
    } else {
      body = _Grid(
        start: _start,
        items: _items,
        tasks: _tasks,
        onOpen: (s) => _open(s: s),
        onSlot: (t) => _open(at: t),
        workspaceId: widget.w.id,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        toolbar,
        const SizedBox(height: S.s3),
        Expanded(child: body),
      ],
    );
  }
}

class _Grid extends StatefulWidget {
  const _Grid({
    required this.start,
    required this.items,
    required this.tasks,
    required this.onOpen,
    required this.onSlot,
    required this.workspaceId,
  });
  final DateTime start;
  final List<Schedule> items;
  final List<Task> tasks;
  final void Function(Schedule) onOpen;
  final void Function(DateTime) onSlot;
  final String workspaceId;

  @override
  State<_Grid> createState() => _GridState();
}

class _GridState extends State<_Grid> {
  final _scroll = ScrollController(initialScrollOffset: _hourHeight);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final days = [
      for (var i = 0; i < 7; i++)
        DateTime(widget.start.year, widget.start.month, widget.start.day + i),
    ];
    final hasDeadlines = widget.tasks.any(
      (t) => days.any((d) => _sameDay(d, t.dueAt!)),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rMd),
        border: Border.all(color: C.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 56),
              for (final (i, d) in days.indexed)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: S.s2),
                    child: Column(
                      children: [
                        Text(_dayNames[i], style: T.small),
                        const SizedBox(height: 2),
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _sameDay(d, now) ? C.primary : null,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${d.day}',
                            style: T.bodyStrong.copyWith(
                              color: _sameDay(d, now) ? Colors.white : C.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (hasDeadlines)
            Container(
              color: C.canvas,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 56,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(
                        'Deadline',
                        style: T.small.copyWith(fontSize: 11),
                      ),
                    ),
                  ),
                  for (final d in days)
                    Expanded(
                      child: Column(
                        children: [
                          for (final t in widget.tasks.where(
                            (t) => _sameDay(d, t.dueAt!),
                          ))
                            Tooltip(
                              message: t.title,
                              child: InkWell(
                                onTap: () => context.go(
                                  '/w/${widget.workspaceId}/tugas?t=${t.id}',
                                ),
                                child: Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.all(2),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: C.warningBg,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    t.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: T.small.copyWith(
                                      color: C.warning,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              controller: _scroll,
              child: SizedBox(
                height: (_endHour - _startHour) * _hourHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 56,
                      child: Stack(
                        children: [
                          for (var h = _startHour; h < _endHour; h++)
                            Positioned(
                              top: (h - _startHour) * _hourHeight + 2,
                              left: 8,
                              child: Text(
                                '${h.toString().padLeft(2, '0')}.00',
                                style: T.small.copyWith(fontSize: 11),
                              ),
                            ),
                        ],
                      ),
                    ),
                    for (final d in days)
                      Expanded(
                        child: _DayColumn(
                          day: d,
                          items: widget.items
                              .where((s) => _sameDay(s.startsAt, d))
                              .toList(),
                          onOpen: widget.onOpen,
                          onSlot: widget.onSlot,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.day,
    required this.items,
    required this.onOpen,
    required this.onSlot,
  });
  final DateTime day;
  final List<Schedule> items;
  final void Function(Schedule) onOpen;
  final void Function(DateTime) onSlot;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isToday = _sameDay(day, now);
    double y(DateTime t) =>
        ((t.hour + t.minute / 60) - _startHour).clamp(
          0,
          (_endHour - _startHour).toDouble(),
        ) *
        _hourHeight;
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (e) {
          final hour = _startHour + (e.localPosition.dy / _hourHeight).floor();
          onSlot(DateTime(day.year, day.month, day.day, hour));
        },
        child: Container(
          decoration: BoxDecoration(
            color: isToday ? const Color(0xFFF7F9FE) : null,
            border: const Border(left: BorderSide(color: C.border)),
          ),
          child: Stack(
            children: [
              for (var h = 1; h < _endHour - _startHour; h++)
                Positioned(
                  top: h * _hourHeight,
                  left: 0,
                  right: 0,
                  child: const Divider(height: 1, color: C.subtle),
                ),
              for (final s in items)
                Positioned(
                  top: y(s.startsAt) + 1,
                  left: 3,
                  right: 3,
                  height:
                      (y(
                                _sameDay(s.startsAt, s.endsAt)
                                    ? s.endsAt
                                    : DateTime(
                                        day.year,
                                        day.month,
                                        day.day,
                                        _endHour,
                                      ),
                              ) -
                              y(s.startsAt) -
                              2)
                          .clamp(24.0, 800.0),
                  child: _Block(s: s, onTap: () => onOpen(s)),
                ),
              if (isToday && now.hour >= _startHour && now.hour < _endHour)
                Positioned(
                  top: y(now),
                  left: 0,
                  right: 0,
                  child: Container(height: 2, color: C.danger),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.s, required this.onTap});
  final Schedule s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${s.title}, ${hhmm(s.startsAt)} sampai ${hhmm(s.endsAt)}',
    excludeSemantics: true,
    child: Material(
      color: C.accentSubtle,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: const Color(0x143D63DD),
        child: Container(
          decoration: const BoxDecoration(
            border: Border(left: BorderSide(color: C.primary, width: 3)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: Text(
                  s.title,
                  overflow: TextOverflow.ellipsis,
                  style: T.smallStrong.copyWith(
                    fontSize: 12,
                    color: const Color(0xFF182A63),
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  '${hhmm(s.startsAt)}-${hhmm(s.endsAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.small.copyWith(fontSize: 11, color: C.accentText),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Layar sempit: daftar per hari karena tujuh kolom tidak terbaca.
class _Agenda extends StatelessWidget {
  const _Agenda({
    required this.start,
    required this.items,
    required this.tasks,
    required this.onOpen,
    required this.workspaceId,
  });
  final DateTime start;
  final List<Schedule> items;
  final List<Task> tasks;
  final void Function(Schedule) onOpen;
  final String workspaceId;

  @override
  Widget build(BuildContext context) {
    final days = [
      for (var i = 0; i < 7; i++)
        DateTime(start.year, start.month, start.day + i),
    ];
    final rows = <Widget>[];
    for (final d in days) {
      final ss = items.where((s) => _sameDay(s.startsAt, d)).toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
      final ts = tasks.where((t) => _sameDay(t.dueAt!, d)).toList();
      if (ss.isEmpty && ts.isEmpty) continue;
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: S.s3, bottom: S.s1),
          child: Text(longDate(d), style: T.smallStrong),
        ),
      );
      for (final s in ss) {
        rows.add(
          SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _Block(s: s, onTap: () => onOpen(s)),
            ),
          ),
        );
      }
      for (final t in ts) {
        rows.add(
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(
              Icons.flag_outlined,
              size: 18,
              color: C.warning,
            ),
            title: Text(t.title, style: T.body),
            subtitle: Text('Deadline tugas', style: T.small),
            onTap: () => context.go('/w/$workspaceId/tugas?t=${t.id}'),
          ),
        );
      }
    }
    if (rows.isEmpty) {
      return const StateView(
        icon: Icons.calendar_today_outlined,
        title: 'Minggu ini kosong',
        body: 'Buat jadwal rapat supaya semua anggota tahu kapan kumpul.',
      );
    }
    return ListView(children: rows);
  }
}

/// Mengembalikan true bila ada perubahan.
Future<bool?> showScheduleDialog(
  BuildContext context, {
  required String workspaceId,
  Schedule? schedule,
  DateTime? at,
}) => showCooraDialog<bool>(
  context,
  title: schedule == null ? 'Jadwal baru' : 'Edit jadwal',
  builder: (_) =>
      _ScheduleForm(workspaceId: workspaceId, schedule: schedule, at: at),
);

class _ScheduleForm extends StatefulWidget {
  const _ScheduleForm({required this.workspaceId, this.schedule, this.at});
  final String workspaceId;
  final Schedule? schedule;
  final DateTime? at;
  @override
  State<_ScheduleForm> createState() => _ScheduleFormState();
}

class _ScheduleFormState extends State<_ScheduleForm> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.schedule?.title);
  late final _place = TextEditingController(text: widget.schedule?.location);
  late DateTime _date;
  late TimeOfDay _from, _to;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = widget.schedule;
    final now = DateTime.now();
    final base =
        s?.startsAt ??
        widget.at ??
        DateTime(now.year, now.month, now.day, now.hour + 1);
    _date = DateTime(base.year, base.month, base.day);
    _from = TimeOfDay.fromDateTime(base);
    _to = s != null
        ? TimeOfDay.fromDateTime(s.endsAt)
        : TimeOfDay(hour: (base.hour + 1).clamp(0, 23), minute: base.minute);
  }

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    super.dispose();
  }

  DateTime _at(TimeOfDay t) =>
      DateTime(_date.year, _date.month, _date.day, t.hour, t.minute);
  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(_date.year - 1),
      lastDate: DateTime(_date.year + 3),
      helpText: 'Pilih tanggal',
      cancelText: 'Batal',
      confirmText: 'Pilih',
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickTime(bool from) async {
    final t = await showTimePicker(
      context: context,
      initialTime: from ? _from : _to,
      helpText: from ? 'Jam mulai' : 'Jam selesai',
      cancelText: 'Batal',
      confirmText: 'Pilih',
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t != null) setState(() => from ? _from = t : _to = t);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final start = _at(_from), end = _at(_to);
    if (!end.isAfter(start)) {
      setState(() => _error = 'Jam selesai harus setelah jam mulai.');
      return;
    }
    final api = AppScope.of(context).session.api;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = widget.schedule;
      if (s == null) {
        await api.createSchedule(
          widget.workspaceId,
          title: _title.text.trim(),
          startsAt: start,
          endsAt: end,
          location: _place.text.trim(),
        );
      } else {
        await api.updateSchedule(
          widget.workspaceId,
          s.id,
          title: _title.text.trim(),
          startsAt: start,
          endsAt: end,
          location: _place.text.trim(),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _delete() async {
    final api = AppScope.of(context).session.api;
    final nav = Navigator.of(context);
    final ok = await showCooraDialog<bool>(
      context,
      title: 'Hapus jadwal ini?',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '"${widget.schedule!.title}" hilang dari kalender semua anggota.',
            style: T.body,
          ),
          const SizedBox(height: S.s5),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn('Batal', onPressed: () => Navigator.of(ctx).pop(false)),
              const SizedBox(width: S.s2),
              Btn(
                'Hapus jadwal',
                kind: BtnKind.danger,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await api.deleteSchedule(widget.workspaceId, widget.schedule!.id);
      nav.pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FieldLabel('Judul'),
        TextFormField(
          controller: _title,
          autofocus: true,
          style: T.body,
          decoration: const InputDecoration(hintText: 'Contoh: Rapat progres'),
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Judul wajib diisi.' : null,
        ),
        const SizedBox(height: S.s4),
        const FieldLabel('Tanggal'),
        Btn(
          longDate(_date),
          icon: Icons.calendar_today_outlined,
          expand: true,
          onPressed: _pickDate,
        ),
        const SizedBox(height: S.s4),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const FieldLabel('Mulai'),
                  Btn(
                    _fmt(_from),
                    expand: true,
                    onPressed: () => _pickTime(true),
                  ),
                ],
              ),
            ),
            const SizedBox(width: S.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const FieldLabel('Selesai'),
                  Btn(
                    _fmt(_to),
                    expand: true,
                    onPressed: () => _pickTime(false),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: S.s4),
        const FieldLabel('Tempat atau link (opsional)'),
        TextFormField(
          controller: _place,
          style: T.body,
          decoration: const InputDecoration(hintText: 'Contoh: voice room'),
        ),
        if (_error != null) ...[
          const SizedBox(height: S.s3),
          Text(_error!, style: T.small.copyWith(color: C.danger)),
        ],
        const SizedBox(height: S.s5),
        Row(
          children: [
            if (widget.schedule != null)
              Btn('Hapus', kind: BtnKind.danger, onPressed: _delete),
            const Spacer(),
            Btn(
              widget.schedule == null ? 'Simpan jadwal' : 'Simpan perubahan',
              kind: BtnKind.primary,
              busy: _busy,
              onPressed: _submit,
            ),
          ],
        ),
      ],
    ),
  );
}

/// F-24 versi ringkas: agenda lintas workspace dari data yang ada di server.
class MyCalendarPage extends StatelessWidget {
  const MyCalendarPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Loader<List<(Schedule, String)>>(
      load: () async {
        final home = await scope.home.refresh();
        final lists = await Future.wait(
          home.workspaces.map((w) async {
            final l = await scope.session.api.schedules(w.id);
            return l.map((s) => (s, w.name)).toList();
          }),
        );
        final now = DateTime.now();
        return lists
            .expand((e) => e)
            .where((e) => e.$1.endsAt.isAfter(now))
            .toList()
          ..sort((a, b) => a.$1.startsAt.compareTo(b.$1.startsAt));
      },
      builder: (context, items, _) => SingleChildScrollView(
        padding: EdgeInsets.all(isCompact(context) ? S.s4 : S.s7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Kalender saya',
                style: isCompact(context) ? T.title : T.display,
              ),
            ),
            const SizedBox(height: S.s2),
            Text(
              'Jadwal mendatang dari semua workspace-mu.',
              style: T.body.copyWith(color: C.textSecondary, fontSize: 16),
            ),
            const SizedBox(height: S.s5),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: S.s7),
                child: StateView(
                  icon: Icons.calendar_today_outlined,
                  title: 'Belum ada jadwal',
                  body: 'Jadwal yang dibuat di kalender workspace akan muncul di sini.',
                ),
              )
            else
              Panel(
                child: Column(
                  children: [
                    for (final (s, name) in items)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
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
                                style: T.small.copyWith(
                                  fontSize: 11,
                                  height: 1.1,
                                ),
                              ),
                            ],
                          ),
                        ),
                        title: Text(s.title, style: T.bodyStrong),
                        subtitle: Text(
                          '${hhmm(s.startsAt)}-${hhmm(s.endsAt)} · $name',
                          style: T.small,
                        ),
                        onTap: () => context.go('/w/${s.workspaceId}/kalender'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
