import 'dart:async';

import 'package:flutter/gestures.dart';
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
const _snapMinutes = 15;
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
  bool _monthView = false;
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

  void _replace(Schedule next) {
    setState(() {
      _items = [for (final x in _items) x.id == next.id ? next : x];
    });
  }

  /// Pindah langsung terlihat, lalu dikembalikan bila server menolak.
  Future<void> _reschedule(
    Schedule s,
    DateTime start, {
    bool offerUndo = true,
  }) async {
    if (start == s.startsAt) return;
    final moved = Schedule(
      id: s.id,
      workspaceId: s.workspaceId,
      workspaceName: s.workspaceName,
      title: s.title,
      startsAt: start,
      endsAt: start.add(s.endsAt.difference(s.startsAt)),
      location: s.location,
      color: s.color,
    );
    final messenger = ScaffoldMessenger.of(context);
    final home = AppScope.of(context).home;
    _replace(moved);
    try {
      await _api.updateSchedule(
        widget.w.id,
        s.id,
        title: s.title,
        startsAt: moved.startsAt,
        endsAt: moved.endsAt,
        location: s.location,
        color: s.color,
      );
      home.refresh().ignore();
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          // SnackBar dengan aksi menetap secara bawaan.
          persist: false,
          duration: const Duration(seconds: 6),
          content: Text(
            offerUndo
                ? '${s.title} dipindah ke ${dayMonth(start)}, ${hhmm(start)}.'
                : 'Jadwal dikembalikan.',
          ),
          action: offerUndo
              ? SnackBarAction(
                  label: 'Urungkan',
                  textColor: C.accentDefault,
                  onPressed: () =>
                      _reschedule(moved, s.startsAt, offerUndo: false),
                )
              : null,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _replace(s);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text('Gagal memindahkan jadwal. ${errorText(e)}')),
      );
    }
  }

  String get _title {
    if (_monthView) {
      return '${_monthFull[_start.month - 1]} ${_start.year}';
    }
    final end = _start.add(const Duration(days: 6));
    return _start.month == end.month
        ? '${_start.day}-${dayMonth(end)} ${end.year}'
        : '${dayMonth(_start)} - ${dayMonth(end)} ${end.year}';
  }

  void _step(int dir) {
    setState(() {
      if (_monthView) {
        final next = DateTime(_start.year, _start.month + dir, 1);
        _start = next;
      } else {
        _start = _start.add(Duration(days: 7 * dir));
      }
    });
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
          label: _monthView ? 'Bulan sebelumnya' : 'Minggu sebelumnya',
          onTap: () => _step(-1),
        ),
        IconBtn(
          Icons.chevron_right,
          label: _monthView ? 'Bulan berikutnya' : 'Minggu berikutnya',
          onTap: () => _step(1),
        ),
        Btn(
          'Hari ini',
          onPressed: () => setState(
            () => _start = _monthView
                ? DateTime(DateTime.now().year, DateTime.now().month, 1)
                : _monday(DateTime.now()),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: C.subtle,
            borderRadius: BorderRadius.circular(S.rSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ViewBtn(
                'Minggu',
                !_monthView,
                () => setState(() {
                  _monthView = false;
                  _start = _monday(_start);
                }),
              ),
              _ViewBtn(
                'Bulan',
                _monthView,
                () => setState(() {
                  _monthView = true;
                  _start = DateTime(_start.year, _start.month, 1);
                }),
              ),
            ],
          ),
        ),
      ],
    );
    final toolbar = Wrap(
      spacing: S.s3,
      runSpacing: S.s2,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_title, style: T.heading.copyWith(fontSize: 22)),
            const SizedBox(width: S.s2),
            Chip2(DateTime.now().timeZoneName),
          ],
        ),
        nav,
        Btn('Jadwal baru', kind: BtnKind.primary, onPressed: () => _open()),
      ],
    );
    final legend = Wrap(
      spacing: S.s3,
      runSpacing: S.s1,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: C.primary,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 6),
            Text('Jadwal kelompok', style: T.small),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: C.warning,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 6),
            Text('Deadline tugas', style: T.small),
          ],
        ),
      ],
    );

    final Widget body;
    if (_loading) {
      body = const DelayedSpinner();
    } else if (_error != null && _items.isEmpty) {
      body = StateView(
        icon: Icons.cloud_off_outlined,
        title: 'Gagal memuat kalender',
        body: errorText(_error!),
        action: Btn('Coba lagi', onPressed: _load),
      );
    } else if (_monthView) {
      body = _MonthGrid(
        month: DateTime(_start.year, _start.month, 1),
        items: _items,
        tasks: _tasks,
        onOpen: (s) => _open(s: s),
        onDayTap: (d) => _open(at: DateTime(d.year, d.month, d.day, 19)),
        onTaskTap: (t) => context.go('/w/${t.workspaceId}/tugas?t=${t.id}'),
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
        onMove: _reschedule,
        onCreate: () => _open(),
        workspaceId: widget.w.id,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        toolbar,
        const SizedBox(height: S.s2),
        legend,
        const SizedBox(height: S.s3),
        Expanded(child: _loading ? body : PageEnter(child: body)),
      ],
    );
  }
}

const _monthFull = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

class _ViewBtn extends StatelessWidget {
  const _ViewBtn(this.label, this.active, this.onTap);
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: WidgetStatePropertyAll(active ? C.surface : C.clear),
      foregroundColor: WidgetStatePropertyAll(
        active ? C.text : C.textSecondary,
      ),
      textStyle: WidgetStatePropertyAll(T.smallStrong),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    ),
    child: Text(label),
  );
}

class _Grid extends StatefulWidget {
  const _Grid({
    required this.start,
    required this.items,
    required this.tasks,
    required this.onOpen,
    required this.onSlot,
    required this.onMove,
    required this.workspaceId,
    this.onCreate,
  });
  final DateTime start;
  final List<Schedule> items;
  final List<Task> tasks;
  final void Function(Schedule) onOpen;
  final void Function(DateTime) onSlot;
  final void Function(Schedule, DateTime) onMove;
  final String workspaceId;
  final VoidCallback? onCreate;

  @override
  State<_Grid> createState() => _GridState();
}

class _GridState extends State<_Grid> {
  // Dibuka dekat jadwal pertama minggu ini supaya grid tidak tampak kosong.
  late final _scroll = ScrollController(initialScrollOffset: _firstOffset());
  final _viewport = GlobalKey();

  double _firstOffset() {
    final end = widget.start.add(const Duration(days: 7));
    final hours = widget.items
        .where(
          (s) => !s.startsAt.isBefore(widget.start) && s.startsAt.isBefore(end),
        )
        .map((s) => s.startsAt.hour);
    if (hours.isEmpty) return _hourHeight;
    final first = hours.reduce((a, b) => a < b ? a : b);
    return ((first - _startHour - 1) * _hourHeight).clamp(0, double.infinity);
  }

  Timer? _autoScroll;
  double? _pointerY;

  // Target drag saat ini, dipakai ulang ketika grid auto-scroll.
  RenderBox? _dropBox;
  DateTime? _dropDay;
  Offset? _dropOffset;
  Schedule? _dragged;
  DateTime? _previewStart;

  @override
  void dispose() {
    _autoScroll?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Waktu mulai dari posisi blok, dibulatkan ke 15 menit dalam jam kalender.
  DateTime _slotFor(RenderBox box, DateTime day, Offset offset, Schedule s) {
    final y = box.globalToLocal(offset).dy;
    final minutes = _startHour * 60 + y / _hourHeight * 60;
    final length = s.endsAt.difference(s.startsAt).inMinutes;
    final latest = (_endHour * 60 - length).clamp(
      _startHour * 60,
      _endHour * 60 - _snapMinutes,
    );
    final snapped = ((minutes / _snapMinutes).round() * _snapMinutes).clamp(
      _startHour * 60,
      latest,
    );
    return DateTime(day.year, day.month, day.day, 0, snapped);
  }

  void _hoverSlot(RenderBox box, DateTime day, Offset offset, Schedule s) {
    _dropBox = box;
    _dropDay = day;
    _dropOffset = offset;
    _dragged = s;
    final next = _slotFor(box, day, offset, s);
    if (next != _previewStart) setState(() => _previewStart = next);
  }

  void _leaveSlot(DateTime day) {
    if (_dropDay != day) return;
    _dropBox = null;
    _dropDay = null;
    if (_previewStart != null) setState(() => _previewStart = null);
  }

  void _dragStarted(Schedule s) {
    _dragged = s;
    _autoScroll?.cancel();
    _autoScroll = Timer.periodic(const Duration(milliseconds: 16), (_) {
      final y = _pointerY;
      final view = _viewport.currentContext?.findRenderObject() as RenderBox?;
      if (y == null || view == null || !_scroll.hasClients) return;
      final local = view.globalToLocal(Offset(0, y)).dy;
      const edge = 40.0;
      final delta = local < edge
          ? -6.0
          : (local > view.size.height - edge ? 6.0 : 0.0);
      if (delta == 0) return;
      final p = _scroll.position;
      final next = (p.pixels + delta).clamp(0.0, p.maxScrollExtent);
      if (next == p.pixels) return;
      _scroll.jumpTo(next);
      final box = _dropBox, day = _dropDay, at = _dropOffset, item = _dragged;
      if (box != null && day != null && at != null && item != null) {
        _hoverSlot(box, day, at, item);
      }
    });
  }

  void _dragEnded() {
    _autoScroll?.cancel();
    _autoScroll = null;
    _pointerY = null;
    _dropBox = null;
    _dropDay = null;
    _dropOffset = null;
    _dragged = null;
    if (mounted && _previewStart != null) {
      setState(() => _previewStart = null);
    }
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
    final hasWeekSchedules = widget.items.any(
      (s) => days.any((d) => _sameDay(d, s.startsAt)),
    );
    final isWeekEmpty = !hasWeekSchedules && !hasDeadlines;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rLg),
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
            child: Stack(
              children: [
                SingleChildScrollView(
                  key: _viewport,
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
                              preview:
                                  _previewStart != null &&
                                      _sameDay(_previewStart!, d)
                                  ? _previewStart
                                  : null,
                              previewItem: _dragged,
                              onHover: (box, offset, s) =>
                                  _hoverSlot(box, d, offset, s),
                              onLeave: () => _leaveSlot(d),
                              onDrop: (box, offset, s) {
                                final start = _slotFor(box, d, offset, s);
                                _dragEnded();
                                widget.onMove(s, start);
                              },
                              onDragStarted: _dragStarted,
                              onDragUpdate: (y) => _pointerY = y,
                              onDragEnded: _dragEnded,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (isWeekEmpty && widget.onCreate != null)
                  Center(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 360),
                      padding: const EdgeInsets.all(S.s5),
                      decoration: BoxDecoration(
                        color: C.surface.withValues(alpha: .96),
                        borderRadius: BorderRadius.circular(S.rLg),
                        border: Border.all(color: C.border),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x141B1B1A),
                            blurRadius: 16,
                            offset: Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.calendar_today_outlined,
                            size: 24,
                            color: C.icon,
                          ),
                          const SizedBox(height: S.s3),
                          Text(
                            'Belum ada jadwal minggu ini',
                            style: T.heading,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: S.s1),
                          Text(
                            'Buat jadwal rapat supaya semua anggota tahu kapan kumpul.',
                            style: T.small,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: S.s4),
                          Btn(
                            'Jadwal baru',
                            kind: BtnKind.primary,
                            onPressed: widget.onCreate,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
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
    required this.preview,
    required this.previewItem,
    required this.onHover,
    required this.onLeave,
    required this.onDrop,
    required this.onDragStarted,
    required this.onDragUpdate,
    required this.onDragEnded,
  });
  final DateTime day;
  final List<Schedule> items;
  final void Function(Schedule) onOpen;
  final void Function(DateTime) onSlot;
  final DateTime? preview;
  final Schedule? previewItem;
  final void Function(RenderBox, Offset, Schedule) onHover, onDrop;
  final VoidCallback onLeave, onDragEnded;
  final void Function(Schedule) onDragStarted;
  final void Function(double) onDragUpdate;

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
    double heightOf(Schedule s, DateTime start) {
      final end = start.add(s.endsAt.difference(s.startsAt));
      final bottom = _sameDay(start, end)
          ? end
          : DateTime(day.year, day.month, day.day, _endHour);
      return (y(bottom) - y(start) - 2).clamp(24.0, 800.0);
    }

    return DragTarget<Schedule>(
      onWillAcceptWithDetails: (_) => true,
      onMove: (d) {
        final box = context.findRenderObject();
        if (box is RenderBox) onHover(box, d.offset, d.data);
      },
      onLeave: (_) => onLeave(),
      onAcceptWithDetails: (d) {
        final box = context.findRenderObject();
        if (box is RenderBox) onDrop(box, d.offset, d.data);
      },
      builder: (context, _, _) => GestureDetector(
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
                  key: ValueKey(s.id),
                  top: y(s.startsAt) + 1,
                  left: 3,
                  right: 3,
                  height: heightOf(s, s.startsAt),
                  child: _DraggableBlock(
                    s: s,
                    onTap: () => onOpen(s),
                    onStarted: () => onDragStarted(s),
                    onUpdate: onDragUpdate,
                    onEnded: onDragEnded,
                  ),
                ),
              if (preview != null && previewItem != null)
                Positioned(
                  top: y(preview!) + 1,
                  left: 3,
                  right: 3,
                  height: heightOf(previewItem!, preview!),
                  child: IgnorePointer(
                    child: _DropPreview(start: preview!, s: previewItem!),
                  ),
                ),
              if (isToday && now.hour >= _startHour && now.hour < _endHour)
                Positioned(
                  top: y(now),
                  left: 0,
                  right: 0,
                  child: Transform.translate(
                    offset: const Offset(0, -3),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: C.danger,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Expanded(child: Container(height: 2, color: C.danger)),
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

/// Mouse langsung seret. Sentuh perlu tahan dulu agar tetap bisa scroll.
class _DraggableBlock extends StatelessWidget {
  const _DraggableBlock({
    required this.s,
    required this.onTap,
    required this.onStarted,
    required this.onUpdate,
    required this.onEnded,
  });
  final Schedule s;
  final VoidCallback onTap, onStarted, onEnded;
  final void Function(double) onUpdate;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final block = _Block(s: s, onTap: onTap, draggable: true);
      final feedback = Material(
        color: Colors.transparent,
        child: SizedBox(
          width: box.maxWidth,
          height: box.maxHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x2E1B1B1A),
                  blurRadius: 16,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: _Block(s: s, onTap: () {}),
          ),
        ),
      );
      final dimmed = Opacity(opacity: .3, child: block);
      void update(DragUpdateDetails d) => onUpdate(d.globalPosition.dy);
      void end(_) => onEnded();
      // Perangkat dikenali per gestur, bukan saat widget dibangun.
      return _MouseDraggable(
        data: s,
        dragAnchorStrategy: childDragAnchorStrategy,
        feedback: feedback,
        childWhenDragging: dimmed,
        onDragStarted: onStarted,
        onDragUpdate: update,
        onDragEnd: end,
        child: _TouchDraggable(
          data: s,
          dragAnchorStrategy: childDragAnchorStrategy,
          feedback: feedback,
          childWhenDragging: dimmed,
          onDragStarted: onStarted,
          onDragUpdate: update,
          onDragEnd: end,
          child: block,
        ),
      );
    },
  );
}

class _MouseDraggable extends Draggable<Schedule> {
  const _MouseDraggable({
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.dragAnchorStrategy,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => ImmediateMultiDragGestureRecognizer(
    supportedDevices: const {PointerDeviceKind.mouse},
  )..onStart = onStart;
}

class _TouchDraggable extends Draggable<Schedule> {
  const _TouchDraggable({
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.dragAnchorStrategy,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => DelayedMultiDragGestureRecognizer(
    delay: kLongPressTimeout,
    supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.stylus},
  )..onStart = onStart;
}

/// Bayangan posisi baru supaya jam tujuan terbaca sebelum dilepas.
class _DropPreview extends StatelessWidget {
  const _DropPreview({required this.start, required this.s});
  final DateTime start;
  final Schedule s;

  @override
  Widget build(BuildContext context) {
    final end = start.add(s.endsAt.difference(s.startsAt));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: C.accentDefault.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: C.primary, width: 1.5),
      ),
      child: Text(
        '${hhmm(start)}-${hhmm(end)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: T.smallStrong.copyWith(
          fontSize: 12,
          color: const Color(0xFF182A63),
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.s, required this.onTap, this.draggable = false});
  final Schedule s;
  final VoidCallback onTap;
  final bool draggable;

  @override
  Widget build(BuildContext context) {
    final pal = ScheduleColors.of(s.color);
    return Semantics(
      button: true,
      label: '${s.title}, ${hhmm(s.startsAt)} sampai ${hhmm(s.endsAt)}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: pal.meta,
        borderRadius: BorderRadius.circular(S.rSm),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          mouseCursor: draggable
              ? SystemMouseCursors.grab
              : SystemMouseCursors.click,
          hoverColor: Colors.white.withValues(alpha: .14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    s.title,
                    overflow: TextOverflow.ellipsis,
                    style: T.smallStrong.copyWith(
                      fontSize: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
                Flexible(
                  child: Text(
                    '${hhmm(s.startsAt)}-${hhmm(s.endsAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.small.copyWith(fontSize: 11, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.items,
    required this.tasks,
    required this.onOpen,
    required this.onDayTap,
    required this.onTaskTap,
  });
  final DateTime month;
  final List<Schedule> items;
  final List<Task> tasks;
  final void Function(Schedule) onOpen;
  final void Function(DateTime) onDayTap;
  final void Function(Task) onTaskTap;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final first = DateTime(month.year, month.month, 1);
    final gridStart = first.subtract(Duration(days: first.weekday - 1));
    final cells = [
      for (var i = 0; i < 42; i++)
        DateTime(gridStart.year, gridStart.month, gridStart.day + i),
    ];
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rLg),
        border: Border.all(color: C.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              for (final name in _dayNames)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: S.s2),
                    child: Center(child: Text(name, style: T.smallStrong)),
                  ),
                ),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: Column(
              children: [
                for (var row = 0; row < 6; row++)
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var col = 0; col < 7; col++)
                          Expanded(
                            child: _MonthCell(
                              day: cells[row * 7 + col],
                              inMonth:
                                  cells[row * 7 + col].month == month.month,
                              isToday: _sameDay(cells[row * 7 + col], now),
                              schedules: items
                                  .where(
                                    (s) => _sameDay(
                                      s.startsAt,
                                      cells[row * 7 + col],
                                    ),
                                  )
                                  .toList(),
                              tasks: tasks
                                  .where(
                                    (t) =>
                                        t.dueAt != null &&
                                        _sameDay(
                                          t.dueAt!,
                                          cells[row * 7 + col],
                                        ),
                                  )
                                  .toList(),
                              onOpen: onOpen,
                              onDayTap: () => onDayTap(cells[row * 7 + col]),
                              onTaskTap: onTaskTap,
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
    );
  }
}

class _MonthCell extends StatelessWidget {
  const _MonthCell({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.schedules,
    required this.tasks,
    required this.onOpen,
    required this.onDayTap,
    required this.onTaskTap,
  });
  final DateTime day;
  final bool inMonth, isToday;
  final List<Schedule> schedules;
  final List<Task> tasks;
  final void Function(Schedule) onOpen;
  final VoidCallback onDayTap;
  final void Function(Task) onTaskTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onDayTap,
    child: Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: inMonth ? C.surface : C.canvas,
        border: const Border(
          right: BorderSide(color: C.subtle),
          bottom: BorderSide(color: C.subtle),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isToday ? C.primary : null,
                shape: BoxShape.circle,
              ),
              child: Text(
                '${day.day}',
                style: T.smallStrong.copyWith(
                  fontSize: 11,
                  color: isToday
                      ? Colors.white
                      : (inMonth ? C.text : C.textPlaceholder),
                ),
              ),
            ),
          ),
          for (final s in schedules.take(2))
            Builder(
              builder: (_) {
                final pal = ScheduleColors.of(s.color);
                return GestureDetector(
                  onTap: () => onOpen(s),
                  child: Container(
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: pal.bg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${hhmm(s.startsAt)} ${s.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.small.copyWith(fontSize: 10, color: pal.title),
                    ),
                  ),
                );
              },
            ),
          for (final t in tasks.take(1))
            GestureDetector(
              onTap: () => onTaskTap(t),
              child: Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: C.warningBg,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  t.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.small.copyWith(fontSize: 10, color: C.warning),
                ),
              ),
            ),
        ],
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
  late String _color = widget.schedule?.color ?? 'biru';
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
          color: _color,
        );
      } else {
        await api.updateSchedule(
          widget.workspaceId,
          s.id,
          title: _title.text.trim(),
          startsAt: start,
          endsAt: end,
          location: _place.text.trim(),
          color: _color,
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
        Wrap(
          spacing: S.s2,
          runSpacing: S.s1,
          children: [
            ActionChip(
              label: const Text('Voice room kelompok'),
              backgroundColor: _place.text == 'voice room'
                  ? C.accentSubtle
                  : C.subtle,
              onPressed: () => setState(() => _place.text = 'voice room'),
            ),
            ActionChip(
              label: const Text('Perpustakaan'),
              backgroundColor: _place.text == 'Perpustakaan'
                  ? C.accentSubtle
                  : C.subtle,
              onPressed: () => setState(() => _place.text = 'Perpustakaan'),
            ),
          ],
        ),
        const SizedBox(height: S.s2),
        TextFormField(
          controller: _place,
          style: T.body,
          decoration: const InputDecoration(hintText: 'Contoh: voice room'),
        ),
        const SizedBox(height: S.s4),
        const FieldLabel('Warna'),
        Wrap(
          spacing: S.s2,
          children: [
            for (final p in ScheduleColors.list)
              ChoiceChip(
                label: Text(p.label),
                avatar: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: p.border,
                    shape: BoxShape.circle,
                  ),
                ),
                selected: _color == p.key,
                selectedColor: p.bg,
                backgroundColor: C.subtle,
                side: BorderSide(color: _color == p.key ? p.border : C.border),
                showCheckmark: false,
                onSelected: (_) => setState(() => _color = p.key),
              ),
          ],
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

/// F-24: agenda lintas workspace dengan filter dan pratinjau kalender.
class MyCalendarPage extends StatefulWidget {
  const MyCalendarPage({super.key});

  @override
  State<MyCalendarPage> createState() => _MyCalendarPageState();
}

class _MyCalendarPageState extends State<MyCalendarPage> {
  String? _wsId;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Loader<
      ({List<WorkspaceSummary> workspaces, List<(Schedule, String)> items})
    >(
      cacheKey: 'my-calendar-v2',
      enter: true,
      load: () async {
        final home = await scope.home.refresh();
        final lists = await Future.wait(
          home.workspaces.map((w) async {
            final l = await scope.session.api.schedules(w.id);
            return l.map((s) => (s, w.name)).toList();
          }),
        );
        final now = DateTime.now();
        final sorted =
            lists
                .expand((e) => e)
                .where((e) => e.$1.endsAt.isAfter(now))
                .toList()
              ..sort((a, b) => a.$1.startsAt.compareTo(b.$1.startsAt));
        return (workspaces: home.workspaces, items: sorted);
      },
      builder: (context, data, _) {
        final filtered = _wsId == null
            ? data.items
            : data.items.where((e) => e.$1.workspaceId == _wsId).toList();
        return SingleChildScrollView(
          padding: pagePadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text('Kalender saya', style: T.title),
              ),
              const SizedBox(height: S.s2),
              Text(
                data.workspaces.isEmpty
                    ? 'Jadwal dari semua workspace-mu akan muncul di sini.'
                    : 'Jadwal mendatang dari ${data.workspaces.length} workspace-mu (${DateTime.now().timeZoneName}).',
                style: T.body.copyWith(color: C.textSecondary, fontSize: 16),
              ),
              if (data.workspaces.isNotEmpty) ...[
                const SizedBox(height: S.s4),
                Wrap(
                  spacing: S.s2,
                  runSpacing: S.s2,
                  children: [
                    ChoiceChip(
                      label: Text('Semua (${data.items.length})'),
                      selected: _wsId == null,
                      selectedColor: C.accentSubtle,
                      backgroundColor: C.subtle,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _wsId = null),
                    ),
                    for (final w in data.workspaces)
                      ChoiceChip(
                        label: Text(w.name),
                        selected: _wsId == w.id,
                        selectedColor: C.accentSubtle,
                        backgroundColor: C.subtle,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _wsId = w.id),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: S.s5),
              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: S.s5),
                  child: StateView(
                    icon: Icons.calendar_today_outlined,
                    title: 'Kalender masih kosong',
                    body: data.workspaces.isEmpty
                        ? 'Buat workspace dulu atau gabung ke kelompok untuk mulai menjadwalkan rapat.'
                        : 'Jadwal yang dibuat di kalender workspace akan muncul di sini.',
                    action: Btn(
                      data.workspaces.isEmpty
                          ? 'Kembali ke Beranda'
                          : 'Buka kalender workspace',
                      kind: BtnKind.primary,
                      onPressed: () => context.go(
                        data.workspaces.isEmpty
                            ? '/'
                            : '/w/${data.workspaces.first.id}/kalender',
                      ),
                    ),
                  ),
                )
              else
                Panel(
                  child: Column(
                    children: [
                      for (final (s, name) in filtered)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: ScheduleColors.of(s.color).bg,
                              borderRadius: BorderRadius.circular(S.rSm),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${s.startsAt.day}',
                                  style: T.bodyStrong.copyWith(
                                    height: 1.1,
                                    color: ScheduleColors.of(s.color).title,
                                  ),
                                ),
                                Text(
                                  monthShort(s.startsAt),
                                  style: T.small.copyWith(
                                    fontSize: 11,
                                    height: 1.1,
                                    color: ScheduleColors.of(s.color).meta,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          title: Text(s.title, style: T.bodyStrong),
                          subtitle: Text(
                            '${hhmm(s.startsAt)}-${hhmm(s.endsAt)} · $name${s.location.isEmpty ? '' : ' · ${s.location}'}',
                            style: T.small,
                          ),
                          onTap: () =>
                              context.go('/w/${s.workspaceId}/kalender'),
                        ),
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
