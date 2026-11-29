import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart'
    show BrowserContextMenu, HardwareKeyboard;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../core/realtime.dart';
import '../../shared/ui.dart';
import '../workspace/workspace_frame.dart';
import 'schedule_layout.dart';

const _startHour = 0, _endHour = 24;
const _hourHeight = 44.0;
const _snapMinutes = 15;
const _dayNamesId = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
const _dayNamesEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
List<String> get _dayNames => L10n.isEn ? _dayNamesEn : _dayNamesId;

DateTime _monday(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Mempersingkat nama zona waktu agar chip toolbar tidak meluap di layar sempit.
String shortTimeZoneLabel(
  DateTime dt, {
  String? timeZoneName,
  Duration? timeZoneOffset,
}) => formatShortTimeZone(
  timeZoneName ?? dt.timeZoneName,
  timeZoneOffset ?? dt.timeZoneOffset,
);

/// Memformat nama zona waktu atau offset menjadi label singkat (maks. ~6 karakter).
String formatShortTimeZone(String raw, Duration offset) {
  final trimmed = raw.trim();
  const known = {
    'western indonesia time': 'WIB',
    'central indonesia time': 'WITA',
    'eastern indonesia time': 'WIT',
    'waktu indonesia barat': 'WIB',
    'waktu indonesia tengah': 'WITA',
    'waktu indonesia timur': 'WIT',
  };
  final mapped = known[trimmed.toLowerCase()];
  if (mapped != null) return mapped;
  if (trimmed.isNotEmpty && trimmed.length <= 6) return trimmed;
  final words = trimmed
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.length >= 2 &&
      words.every((w) => RegExp(r'^[A-Z]').hasMatch(w))) {
    final initials = words.map((w) => w[0]).join();
    if (initials.length >= 2 && initials.length <= 6) {
      return initials;
    }
  }
  final totalMin = offset.inMinutes;
  final sign = totalMin >= 0 ? '+' : '-';
  final absMin = totalMin.abs();
  final hours = absMin ~/ 60;
  final mins = absMin % 60;
  return mins == 0
      ? 'UTC$sign$hours'
      : 'UTC$sign$hours:${mins.toString().padLeft(2, '0')}';
}

/// F-17, F-18, dan FR-19: kalender minggu, bulan, dan ketersediaan rapat kelompok.
class CalendarPage extends StatelessWidget {
  const CalendarPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => WorkspaceFrame(
    id: id,
    scroll: isCompact(context),
    builder: (context, w, members, _) => _Week(w: w, members: members),
  );
}

enum _CalView { week, month, availability }

class _Week extends StatefulWidget {
  const _Week({required this.w, required this.members});
  final Workspace w;
  final List<Member> members;
  @override
  State<_Week> createState() => _WeekState();
}

class _WeekState extends State<_Week> {
  /// Tanggal acuan. Minggu dan Bulan sama-sama diturunkan dari sini, jadi
  /// berganti tampilan tidak menggeser periode.
  DateTime _anchor = DateTime.now();
  DateTime _selectedDay = DateTime.now();
  DateTime get _start =>
      _monthView ? DateTime(_anchor.year, _anchor.month, 1) : _monday(_anchor);
  _CalView _view = _CalView.week;
  bool get _monthView => _view == _CalView.month;
  List<Schedule> _items = const [];
  List<Task> _tasks = const [];
  List<Availability> _availabilities = const [];
  bool _loading = true;
  Object? _error;
  StreamSubscription<RealtimeEvent>? _sub;

  CooraApi get _api => AppScope.of(context).session.api;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _subscribe();
      _load();
    });
  }

  @override
  void didUpdateWidget(_Week old) {
    super.didUpdateWidget(old);
    if (old.w.id != widget.w.id) {
      setState(() {
        _loading = true;
        _error = null;
      });
      _subscribe();
      _load();
    }
  }

  void _subscribe() {
    _sub?.cancel();
    _sub = AppScope.of(context).realtime.watch(widget.w.id).listen((e) {
      if (e.type.startsWith('schedule.') ||
          e.type.startsWith('task.') ||
          e.type == RealtimeEvent.reconnected) {
        invalidateWorkspaceCache(widget.w.id);
        _load();
      }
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
        _api
            .availabilities(widget.w.id)
            .catchError((_) => const <Availability>[]),
      ]);
      if (!mounted) return;
      final items = r[0] as List<Schedule>;
      setState(() {
        _items = items;
        _tasks = (r[1] as List<Task>)
            .where((t) => t.dueAt != null && t.status != TaskStatus.completed)
            .toList();
        _availabilities = r[2] as List<Availability>;
        _loading = false;
        _error = null;
      });
      _publishScheduleCount();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _open({Schedule? s, DateTime? at, DateTime? endAt}) async {
    final changed = await showScheduleDialog(
      context,
      workspaceId: widget.w.id,
      schedule: s,
      at: at,
      endAt: endAt,
      availabilities: _availabilities,
    );
    if (changed == true) {
      invalidateWorkspaceCache(widget.w.id);
      await _load();
      if (mounted) AppScope.of(context).home.refresh().ignore();
    }
  }

  Future<void> _openAvailability() async {
    final changed = await showAvailabilityDialog(
      context,
      workspaceId: widget.w.id,
      initialDate: _selectedDay,
    );
    if (changed == true) {
      invalidateWorkspaceCache(widget.w.id);
      await _load();
    }
  }

  Future<void> _deleteAvailability(Availability slot) async {
    try {
      await _api.deleteAvailability(widget.w.id, slot.id);
      if (!mounted) return;
      setState(() {
        _availabilities = _availabilities
            .where((x) => x.id != slot.id)
            .toList();
      });
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  void _publishScheduleCount() {
    final now = DateTime.now();
    setActualScheduleCount(
      widget.w.id,
      _items.where((s) => s.endsAt.isAfter(now)).length,
    );
  }

  void _replace(Schedule next) {
    setState(() {
      _items = [for (final x in _items) x.id == next.id ? next : x];
    });
    _publishScheduleCount();
  }

  void _replaceMany(List<Schedule> next) {
    final byId = {for (final s in next) s.id: s};
    setState(() {
      _items = [for (final x in _items) byId[x.id] ?? x];
    });
    _publishScheduleCount();
  }

  Future<void> _rescheduleBatch(
    List<Schedule> selected,
    Duration delta, {
    bool offerUndo = true,
  }) async {
    if (selected.isEmpty || delta == Duration.zero) return;
    final shifted = shiftSchedules(selected, delta);
    final messenger = ScaffoldMessenger.of(context);
    final home = AppScope.of(context).home;
    _replaceMany(shifted);
    try {
      await Future.wait([
        for (final m in shifted)
          _api.updateSchedule(
            widget.w.id,
            m.id,
            title: m.title,
            startsAt: m.startsAt,
            endsAt: m.endsAt,
            location: m.location,
            color: m.color,
          ),
      ]);
      invalidateWorkspaceCache(widget.w.id);
      home.refresh().ignore();
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 6),
          content: Text(
            offerUndo
                ? tr(
                    '${shifted.length} jadwal dipindahkan.',
                    '${enCount(shifted.length, 'schedule')} moved.',
                  )
                : tr('Jadwal dikembalikan.', 'Schedules restored.'),
          ),
          action: offerUndo
              ? SnackBarAction(
                  label: tr('Urungkan', 'Undo'),
                  textColor: C.accentDefault,
                  onPressed: () =>
                      _rescheduleBatch(shifted, -delta, offerUndo: false),
                )
              : null,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _replaceMany(selected);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Gagal memindahkan jadwal. ${errorText(e)}',
              'Failed to reschedule. ${errorText(e)}',
            ),
          ),
        ),
      );
    }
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
      invalidateWorkspaceCache(widget.w.id);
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
                ? tr(
                    '${s.title} dipindah ke ${dayMonth(start)}, ${hhmm(start)}.',
                    '${s.title} moved to ${dayMonth(start)}, ${hhmm(start)}.',
                  )
                : tr('Jadwal dikembalikan.', 'Schedule restored.'),
          ),
          action: offerUndo
              ? SnackBarAction(
                  label: tr('Urungkan', 'Undo'),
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
        SnackBar(
          content: Text(
            tr(
              'Gagal memindahkan jadwal. ${errorText(e)}',
              'Failed to reschedule. ${errorText(e)}',
            ),
          ),
        ),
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
        final next = DateTime(_anchor.year, _anchor.month + dir, 1);
        final now = DateTime.now();
        _anchor = next.year == now.year && next.month == now.month ? now : next;
      } else {
        _anchor = _anchor.add(Duration(days: 7 * dir));
      }
      _selectedDay = _anchor;
    });
  }

  void _jumpTo(DateTime date) {
    final target = DateTime(date.year, date.month, date.day);
    setState(() {
      _anchor = target;
      _selectedDay = target;
    });
  }

  DateTime? _nearestUpcomingDate() {
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    DateTime? best;
    void consider(DateTime dt) {
      if (dt.isBefore(startOfToday)) return;
      if (best == null || dt.isBefore(best!)) best = dt;
    }

    for (final s in _items) {
      consider(s.startsAt);
    }
    for (final t in _tasks) {
      if (t.dueAt != null && t.status != TaskStatus.completed) {
        consider(t.dueAt!);
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final tzLabel = shortTimeZoneLabel(DateTime.now());
    final navControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconBtn(
          Icons.chevron_left,
          label: _monthView
              ? tr('Bulan sebelumnya', 'Previous month')
              : tr('Minggu sebelumnya', 'Previous week'),
          onTap: () => _step(-1),
        ),
        const SizedBox(width: S.s2),
        IconBtn(
          Icons.chevron_right,
          label: _monthView
              ? tr('Bulan berikutnya', 'Next month')
              : tr('Minggu berikutnya', 'Next week'),
          onTap: () => _step(1),
        ),
        const SizedBox(width: S.s2),
        Btn(
          tr('Hari ini', 'Today'),
          onPressed: () {
            final now = DateTime.now();
            setState(() {
              _anchor = now;
              _selectedDay = now;
            });
          },
        ),
      ],
    );
    final viewTabs = SegmentedTabs(
      labels: [
        tr('Minggu', 'Week'),
        tr('Bulan', 'Month'),
        tr('Ketersediaan', 'Availability'),
      ],
      selected: _view.index,
      onSelect: (i) => setState(() => _view = _CalView.values[i]),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final bounded = box.hasBoundedHeight && box.maxHeight >= 440;
        final compactWidth =
            width < 960 || MediaQuery.sizeOf(context).width < 1000;
        final compactMonth = width < 680 || !bounded;
        final wrapEnter = !isCompact(context);

        final titleGroup = Row(
          children: [
            Flexible(
              child: Text(
                _view == _CalView.availability
                    ? tr('Ketersediaan rapat', 'Meeting availability')
                    : _title,
                style: T.heading.copyWith(fontSize: compactWidth ? 18 : 22),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Chip2(tzLabel),
          ],
        );
        final createBtn = Btn(
          _view == _CalView.availability
              ? tr('Tambah slot', 'Add slot')
              : tr('Jadwal baru', 'New schedule'),
          kind: BtnKind.primary,
          icon: Icons.add,
          onPressed: () {
            if (_view == _CalView.availability) {
              _openAvailability();
              return;
            }
            if (compactWidth) {
              final now = DateTime.now();
              _open(
                at: DateTime(
                  _selectedDay.year,
                  _selectedDay.month,
                  _selectedDay.day,
                  (now.hour + 1).clamp(0, 23),
                ),
              );
              return;
            }
            _open();
          },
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
                Text(tr('Jadwal kelompok', 'Group schedule'), style: T.small),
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
                Text(tr('Deadline tugas', 'Task deadline'), style: T.small),
              ],
            ),
            if (_view == _CalView.week)
              Text(
                compactWidth
                    ? tr(
                        '· Geser tanggal untuk pindah minggu · Ketuk jadwal untuk ubah',
                        '· Swipe dates to switch week · Tap a schedule to edit',
                      )
                    : tr(
                        '· Klik kanan + seret untuk pilih banyak jadwal',
                        '· Right-click + drag to select multiple schedules',
                      ),
                style: T.small,
              ),
          ],
        );

        final Widget toolbar;
        if (width >= 1040) {
          toolbar = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: titleGroup),
              const SizedBox(width: S.s3),
              navControls,
              const SizedBox(width: S.s2),
              viewTabs,
              const SizedBox(width: S.s3),
              createBtn,
            ],
          );
        } else if (width >= 780) {
          toolbar = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: titleGroup),
                  const SizedBox(width: S.s2),
                  createBtn,
                ],
              ),
              const SizedBox(height: S.s2),
              Wrap(
                spacing: S.s2,
                runSpacing: S.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [navControls, viewTabs],
              ),
            ],
          );
        } else {
          toolbar = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: titleGroup),
                  const SizedBox(width: S.s2),
                  createBtn,
                ],
              ),
              const SizedBox(height: S.s2),
              Wrap(
                spacing: S.s2,
                runSpacing: S.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [navControls],
              ),
              const SizedBox(height: S.s2),
              Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: viewTabs,
                ),
              ),
            ],
          );
        }

        final Widget body;
        if (_loading) {
          body = bounded
              ? const DelayedSpinner()
              : const SizedBox(height: 240, child: DelayedSpinner());
        } else if (_error != null && _items.isEmpty) {
          final err = StateView(
            icon: Icons.cloud_off_outlined,
            title: tr('Gagal memuat kalender', 'Failed to load calendar'),
            body: errorText(_error!),
            action: Btn(tr('Coba lagi', 'Try again'), onPressed: _load),
          );
          body = bounded ? err : SizedBox(height: 280, child: err);
        } else if (_view == _CalView.availability) {
          body = RepaintBoundary(
            child: _AvailabilityView(
              availabilities: _availabilities,
              members: widget.members,
              currentUserId: AppScope.of(context).session.user?.id ?? '',
              shrinkWrap: !bounded,
              onScheduleSlot: (start, end) => _open(at: start, endAt: end),
              onDeleteSlot: _deleteAvailability,
            ),
          );
        } else if (_monthView) {
          body = RepaintBoundary(
            child: _MonthGrid(
              month: DateTime(_start.year, _start.month, 1),
              items: _items,
              tasks: _tasks,
              compact: compactMonth,
              selectedDay: _selectedDay,
              onSelectDay: (d) => setState(() => _selectedDay = d),
              onOpen: (s) => _open(s: s),
              onDayTap: (d) => _open(at: DateTime(d.year, d.month, d.day, 19)),
              onTaskTap: (t) => context.go('/w/${t.workspaceId}/tasks?t=${t.id}'),
              onStep: _step,
            ),
          );
        } else if (compactWidth) {
          body = RepaintBoundary(
            child: _Agenda(
              start: _start,
              selectedDay: _selectedDay,
              shrinkWrap: !bounded,
              items: _items,
              tasks: _tasks,
              nearestUpcoming: _nearestUpcomingDate(),
              onSelectDay: (d) => setState(() => _selectedDay = d),
              onStep: _step,
              onJumpTo: _jumpTo,
              onOpen: (s) => _open(s: s),
              onCreateAt: (d) => _open(at: d),
              workspaceId: widget.w.id,
            ),
          );
        } else {
          final grid = RepaintBoundary(
            child: _Grid(
              start: _start,
              items: _items,
              tasks: _tasks,
              onOpen: (s) => _open(s: s),
              onSlot: (t) => _open(at: t),
              onMove: _reschedule,
              onMoveBatch: _rescheduleBatch,
              onCreate: () => _open(),
              workspaceId: widget.w.id,
            ),
          );
          body = bounded ? grid : SizedBox(height: 520, child: grid);
        }

        if (bounded) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              toolbar,
              if (_view != _CalView.availability) ...[
                const SizedBox(height: S.s2),
                legend,
              ],
              const SizedBox(height: S.s3),
              Expanded(
                child: _loading || !wrapEnter ? body : PageEnter(child: body),
              ),
            ],
          );
        }

        final content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            toolbar,
            if (_view != _CalView.availability) ...[
              const SizedBox(height: S.s2),
              legend,
            ],
            const SizedBox(height: S.s3),
            body,
          ],
        );
        return box.hasBoundedHeight
            ? SingleChildScrollView(child: content)
            : content;
      },
    );
  }
}

const _monthFullId = [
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
const _monthFullEn = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
List<String> get _monthFull => L10n.isEn ? _monthFullEn : _monthFullId;

class _Grid extends StatefulWidget {
  const _Grid({
    required this.start,
    required this.items,
    required this.tasks,
    required this.onOpen,
    required this.onSlot,
    required this.onMove,
    required this.onMoveBatch,
    required this.workspaceId,
    this.onCreate,
  });
  final DateTime start;
  final List<Schedule> items;
  final List<Task> tasks;
  final void Function(Schedule) onOpen;
  final void Function(DateTime) onSlot;
  final void Function(Schedule, DateTime) onMove;
  final void Function(List<Schedule>, Duration) onMoveBatch;
  final String workspaceId;
  final VoidCallback? onCreate;

  @override
  State<_Grid> createState() => _GridState();
}

class _GridState extends State<_Grid> {
  static const _timeAxisWidth = 56.0;

  // Dibuka dekat jam aktif / jadwal pertama minggu ini pada grid 24 jam penuh.
  late final _scroll = ScrollController(initialScrollOffset: _firstOffset());
  final _viewport = GlobalKey();
  final _gridContentKey = GlobalKey();

  double _firstOffset() {
    final end = widget.start.add(const Duration(days: 7));
    final hours = widget.items
        .where(
          (s) => !s.startsAt.isBefore(widget.start) && s.startsAt.isBefore(end),
        )
        .map((s) => s.startsAt.hour);
    if (hours.isEmpty) return 7 * _hourHeight;
    final first = hours.reduce((a, b) => a < b ? a : b);
    return ((first - _startHour - 1) * _hourHeight).clamp(0.0, 18 * _hourHeight);
  }

  Timer? _autoScroll;
  double? _pointerY;

  // Target drag saat ini, dipakai ulang ketika grid auto-scroll.
  RenderBox? _dropBox;
  DateTime? _dropDay;
  Offset? _dropOffset;
  Schedule? _dragged;
  DateTime? _previewStart;

  // Multi-select desktop dengan klik kanan + seret (marquee).
  Set<String> _selectedIds = {};
  Set<String> _marqueeBase = const {};
  Offset? _marqueeStart;
  Offset? _marqueeCurrent;
  bool _marqueeActive = false;
  bool _contextDisabled = false;

  @override
  void didUpdateWidget(_Grid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final validIds = {for (final s in widget.items) s.id};
    if (_selectedIds.any((id) => !validIds.contains(id))) {
      _selectedIds = _selectedIds.where(validIds.contains).toSet();
    }
  }

  @override
  void dispose() {
    _autoScroll?.cancel();
    _setWebContextMenu(disable: false);
    _scroll.dispose();
    super.dispose();
  }

  void _setWebContextMenu({required bool disable}) {
    if (!kIsWeb || _contextDisabled == disable) return;
    _contextDisabled = disable;
    if (disable) {
      BrowserContextMenu.disableContextMenu();
    } else {
      BrowserContextMenu.enableContextMenu();
    }
  }

  List<DateTime> get _days => [
    for (var i = 0; i < 7; i++)
      DateTime(widget.start.year, widget.start.month, widget.start.day + i),
  ];

  /// Waktu mulai dari posisi blok, dibulatkan ke 15 menit dalam jam kalender 00:00–24:00.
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

  void _startAutoScroll(VoidCallback onTick) {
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
      onTick();
    });
  }

  void _dragStarted(Schedule s) {
    _dragged = s;
    _startAutoScroll(() {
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

  void _toggleSelect(String id) {
    setState(() {
      if (!_selectedIds.remove(id)) {
        _selectedIds.add(id);
      }
    });
  }

  Rect? get _activeMarqueeRect {
    if (!_marqueeActive || _marqueeStart == null || _marqueeCurrent == null) {
      return null;
    }
    if ((_marqueeCurrent! - _marqueeStart!).distance < 4) return null;
    return Rect.fromPoints(_marqueeStart!, _marqueeCurrent!);
  }

  void _updateMarqueeFromGlobal(Offset globalPos) {
    final gridBox =
        _gridContentKey.currentContext?.findRenderObject() as RenderBox?;
    if (gridBox == null) return;
    final local = gridBox.globalToLocal(globalPos);
    final clamped = Offset(
      local.dx.clamp(0.0, gridBox.size.width),
      local.dy.clamp(0.0, gridBox.size.height),
    );
    _marqueeCurrent = clamped;
    final rect = _activeMarqueeRect;
    if (rect == null) {
      setState(() {});
      return;
    }
    final hits = schedulesIntersectingMarquee(
      marquee: rect,
      days: _days,
      items: widget.items,
      gridWidth: gridBox.size.width,
      hourHeight: _hourHeight,
      startHour: _startHour,
      endHour: _endHour,
      timeAxisWidth: _timeAxisWidth,
    );
    setState(() {
      _selectedIds = {..._marqueeBase, ...hits};
    });
  }

  void _onPointerDown(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.mouse ||
        (e.buttons & kSecondaryMouseButton) == 0) {
      return;
    }
    final gridBox =
        _gridContentKey.currentContext?.findRenderObject() as RenderBox?;
    if (gridBox == null) return;
    final additive =
        HardwareKeyboard.instance.isShiftPressed ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final local = gridBox.globalToLocal(e.position);
    setState(() {
      _marqueeActive = true;
      _marqueeStart = local;
      _marqueeCurrent = local;
      _marqueeBase = additive ? Set<String>.from(_selectedIds) : <String>{};
      if (!additive) {
        _selectedIds = {};
      }
    });
    _pointerY = e.position.dy;
    _startAutoScroll(() {
      if (_marqueeActive && _pointerY != null && _marqueeCurrent != null) {
        final box =
            _gridContentKey.currentContext?.findRenderObject() as RenderBox?;
        if (box == null) return;
        final curGlobal = box.localToGlobal(_marqueeCurrent!);
        _updateMarqueeFromGlobal(Offset(curGlobal.dx, _pointerY!));
      }
    });
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!_marqueeActive) return;
    _pointerY = e.position.dy;
    _updateMarqueeFromGlobal(e.position);
  }

  void _finishMarquee({required bool canceled}) {
    if (!_marqueeActive) return;
    _autoScroll?.cancel();
    _autoScroll = null;
    _pointerY = null;
    if (!canceled &&
        _marqueeStart != null &&
        _marqueeCurrent != null &&
        (_marqueeCurrent! - _marqueeStart!).distance < 4) {
      final gridBox =
          _gridContentKey.currentContext?.findRenderObject() as RenderBox?;
      if (gridBox != null) {
        final tapHits = schedulesIntersectingMarquee(
          marquee: Rect.fromCenter(
            center: _marqueeStart!,
            width: 2,
            height: 2,
          ),
          days: _days,
          items: widget.items,
          gridWidth: gridBox.size.width,
          hourHeight: _hourHeight,
          startHour: _startHour,
          endHour: _endHour,
          timeAxisWidth: _timeAxisWidth,
        );
        if (tapHits.isNotEmpty) {
          _selectedIds = {..._marqueeBase};
          for (final id in tapHits) {
            if (!_selectedIds.remove(id)) _selectedIds.add(id);
          }
        }
      }
    }
    setState(() {
      _marqueeActive = false;
      _marqueeStart = null;
      _marqueeCurrent = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final days = _days;
    final hasDeadlines = widget.tasks.any(
      (t) => days.any((d) => _sameDay(d, t.dueAt!)),
    );
    final hasWeekSchedules = widget.items.any(
      (s) => days.any((d) => _sameDay(d, s.startsAt)),
    );
    final isWeekEmpty = !hasWeekSchedules && !hasDeadlines;

    final selectedItems = [
      for (final s in widget.items)
        if (_selectedIds.contains(s.id)) s,
    ];
    final isBatchDragging =
        _previewStart != null &&
        _dragged != null &&
        selectedItems.length > 1 &&
        _selectedIds.contains(_dragged!.id);
    final batchDelta = isBatchDragging
        ? _previewStart!.difference(_dragged!.startsAt)
        : null;
    final previewItems = <(Schedule, DateTime)>[
      if (isBatchDragging && batchDelta != null)
        for (final s in selectedItems) (s, s.startsAt.add(batchDelta))
      else if (_previewStart != null && _dragged != null)
        (_dragged!, _previewStart!),
    ];
    final marqueeRect = _activeMarqueeRect;

    return MouseRegion(
      onEnter: (_) => _setWebContextMenu(disable: true),
      onExit: (_) => _setWebContextMenu(disable: false),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(S.rLg),
          border: Border.all(color: C.border),
        ),
        child: Column(
          children: [
            if (_selectedIds.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: S.s4,
                  vertical: S.s2,
                ),
                decoration: BoxDecoration(
                  color: C.accentSubtle,
                  border: Border(bottom: BorderSide(color: C.border)),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_box_outlined,
                      size: 16,
                      color: C.accentText,
                    ),
                    const SizedBox(width: S.s2),
                    Expanded(
                      child: Text(
                        tr(
                          '${_selectedIds.length} jadwal dipilih — seret salah satu untuk memindahkan bersamaan',
                          '${enCount(_selectedIds.length, 'schedule')} selected — drag any one to move together',
                        ),
                        style: T.smallStrong.copyWith(color: C.accentText),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: S.s2),
                    Btn(
                      tr('Batal pilih', 'Clear'),
                      kind: BtnKind.ghost,
                      onPressed: () => setState(() => _selectedIds.clear()),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                const SizedBox(width: _timeAxisWidth),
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
                      width: _timeAxisWidth,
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
                                    '/w/${widget.workspaceId}/tasks?t=${t.id}',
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
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: _onPointerDown,
                      onPointerMove: _onPointerMove,
                      onPointerUp: (_) => _finishMarquee(canceled: false),
                      onPointerCancel: (_) => _finishMarquee(canceled: true),
                      child: SizedBox(
                        key: _gridContentKey,
                        height: (_endHour - _startHour) * _hourHeight,
                        child: Stack(
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  width: _timeAxisWidth,
                                  child: Stack(
                                    children: [
                                      for (
                                        var h = _startHour;
                                        h < _endHour;
                                        h++
                                      )
                                        Positioned(
                                          top: (h - _startHour) * _hourHeight +
                                              2,
                                          left: 8,
                                          child: Text(
                                            '${h.toString().padLeft(2, '0')}.00',
                                            style: T.small.copyWith(
                                              fontSize: 11,
                                            ),
                                          ),
                                        ),
                                      Positioned(
                                        bottom: 2,
                                        left: 8,
                                        child: Text(
                                          '24.00',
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
                                      selectedIds: _selectedIds,
                                      batchCount: selectedItems.length,
                                      previews: [
                                        for (final p in previewItems)
                                          if (_sameDay(p.$2, d)) p,
                                      ],
                                      onOpen: (s) {
                                        final mod =
                                            HardwareKeyboard
                                                .instance
                                                .isControlPressed ||
                                            HardwareKeyboard
                                                .instance
                                                .isMetaPressed ||
                                            HardwareKeyboard
                                                .instance
                                                .isShiftPressed;
                                        if (mod) {
                                          _toggleSelect(s.id);
                                        } else {
                                          widget.onOpen(s);
                                        }
                                      },
                                      onSlot: (at) {
                                        if (_selectedIds.isNotEmpty) {
                                          setState(() => _selectedIds.clear());
                                        } else {
                                          widget.onSlot(at);
                                        }
                                      },
                                      onHover: (box, offset, s) =>
                                          _hoverSlot(box, d, offset, s),
                                      onLeave: () => _leaveSlot(d),
                                      onDrop: (box, offset, s) {
                                        final start = _slotFor(
                                          box,
                                          d,
                                          offset,
                                          s,
                                        );
                                        final delta = start.difference(
                                          s.startsAt,
                                        );
                                        final batch =
                                            _selectedIds.contains(s.id) &&
                                                selectedItems.length > 1
                                            ? List<Schedule>.of(selectedItems)
                                            : null;
                                        _dragEnded();
                                        if (batch != null) {
                                          widget.onMoveBatch(batch, delta);
                                        } else {
                                          if (_selectedIds.isNotEmpty) {
                                            setState(
                                              () => _selectedIds.clear(),
                                            );
                                          }
                                          widget.onMove(s, start);
                                        }
                                      },
                                      onDragStarted: _dragStarted,
                                      onDragUpdate: (y) => _pointerY = y,
                                      onDragEnded: _dragEnded,
                                    ),
                                  ),
                              ],
                            ),
                            if (marqueeRect != null)
                              Positioned.fromRect(
                                rect: marqueeRect,
                                child: IgnorePointer(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: C.primary.withValues(alpha: .14),
                                      border: Border.all(
                                        color: C.primary,
                                        width: 1.5,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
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
                              color: Color(0x14151B2B),
                              blurRadius: 16,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.calendar_today_outlined,
                              size: 24,
                              color: C.icon,
                            ),
                            const SizedBox(height: S.s3),
                            Text(
                              tr(
                                'Belum ada jadwal minggu ini',
                                'No schedules this week yet',
                              ),
                              style: T.heading,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: S.s1),
                            Text(
                              tr(
                                'Buat jadwal rapat supaya semua anggota tahu kapan kumpul.',
                                'Create a meeting schedule so everyone knows when to meet.',
                              ),
                              style: T.small,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: S.s4),
                            Btn(
                              tr('Jadwal baru', 'New schedule'),
                              kind: BtnKind.primary,
                              icon: Icons.add,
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
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.day,
    required this.items,
    required this.selectedIds,
    required this.batchCount,
    required this.previews,
    required this.onOpen,
    required this.onSlot,
    required this.onHover,
    required this.onLeave,
    required this.onDrop,
    required this.onDragStarted,
    required this.onDragUpdate,
    required this.onDragEnded,
  });
  final DateTime day;
  final List<Schedule> items;
  final Set<String> selectedIds;
  final int batchCount;
  final List<(Schedule, DateTime)> previews;
  final void Function(Schedule) onOpen;
  final void Function(DateTime) onSlot;
  final void Function(RenderBox, Offset, Schedule) onHover, onDrop;
  final VoidCallback onLeave, onDragEnded;
  final void Function(Schedule) onDragStarted;
  final void Function(double) onDragUpdate;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isToday = _sameDay(day, now);
    double y(DateTime t) => scheduleY(
      t,
      hourHeight: _hourHeight,
      startHour: _startHour,
      endHour: _endHour,
    );
    double heightOf(Schedule s, DateTime start) => scheduleBlockHeight(
      s,
      start,
      day,
      hourHeight: _hourHeight,
      startHour: _startHour,
      endHour: _endHour,
    );

    final laidOut = layoutOverlappingSchedules(items);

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
          final hour = (_startHour + (e.localPosition.dy / _hourHeight).floor())
              .clamp(_startHour, _endHour - 1);
          onSlot(DateTime(day.year, day.month, day.day, hour));
        },
        child: Container(
          decoration: BoxDecoration(
            color: isToday
                ? (C.dark
                      ? C.accentSubtle.withValues(alpha: .4)
                      : const Color(0xFFF7F9FE))
                : null,
            border: Border(left: BorderSide(color: C.border)),
          ),
          child: LayoutBuilder(
            builder: (context, colBox) {
              const pad = 2.0;
              const gap = 2.0;
              final usable = math.max(0.0, colBox.maxWidth - pad * 2);
              return Stack(
                children: [
                  for (var h = 1; h < _endHour - _startHour; h++)
                    Positioned(
                      top: h * _hourHeight,
                      left: 0,
                      right: 0,
                      child: Divider(height: 1, color: C.subtle),
                    ),
                  for (final entry in laidOut)
                    () {
                      final s = entry.schedule;
                      final isSelected = selectedIds.contains(s.id);
                      final bounds = scheduleColumnBounds(
                        column: entry.column,
                        columnCount: entry.columnCount,
                        usableWidth: usable,
                        pad: pad,
                        gap: gap,
                      );
                      return Positioned(
                        key: ValueKey(s.id),
                        top: y(s.startsAt) + 1,
                        left: bounds.left,
                        width: bounds.width,
                        height: heightOf(s, s.startsAt),
                        child: _DraggableBlock(
                          s: s,
                          selected: isSelected,
                          badgeCount: isSelected && batchCount > 1
                              ? batchCount
                              : 0,
                          onTap: () => onOpen(s),
                          onStarted: () => onDragStarted(s),
                          onUpdate: onDragUpdate,
                          onEnded: onDragEnded,
                        ),
                      );
                    }(),
                  for (final (ps, pStart) in previews)
                    Positioned(
                      top: y(pStart) + 1,
                      left: 3,
                      right: 3,
                      height: heightOf(ps, pStart),
                      child: IgnorePointer(
                        child: _DropPreview(start: pStart, s: ps),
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
                              decoration: BoxDecoration(
                                color: C.danger,
                                shape: BoxShape.circle,
                              ),
                            ),
                            Expanded(
                              child: Container(height: 2, color: C.danger),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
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
    required this.selected,
    required this.badgeCount,
    required this.onTap,
    required this.onStarted,
    required this.onUpdate,
    required this.onEnded,
  });
  final Schedule s;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap, onStarted, onEnded;
  final void Function(double) onUpdate;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final block = _Block(
        s: s,
        onTap: onTap,
        draggable: true,
        selected: selected,
      );
      final feedback = Material(
        color: Colors.transparent,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            SizedBox(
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
                child: _Block(s: s, onTap: () {}, selected: selected),
              ),
            ),
            if (badgeCount > 1)
              Positioned(
                top: -8,
                right: -8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: C.primary,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: T.smallStrong.copyWith(
                      fontSize: 11,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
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
          color: C.accentText,
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({
    required this.s,
    required this.onTap,
    this.draggable = false,
    this.selected = false,
  });
  final Schedule s;
  final VoidCallback onTap;
  final bool draggable;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final pal = ScheduleColors.of(s.color);
    return Tooltip(
      message: '${s.title}\n${hhmm(s.startsAt)} – ${hhmm(s.endsAt)}',
      waitDuration: const Duration(milliseconds: 350),
      child: Semantics(
        button: true,
        selected: selected,
        label: tr(
          '${s.title}, ${hhmm(s.startsAt)} sampai ${hhmm(s.endsAt)}',
          '${s.title}, ${hhmm(s.startsAt)} to ${hhmm(s.endsAt)}',
        ),
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: pal.meta,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(S.rSm),
            side: BorderSide(
              color: selected ? C.text : C.surface.withValues(alpha: .85),
              width: selected ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            mouseCursor: draggable
                ? SystemMouseCursors.grab
                : SystemMouseCursors.click,
            hoverColor: Colors.white.withValues(alpha: .14),
            child: LayoutBuilder(
              builder: (context, box) {
                final isShort = box.hasBoundedHeight && box.maxHeight < 40;
                return Container(
                  padding: isShort
                      ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
                      : const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  child: Stack(
                    children: [
                      if (isShort)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.only(right: selected ? 16 : 0),
                            child: Text(
                              '${s.title} · ${hhmm(s.startsAt)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.smallStrong.copyWith(
                                fontSize: 11.5,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        )
                      else
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Flexible(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: selected ? 16 : 0,
                                ),
                                child: Text(
                                  s.title,
                                  overflow: TextOverflow.ellipsis,
                                  style: T.smallStrong.copyWith(
                                    fontSize: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            Flexible(
                              child: Text(
                                '${hhmm(s.startsAt)}-${hhmm(s.endsAt)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.small.copyWith(
                                  fontSize: 11,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (selected)
                        const Positioned(
                          top: 0,
                          right: 0,
                          child: Icon(
                            Icons.check_circle,
                            size: 13,
                            color: Colors.white,
                          ),
                        ),
                    ],
                  ),
                );
              },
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
    this.compact = false,
    this.selectedDay,
    this.onSelectDay,
    this.onStep,
  });
  final DateTime month;
  final List<Schedule> items;
  final List<Task> tasks;
  final void Function(Schedule) onOpen;
  final void Function(DateTime) onDayTap;
  final void Function(Task) onTaskTap;
  final bool compact;
  final DateTime? selectedDay;
  final ValueChanged<DateTime>? onSelectDay;
  final ValueChanged<int>? onStep;

  void _onHorizontalDragEnd(DragEndDetails details) {
    final step = onStep;
    if (step == null) return;
    final v = details.primaryVelocity ?? 0;
    if (v < -200) {
      step(1);
    } else if (v > 200) {
      step(-1);
    }
  }

  DateTime _activeDay(DateTime now) {
    final s = selectedDay;
    if (s != null && s.year == month.year && s.month == month.month) {
      return DateTime(s.year, s.month, s.day);
    }
    if (now.year == month.year && now.month == month.month) {
      return DateTime(now.year, now.month, now.day);
    }
    return DateTime(month.year, month.month, 1);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final active = _activeDay(now);
    final first = DateTime(month.year, month.month, 1);
    final gridStart = first.subtract(Duration(days: first.weekday - 1));
    final cells = [
      for (var i = 0; i < 42; i++)
        DateTime(gridStart.year, gridStart.month, gridStart.day + i),
    ];

    Widget cellAt(int row, int col) {
      final d = cells[row * 7 + col];
      return Expanded(
        child: _MonthCell(
          day: d,
          inMonth: d.month == month.month,
          isToday: _sameDay(d, now),
          isSelected: compact && _sameDay(d, active),
          compact: compact,
          schedules: items.where((s) => _sameDay(s.startsAt, d)).toList()
            ..sort((a, b) => a.startsAt.compareTo(b.startsAt)),
          tasks: tasks
              .where((t) => t.dueAt != null && _sameDay(t.dueAt!, d))
              .toList(),
          onOpen: onOpen,
          onDayTap: () => compact ? onSelectDay?.call(d) : onDayTap(d),
          onTaskTap: onTaskTap,
        ),
      );
    }

    final header = Row(
      children: [
        for (final name in _dayNames)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: S.s2),
              child: Center(child: Text(name, style: T.smallStrong)),
            ),
          ),
      ],
    );

    if (compact) {
      final daySchedules = items
          .where((s) => _sameDay(s.startsAt, active))
          .toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
      final dayTasks = tasks
          .where((t) => t.dueAt != null && _sameDay(t.dueAt!, active))
          .toList();
      final gridCard = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragEnd: onStep == null ? null : _onHorizontalDragEnd,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: C.surface,
            borderRadius: BorderRadius.circular(S.rLg),
            border: Border.all(color: C.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              header,
              const Divider(height: 1),
              for (var row = 0; row < 6; row++)
                SizedBox(
                  height: 48,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var col = 0; col < 7; col++) cellAt(row, col),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
      final detailCard = Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(longDate(active), style: T.section)),
                const SizedBox(width: S.s2),
                Btn(
                  tr('Tambah', 'Add'),
                  icon: Icons.add,
                  onPressed: () => onDayTap(active),
                ),
              ],
            ),
            const SizedBox(height: S.s3),
            if (daySchedules.isEmpty && dayTasks.isEmpty)
              Text(
                tr(
                  'Tidak ada jadwal atau deadline di tanggal ini.',
                  'No schedules or deadlines on this date.',
                ),
                style: T.small,
              ),
            for (final s in daySchedules)
              SizedBox(
                height: 56,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _Block(s: s, onTap: () => onOpen(s)),
                ),
              ),
            for (final t in dayTasks)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.flag_outlined,
                  size: 18,
                  color: C.warning,
                ),
                title: Text(t.title, style: T.body),
                subtitle: Text(
                  tr('Deadline tugas', 'Task deadline'),
                  style: T.small,
                ),
                onTap: () => onTaskTap(t),
              ),
          ],
        ),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [gridCard, const SizedBox(height: S.s3), detailCard],
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: onStep == null ? null : _onHorizontalDragEnd,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(S.rLg),
          border: Border.all(color: C.border),
        ),
        child: Column(
          children: [
            header,
            const Divider(height: 1),
            Expanded(
              child: Column(
                children: [
                  for (var row = 0; row < 6; row++)
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var col = 0; col < 7; col++) cellAt(row, col),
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
}

class _MonthCell extends StatelessWidget {
  const _MonthCell({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.isSelected,
    required this.compact,
    required this.schedules,
    required this.tasks,
    required this.onOpen,
    required this.onDayTap,
    required this.onTaskTap,
  });
  final DateTime day;
  final bool inMonth, isToday, isSelected, compact;
  final List<Schedule> schedules;
  final List<Task> tasks;
  final void Function(Schedule) onOpen;
  final VoidCallback onDayTap;
  final void Function(Task) onTaskTap;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      final dots = <Color>[
        for (final s in schedules) ScheduleColors.of(s.color).border,
        for (var i = 0; i < tasks.length; i++) C.warning,
      ];
      return InkWell(
        onTap: onDayTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          decoration: BoxDecoration(
            color: isSelected
                ? C.accentSubtle
                : (inMonth ? C.surface : C.canvas),
            border: Border(
              right: BorderSide(color: C.subtle),
              bottom: BorderSide(color: C.subtle),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isToday ? C.primary : null,
                  border: isSelected && !isToday
                      ? Border.all(color: C.primary, width: 1.5)
                      : null,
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
              const SizedBox(height: 3),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final c in dots.take(3))
                      Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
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

    return InkWell(
      onTap: onDayTap,
      child: Container(
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: inMonth ? C.surface : C.canvas,
          border: Border(
            right: BorderSide(color: C.subtle),
            bottom: BorderSide(color: C.subtle),
          ),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final maxChips = ((box.maxHeight - 30) / 21).floor().clamp(0, 3);
            final totalItems = schedules.length + tasks.length;
            final hasOverflow = totalItems > maxChips;
            final visibleSlots = hasOverflow
                ? math.max(0, maxChips - 1)
                : maxChips;
            final shownSchedules = schedules.take(visibleSlots).toList();
            final remaining = math.max(0, visibleSlots - shownSchedules.length);
            final shownTasks = tasks.take(remaining).toList();
            final overflowCount =
                totalItems - shownSchedules.length - shownTasks.length;
            return Column(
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
                for (final s in shownSchedules)
                  Builder(
                    builder: (_) {
                      final pal = ScheduleColors.of(s.color);
                      return Tooltip(
                        message:
                            '${s.title}\n${hhmm(s.startsAt)} – ${hhmm(s.endsAt)}',
                        waitDuration: const Duration(milliseconds: 350),
                        child: GestureDetector(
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
                              style: T.small.copyWith(
                                fontSize: 10,
                                color: pal.title,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                for (final t in shownTasks)
                  Tooltip(
                    message:
                        '${t.title}\n${t.dueAt != null ? '${dayMonth(t.dueAt!)} ${hhmm(t.dueAt!)}' : tr('Deadline tugas', 'Task deadline')}',
                    waitDuration: const Duration(milliseconds: 350),
                    child: GestureDetector(
                      onTap: () => onTaskTap(t),
                      child: Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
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
                            fontSize: 10,
                            color: C.warning,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (overflowCount > 0 && box.maxHeight >= 44)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, left: 2),
                    child: Text(
                      '+$overflowCount',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.smallStrong.copyWith(
                        fontSize: 10,
                        color: C.textSecondary,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Layar sempit: strip minggu selalu tampil di atas agenda per hari.
class _Agenda extends StatelessWidget {
  const _Agenda({
    required this.start,
    required this.selectedDay,
    required this.items,
    required this.tasks,
    required this.onSelectDay,
    required this.onStep,
    required this.onOpen,
    required this.onCreateAt,
    required this.workspaceId,
    this.nearestUpcoming,
    this.onJumpTo,
    this.shrinkWrap = false,
  });
  final DateTime start, selectedDay;
  final List<Schedule> items;
  final List<Task> tasks;
  final ValueChanged<DateTime> onSelectDay;
  final ValueChanged<int> onStep;
  final DateTime? nearestUpcoming;
  final ValueChanged<DateTime>? onJumpTo;
  final void Function(Schedule) onOpen;
  final ValueChanged<DateTime> onCreateAt;
  final String workspaceId;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final days = [
      for (var i = 0; i < 7; i++)
        DateTime(start.year, start.month, start.day + i),
    ];
    final activeDay = days.any((d) => _sameDay(d, selectedDay))
        ? selectedDay
        : (days.any((d) => _sameDay(d, now)) ? now : days.first);

    final weekStrip = GestureDetector(
      key: const ValueKey('agenda-week-strip'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -200) {
          onStep(1);
        } else if (v > 200) {
          onStep(-1);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: S.s1, vertical: S.s1),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(S.rLg),
          border: Border.all(color: C.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconBtn(
                  Icons.chevron_left,
                  key: const ValueKey('agenda-prev-week'),
                  label: tr('Minggu sebelumnya', 'Previous week'),
                  onTap: () => onStep(-1),
                ),
                Expanded(
                  child: Text(
                    '${dayMonth(days.first)} – ${dayMonth(days.last)}',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.smallStrong.copyWith(color: C.textSecondary),
                  ),
                ),
                IconBtn(
                  Icons.chevron_right,
                  key: const ValueKey('agenda-next-week'),
                  label: tr('Minggu berikutnya', 'Next week'),
                  onTap: () => onStep(1),
                ),
              ],
            ),
            Row(
              children: [
                for (final (i, d) in days.indexed)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final isToday = _sameDay(d, now);
                        final isSelected = _sameDay(d, activeDay);
                        final hasSchedule = items.any(
                          (s) => _sameDay(s.startsAt, d),
                        );
                        final hasTask = tasks.any(
                          (t) => t.dueAt != null && _sameDay(t.dueAt!, d),
                        );
                        return InkWell(
                          borderRadius: BorderRadius.circular(S.rSm),
                          onTap: () => onSelectDay(d),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(
                              color: isSelected && !isToday
                                  ? C.accentSubtle
                                  : null,
                              borderRadius: BorderRadius.circular(S.rSm),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _dayNames[i],
                                  style: T.small.copyWith(fontSize: 11),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  width: 28,
                                  height: 28,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: isToday ? C.primary : null,
                                    border: isSelected && !isToday
                                        ? Border.all(
                                            color: C.primary,
                                            width: 1.5,
                                          )
                                        : null,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    '${d.day}',
                                    style: T.smallStrong.copyWith(
                                      color: isToday ? Colors.white : C.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SizedBox(
                                  height: 6,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (hasSchedule)
                                        Container(
                                          width: 5,
                                          height: 5,
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: C.primary,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      if (hasTask)
                                        Container(
                                          width: 5,
                                          height: 5,
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: C.warning,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );

    final startOfToday = DateTime(now.year, now.month, now.day);
    final weekEndExclusive = DateTime(start.year, start.month, start.day + 7);
    bool inVisibleWeek(DateTime dt) =>
        !dt.isBefore(days.first) && dt.isBefore(weekEndExclusive);
    final weekHasUpcoming =
        items.any(
          (s) => !s.startsAt.isBefore(startOfToday) && inVisibleWeek(s.startsAt),
        ) ||
        tasks.any(
          (t) =>
              t.dueAt != null &&
              t.status != TaskStatus.completed &&
              !t.dueAt!.isBefore(startOfToday) &&
              inVisibleWeek(t.dueAt!),
        );
    final showJumpToNearest =
        !weekHasUpcoming &&
        nearestUpcoming != null &&
        !inVisibleWeek(nearestUpcoming!) &&
        onJumpTo != null;

    final jumpBanner = showJumpToNearest
        ? Padding(
            padding: const EdgeInsets.only(bottom: S.s3),
            child: Panel(
              padding: S.s3,
              child: Wrap(
                spacing: S.s2,
                runSpacing: S.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    tr(
                      'Lompat ke deadline/jadwal terdekat (${dayMonth(nearestUpcoming!)})',
                      'Jump to nearest deadline/schedule (${dayMonth(nearestUpcoming!)})',
                    ),
                    style: T.smallStrong.copyWith(color: C.text),
                  ),
                  Btn(
                    tr('Lompat', 'Jump to nearest'),
                    kind: BtnKind.secondary,
                    icon: Icons.arrow_forward_rounded,
                    onPressed: () => onJumpTo!(nearestUpcoming!),
                  ),
                ],
              ),
            ),
          )
        : null;

    final hasAnyItemsInWeek = days.any(
      (d) =>
          items.any((s) => _sameDay(s.startsAt, d)) ||
          tasks.any((t) => _sameDay(t.dueAt!, d)),
    );
    final orderedDays = [
      activeDay,
      for (final d in days)
        if (!_sameDay(d, activeDay)) d,
    ];

    final rows = <Widget>[];
    if (hasAnyItemsInWeek) {
      for (final d in orderedDays) {
        final isSelected = _sameDay(d, activeDay);
        final ss = items.where((s) => _sameDay(s.startsAt, d)).toList()
          ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
        final ts = tasks.where((t) => _sameDay(t.dueAt!, d)).toList();
        if (ss.isEmpty && ts.isEmpty) {
          if (isSelected) {
            rows.add(
              Padding(
                padding: const EdgeInsets.only(top: S.s2, bottom: S.s2),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.s3,
                    vertical: S.s2,
                  ),
                  decoration: BoxDecoration(
                    color: C.accentSubtle.withValues(alpha: .45),
                    borderRadius: BorderRadius.circular(S.rMd),
                    border: Border.all(color: C.border),
                  ),
                  child: Wrap(
                    spacing: S.s2,
                    runSpacing: S.s1,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(
                        tr(
                          '${longDate(d)} · Kosong',
                          '${longDate(d)} · No items',
                        ),
                        style: T.smallStrong.copyWith(color: C.primaryText),
                      ),
                      Btn(
                        tr('Tambah di ${dayMonth(d)}', 'Add on ${dayMonth(d)}'),
                        kind: BtnKind.ghost,
                        icon: Icons.add,
                        onPressed: () =>
                            onCreateAt(DateTime(d.year, d.month, d.day, 19)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          continue;
        }
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: S.s3, bottom: S.s1),
            child: Row(
              children: [
                if (isSelected) ...[
                  Container(
                    width: 3,
                    height: 14,
                    decoration: BoxDecoration(
                      color: C.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    longDate(d),
                    style: T.smallStrong.copyWith(
                      color: isSelected ? C.primaryText : C.text,
                    ),
                  ),
                ),
              ],
            ),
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
              leading: Icon(
                Icons.flag_outlined,
                size: 18,
                color: C.warning,
              ),
              title: Text(t.title, style: T.body),
              subtitle: Text(
                tr('Deadline tugas', 'Task deadline'),
                style: T.small,
              ),
              onTap: () => context.go('/w/$workspaceId/tasks?t=${t.id}'),
            ),
          );
        }
      }
    }

    final emptyCard = Panel(
      child: Column(
        children: [
          Icon(Icons.calendar_today_outlined, size: 22, color: C.icon),
          const SizedBox(height: S.s2),
          Text(
            tr(
              'Minggu ini belum ada jadwal',
              'No schedules this week yet',
            ),
            style: T.section,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: S.s1),
          Text(
            tr(
              'Buat jadwal rapat supaya semua anggota tahu kapan kumpul.',
              'Create a meeting schedule so everyone knows when to meet.',
            ),
            style: T.small,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: S.s3),
          Btn(
            tr(
              'Tambah di ${dayMonth(activeDay)}',
              'Add on ${dayMonth(activeDay)}',
            ),
            kind: BtnKind.primary,
            icon: Icons.add,
            onPressed: () => onCreateAt(
              DateTime(activeDay.year, activeDay.month, activeDay.day, 19),
            ),
          ),
        ],
      ),
    );

    if (shrinkWrap) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          weekStrip,
          const SizedBox(height: S.s3),
          ?jumpBanner,
          if (rows.isEmpty) emptyCard else ...rows,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        weekStrip,
        const SizedBox(height: S.s3),
        ?jumpBanner,
        Expanded(
          child: rows.isEmpty ? emptyCard : ListView(children: rows),
        ),
      ],
    );
  }
}

/// Mengembalikan true bila ada perubahan.
Future<bool?> showScheduleDialog(
  BuildContext context, {
  required String workspaceId,
  Schedule? schedule,
  DateTime? at,
  DateTime? endAt,
  List<Availability> availabilities = const [],
}) => showCooraDialog<bool>(
  context,
  title: schedule == null
      ? tr('Jadwal baru', 'New schedule')
      : tr('Edit jadwal', 'Edit schedule'),
  scrollable: false,
  builder: (_) => _ScheduleForm(
    workspaceId: workspaceId,
    schedule: schedule,
    at: at,
    endAt: endAt,
    availabilities: availabilities,
  ),
);

/// Dialog untuk menambah slot ketersediaan rapat anggota (FR-19).
Future<bool?> showAvailabilityDialog(
  BuildContext context, {
  required String workspaceId,
  DateTime? initialDate,
}) => showCooraDialog<bool>(
  context,
  title: tr('Tambah ketersediaan', 'Add availability'),
  builder: (_) => _AvailabilityForm(
    workspaceId: workspaceId,
    initialDate: initialDate,
  ),
);

class _AvailabilityView extends StatelessWidget {
  const _AvailabilityView({
    required this.availabilities,
    required this.members,
    required this.currentUserId,
    required this.shrinkWrap,
    required this.onScheduleSlot,
    required this.onDeleteSlot,
  });

  final List<Availability> availabilities;
  final List<Member> members;
  final String currentUserId;
  final bool shrinkWrap;
  final void Function(DateTime start, DateTime end) onScheduleSlot;
  final Future<void> Function(Availability slot) onDeleteSlot;

  String _fmtHm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}.${d.minute.toString().padLeft(2, '0')}';

  String _fmtRange(DateTime start, DateTime end) => _sameDay(start, end)
      ? '${longDate(start)} · ${_fmtHm(start)}–${_fmtHm(end)}'
      : '${longDate(start)} ${_fmtHm(start)} – ${longDate(end)} ${_fmtHm(end)}';

  (String label, Color bg, Color fg) _statusStyle(String status) =>
      switch (status) {
        'unavailable' => (
          tr('Berhalangan', 'Unavailable'),
          C.dangerBg,
          C.danger,
        ),
        'maybe' => (tr('Mungkin', 'Maybe'), C.warningBg, C.warning),
        _ => (tr('Tersedia', 'Available'), C.successBg, C.success),
      };

  @override
  Widget build(BuildContext context) {
    final namesById = {for (final m in members) m.userId: m.displayName};
    String resolveName(String uid, [String fallback = '']) {
      final fromMembers = namesById[uid]?.trim() ?? '';
      if (fromMembers.isNotEmpty) return fromMembers;
      if (fallback.trim().isNotEmpty) return fallback.trim();
      return tr('Anggota', 'Member');
    }

    final agreed = computeAgreedAvailabilitySlots(availabilities);
    final sortedSlots = List<Availability>.from(availabilities)
      ..sort((a, b) => a.slotStart.compareTo(b.slotStart));

    final children = <Widget>[
      Container(
        padding: const EdgeInsets.all(S.s4),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(S.rMd),
          border: Border.all(color: C.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Cari waktu rapat sepakat bersama tim',
                'Find agreed meeting times with your team',
              ),
              style: T.bodyStrong,
            ),
            const SizedBox(height: 2),
            Text(
              tr(
                'Isi rentang jam luangmu; Coora menghitung irisan waktu terbaik yang bebas bentrok.',
                'Submit your free hours; Coora finds overlapping windows with minimal conflicts.',
              ),
              style: T.small.copyWith(color: C.textSecondary),
            ),
          ],
        ),
      ),
      const SizedBox(height: S.s4),
      if (availabilities.isEmpty)
        StateView(
          icon: Icons.event_available_outlined,
          title: tr('Belum ada slot ketersediaan', 'No availability slots yet'),
          body: tr(
            'Tambahkan waktu luangmu agar anggota lain tahu kapan paling cocok untuk rapat kelompok.',
            'Add your free time slots so teammates know the best window to meet.',
          ),
        )
      else ...[
        Text(
          tr('Rekomendasi waktu sepakat', 'Suggested agreed times'),
          style: T.heading,
        ),
        const SizedBox(height: S.s2),
        if (agreed.isEmpty)
          Container(
            padding: const EdgeInsets.all(S.s3),
            decoration: BoxDecoration(
              color: C.warningBg,
              borderRadius: BorderRadius.circular(S.rMd),
              border: Border.all(color: C.border),
            ),
            child: Text(
              tr(
                'Belum ada slot dengan status tersedia atau mungkin.',
                'No slots marked available or maybe yet.',
              ),
              style: T.small.copyWith(color: C.warning),
            ),
          )
        else
          for (final slot in agreed.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: S.s2),
              child: Container(
                padding: const EdgeInsets.all(S.s3),
                decoration: BoxDecoration(
                  color: C.surface,
                  borderRadius: BorderRadius.circular(S.rMd),
                  border: Border.all(
                    color: slot.unavailableUserIds.isEmpty
                        ? C.success
                        : C.border,
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final iconBox = Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: slot.unavailableUserIds.isEmpty
                            ? C.successBg
                            : C.warningBg,
                        borderRadius: BorderRadius.circular(S.rSm),
                      ),
                      child: Icon(
                        slot.unavailableUserIds.isEmpty
                            ? Icons.event_available_outlined
                            : Icons.schedule_outlined,
                        size: 18,
                        color: slot.unavailableUserIds.isEmpty
                            ? C.success
                            : C.warning,
                      ),
                    );
                    final details = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _fmtRange(slot.start, slot.end),
                          style: T.bodyStrong,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            tr(
                              '${slot.availableCount} tersedia',
                              '${slot.availableCount} available',
                            ),
                            if (slot.maybeUserIds.isNotEmpty)
                              tr(
                                '${slot.maybeUserIds.length} mungkin',
                                '${slot.maybeUserIds.length} maybe',
                              ),
                            if (slot.unavailableUserIds.isNotEmpty)
                              tr(
                                '${slot.unavailableUserIds.length} bentrok',
                                enCount(
                                  slot.unavailableUserIds.length,
                                  'conflict',
                                ),
                              ),
                            if (slot.availableUserIds.isNotEmpty)
                              slot.availableUserIds
                                  .map((uid) => resolveName(uid))
                                  .join(', '),
                          ].join(' · '),
                          style: T.small.copyWith(color: C.textSecondary),
                        ),
                      ],
                    );
                    final scheduleBtn = Btn(
                      tr('Buat rapat', 'Schedule'),
                      kind: slot.unavailableUserIds.isEmpty
                          ? BtnKind.primary
                          : BtnKind.secondary,
                      icon: Icons.add,
                      onPressed: () => onScheduleSlot(slot.start, slot.end),
                    );
                    if (box.maxWidth < 520) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              iconBox,
                              const SizedBox(width: S.s3),
                              Expanded(child: details),
                            ],
                          ),
                          const SizedBox(height: S.s3),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: scheduleBtn,
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        iconBox,
                        const SizedBox(width: S.s3),
                        Expanded(child: details),
                        const SizedBox(width: S.s2),
                        scheduleBtn,
                      ],
                    );
                  },
                ),
              ),
            ),
        const SizedBox(height: S.s4),
        Text(
          tr('Semua slot anggota', 'All member slots'),
          style: T.heading,
        ),
        const SizedBox(height: S.s2),
        for (final slot in sortedSlots)
          Padding(
            padding: const EdgeInsets.only(bottom: S.s2),
            child: Builder(
              builder: (_) {
                final (statusLabel, bg, fg) = _statusStyle(slot.status);
                final canDelete =
                    currentUserId.isNotEmpty && slot.userId == currentUserId;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.s3,
                    vertical: S.s2 + 2,
                  ),
                  decoration: BoxDecoration(
                    color: C.surface,
                    borderRadius: BorderRadius.circular(S.rMd),
                    border: Border.all(color: C.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              resolveName(slot.userId, slot.userName),
                              style: T.bodyStrong,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _fmtRange(slot.slotStart, slot.slotEnd),
                              style: T.small.copyWith(color: C.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: S.s2),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(S.rSm),
                        ),
                        child: Text(
                          statusLabel,
                          style: T.smallStrong.copyWith(color: fg),
                        ),
                      ),
                      if (canDelete) ...[
                        const SizedBox(width: S.s1),
                        IconBtn(
                          Icons.delete_outline,
                          label: tr('Hapus slot', 'Delete slot'),
                          onTap: () => onDeleteSlot(slot),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    ];

    if (shrinkWrap) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: S.s6),
      children: children,
    );
  }
}

class _AvailabilityForm extends StatefulWidget {
  const _AvailabilityForm({required this.workspaceId, this.initialDate});
  final String workspaceId;
  final DateTime? initialDate;

  @override
  State<_AvailabilityForm> createState() => _AvailabilityFormState();
}

class _AvailabilityFormState extends State<_AvailabilityForm> {
  late DateTime _date;
  late TimeOfDay _from;
  late TimeOfDay _to;
  String _status = 'available';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final base = widget.initialDate ?? now;
    _date = DateTime(base.year, base.month, base.day);
    final startHour = (now.hour + 1).clamp(8, 21);
    _from = TimeOfDay(hour: startHour, minute: 0);
    _to = TimeOfDay(hour: (startHour + 2).clamp(9, 23), minute: 0);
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
      helpText: tr('Pilih tanggal', 'Select date'),
      cancelText: tr('Batal', 'Cancel'),
      confirmText: tr('Pilih', 'Select'),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickTime(bool from) async {
    final t = await showTimePicker(
      context: context,
      initialTime: from ? _from : _to,
      helpText: from
          ? tr('Jam mulai', 'Start time')
          : tr('Jam selesai', 'End time'),
      cancelText: tr('Batal', 'Cancel'),
      confirmText: tr('Pilih', 'Select'),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t != null) setState(() => from ? _from = t : _to = t);
  }

  Future<void> _submit() async {
    final start = _at(_from);
    final end = _at(_to);
    if (!end.isAfter(start)) {
      setState(
        () => _error = tr(
          'Jam selesai harus setelah jam mulai.',
          'End time must be after start time.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).session.api.createAvailability(
        widget.workspaceId,
        slotStart: start,
        slotEnd: end,
        status: _status,
      );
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

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FieldLabel(tr('Tanggal', 'Date')),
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
                FieldLabel(tr('Mulai', 'Start')),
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
                FieldLabel(tr('Selesai', 'End')),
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
      FieldLabel(tr('Status ketersediaan', 'Availability status')),
      Wrap(
        spacing: S.s2,
        runSpacing: S.s1,
        children: [
          ChoicePill(
            label: tr('Tersedia', 'Available'),
            selected: _status == 'available',
            onTap: () => setState(() => _status = 'available'),
          ),
          ChoicePill(
            label: tr('Mungkin', 'Maybe'),
            selected: _status == 'maybe',
            onTap: () => setState(() => _status = 'maybe'),
          ),
          ChoicePill(
            label: tr('Berhalangan', 'Unavailable'),
            selected: _status == 'unavailable',
            onTap: () => setState(() => _status = 'unavailable'),
          ),
        ],
      ),
      if (_error != null) ...[
        const SizedBox(height: S.s3),
        Text(_error!, style: T.small.copyWith(color: C.danger)),
      ],
      const SizedBox(height: S.s5),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Btn(
            tr('Batal', 'Cancel'),
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: S.s2),
          Btn(
            tr('Simpan slot', 'Save slot'),
            kind: BtnKind.primary,
            busy: _busy,
            onPressed: _submit,
          ),
        ],
      ),
    ],
  );
}

class _ScheduleForm extends StatefulWidget {
  const _ScheduleForm({
    required this.workspaceId,
    this.schedule,
    this.at,
    this.endAt,
    this.availabilities = const [],
  });
  final String workspaceId;
  final Schedule? schedule;
  final DateTime? at;
  final DateTime? endAt;
  final List<Availability> availabilities;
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
  String? _locationMode;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = widget.schedule;
    final loc = (s?.location ?? '').trim();
    final lower = loc.toLowerCase();
    if (loc.isEmpty) {
      _locationMode = null;
    } else if (lower == 'voice room' ||
        lower == 'group voice room' ||
        lower == 'voice room kelompok') {
      _locationMode = 'voice';
    } else {
      _locationMode = 'other';
    }
    final now = DateTime.now();
    final base =
        s?.startsAt ??
        widget.at ??
        DateTime(now.year, now.month, now.day, (now.hour + 1).clamp(0, 23));
    _date = DateTime(base.year, base.month, base.day);
    _from = TimeOfDay.fromDateTime(base);
    final customEnd = s?.endsAt ?? widget.endAt;
    _to = (customEnd != null && customEnd.isAfter(base))
        ? TimeOfDay.fromDateTime(customEnd)
        : (base.hour >= 23
              ? const TimeOfDay(hour: 23, minute: 59)
              : TimeOfDay(hour: base.hour + 1, minute: base.minute));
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
      helpText: tr('Pilih tanggal', 'Select date'),
      cancelText: tr('Batal', 'Cancel'),
      confirmText: tr('Pilih', 'Select'),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickTime(bool from) async {
    final t = await showTimePicker(
      context: context,
      initialTime: from ? _from : _to,
      helpText: from
          ? tr('Jam mulai', 'Start time')
          : tr('Jam selesai', 'End time'),
      cancelText: tr('Batal', 'Cancel'),
      confirmText: tr('Pilih', 'Select'),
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
      setState(
        () => _error = tr(
          'Jam selesai harus setelah jam mulai.',
          'End time must be after start time.',
        ),
      );
      return;
    }
    final api = AppScope.of(context).session.api;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = widget.schedule;
      final loc = switch (_locationMode) {
        'voice' => 'voice room',
        'other' => _place.text.trim(),
        _ => '',
      };
      if (s == null) {
        await api.createSchedule(
          widget.workspaceId,
          title: _title.text.trim(),
          startsAt: start,
          endsAt: end,
          location: loc,
          color: _color,
        );
      } else {
        await api.updateSchedule(
          widget.workspaceId,
          s.id,
          title: _title.text.trim(),
          startsAt: start,
          endsAt: end,
          location: loc,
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
      title: tr('Hapus jadwal ini?', 'Delete this schedule?'),
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              '"${widget.schedule!.title}" hilang dari kalender semua anggota.',
              '"${widget.schedule!.title}" will be removed from everyone\'s calendar.',
            ),
            style: T.body,
          ),
          const SizedBox(height: S.s5),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn(
                tr('Batal', 'Cancel'),
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              const SizedBox(width: S.s2),
              Btn(
                tr('Hapus jadwal', 'Delete schedule'),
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
      if (mounted) nav.pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  String _colorLabel(SchedulePalette p) => switch (p.key) {
    'biru' => tr('Biru', 'Blue'),
    'hijau' => tr('Hijau', 'Green'),
    'ungu' => tr('Ungu', 'Purple'),
    'merah-muda' => tr('Merah muda', 'Pink'),
    'abu' => tr('Abu', 'Gray'),
    _ => p.label,
  };

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(S.s5, S.s3, S.s5, S.s3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
        FieldLabel(tr('Judul', 'Title')),
        TextFormField(
          controller: _title,
          autofocus: allowAutofocus,
          style: T.body,
          decoration: InputDecoration(
            hintText: tr('Contoh: Rapat progres', 'Example: Progress meeting'),
          ),
          validator: (v) => (v ?? '').trim().isEmpty
              ? tr('Judul wajib diisi.', 'Title is required.')
              : null,
        ),
        const SizedBox(height: S.s3),
        FieldLabel(tr('Tanggal', 'Date')),
        Btn(
          longDate(_date),
          icon: Icons.calendar_today_outlined,
          expand: true,
          onPressed: _pickDate,
        ),
        const SizedBox(height: S.s3),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FieldLabel(tr('Mulai', 'Start')),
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
                  FieldLabel(tr('Selesai', 'End')),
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
        const SizedBox(height: S.s3),
        if (widget.availabilities.isNotEmpty) ...[
          Builder(
            builder: (_) {
              final start = _at(_from);
              final end = _at(_to);
              if (!end.isAfter(start)) return const SizedBox.shrink();
              final c = evaluateScheduleConsensus(
                start,
                end,
                widget.availabilities,
              );
              if (c.available + c.maybe + c.unavailable == 0) {
                return const SizedBox.shrink();
              }
              final hasConflict = c.unavailable > 0;
              return Container(
                margin: const EdgeInsets.only(bottom: S.s3),
                padding: const EdgeInsets.all(S.s3),
                decoration: BoxDecoration(
                  color: hasConflict ? C.warningBg : C.successBg,
                  borderRadius: BorderRadius.circular(S.rSm),
                  border: Border.all(color: C.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      hasConflict
                          ? Icons.warning_amber_rounded
                          : Icons.check_circle_outline,
                      size: 16,
                      color: hasConflict ? C.warning : C.success,
                    ),
                    const SizedBox(width: S.s2),
                    Expanded(
                      child: Text(
                        hasConflict
                            ? tr(
                                '${c.unavailable} anggota berhalangan di jam ini (${c.available} tersedia, ${c.maybe} mungkin).',
                                '${enCount(c.unavailable, 'member')} unavailable at this time (${c.available} available, ${c.maybe} maybe).',
                              )
                            : tr(
                                'Waktu sepakat cocok: ${c.available} tersedia${c.maybe > 0 ? ', ${c.maybe} mungkin' : ''}.',
                                'Good meeting window: ${c.available} available${c.maybe > 0 ? ', ${c.maybe} maybe' : ''}.',
                              ),
                        style: T.small.copyWith(
                          color: hasConflict ? C.warning : C.success,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
        FieldLabel(tr('Tempat atau link', 'Location or link')),
        Wrap(
          spacing: S.s2,
          runSpacing: S.s1,
          children: [
            ChoicePill(
              label: tr('Voice room kelompok', 'Group voice room'),
              selected: _locationMode == 'voice',
              onTap: () => setState(
                () => _locationMode = _locationMode == 'voice' ? null : 'voice',
              ),
            ),
            ChoicePill(
              label: tr('Lainnya', 'Other'),
              selected: _locationMode == 'other',
              onTap: () => setState(() {
                if (_locationMode == 'other') {
                  _locationMode = null;
                } else {
                  _locationMode = 'other';
                  if (_place.text.trim().toLowerCase() == 'voice room') {
                    _place.clear();
                  }
                }
              }),
            ),
          ],
        ),
        if (_locationMode == 'other') ...[
          const SizedBox(height: S.s2),
          TextFormField(
            controller: _place,
            autofocus: allowAutofocus,
            style: T.body,
            decoration: InputDecoration(
              hintText: tr(
                'Contoh: Perpustakaan atau link Meet',
                'Example: Room 201 or Meet link',
              ),
            ),
          ),
        ],
        const SizedBox(height: S.s3),
        FieldLabel(tr('Warna', 'Color')),
        Wrap(
          spacing: S.s2,
          runSpacing: S.s2,
          children: [
            for (final p in ScheduleColors.list)
              ChoiceChip(
                label: Text(_colorLabel(p)),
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
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(S.s5, S.s3, S.s5, S.s5),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: C.border)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                Text(_error!, style: T.small.copyWith(color: C.danger)),
                const SizedBox(height: S.s3),
              ],
              Row(
                children: [
                  if (widget.schedule != null)
                    Btn(
                      tr('Hapus', 'Delete'),
                      kind: BtnKind.danger,
                      onPressed: _delete,
                    ),
                  const Spacer(),
                  Btn(
                    widget.schedule == null
                        ? tr('Simpan jadwal', 'Save schedule')
                        : tr('Simpan perubahan', 'Save changes'),
                    kind: BtnKind.primary,
                    busy: _busy,
                    onPressed: _submit,
                  ),
                ],
              ),
            ],
          ),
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
  bool _refreshingHome = false;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Loader<
      ({List<WorkspaceSummary> workspaces, List<(Schedule, String)> items})
    >(
      cacheKey: 'my-calendar-v2',
      enter: true,
      load: () async {
        _refreshingHome = true;
        final HomeData home;
        try {
          home = await scope.home.refresh();
        } finally {
          _refreshingHome = false;
        }
        final lists = await Future.wait(
          home.workspaces.map((w) async {
            final l = await scope.session.api.schedules(w.id);
            return l.map((s) => (s, w.name)).toList();
          }),
        );
        final now = DateTime.now();
        for (var i = 0; i < home.workspaces.length; i++) {
          setActualScheduleCount(
            home.workspaces[i].id,
            lists[i].where((e) => e.$1.endsAt.isAfter(now)).length,
          );
        }
        final sorted =
            lists
                .expand((e) => e)
                .where((e) => e.$1.endsAt.isAfter(now))
                .toList()
              ..sort((a, b) => a.$1.startsAt.compareTo(b.$1.startsAt));
        setActualScheduleCount('__all__', sorted.length);
        return (workspaces: home.workspaces, items: sorted);
      },
      builder: (context, data, reload) {
        final filtered = _wsId == null
            ? data.items
            : data.items.where((e) => e.$1.workspaceId == _wsId).toList();
        return _HomeSync(
          home: scope.home,
          shouldIgnore: () => _refreshingHome,
          onChanged: reload,
          child: SingleChildScrollView(
          padding: pagePadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(tr('Kalender saya', 'My calendar'), style: T.title),
              ),
              const SizedBox(height: S.s2),
              Text(
                data.workspaces.isEmpty
                    ? tr(
                        'Jadwal dari semua workspace-mu akan muncul di sini.',
                        'Schedules across all your workspaces will appear here.',
                      )
                    : tr(
                        'Jadwal mendatang dari ${data.workspaces.length} workspace-mu (${shortTimeZoneLabel(DateTime.now())}).',
                        'Upcoming schedules from ${enCount(data.workspaces.length, 'workspace')} (${shortTimeZoneLabel(DateTime.now())}).',
                      ),
                style: T.body.copyWith(color: C.textSecondary, fontSize: 16),
              ),
              if (data.workspaces.isNotEmpty) ...[
                const SizedBox(height: S.s4),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedTabs(
                    labels: [
                      tr('Semua', 'All'),
                      for (final w in data.workspaces) w.name,
                    ],
                    counts: [
                      data.items.length,
                      for (final w in data.workspaces)
                        data.items
                            .where((e) => e.$1.workspaceId == w.id)
                            .length,
                    ],
                    selected: _wsId == null
                        ? 0
                        : data.workspaces.indexWhere((w) => w.id == _wsId) + 1,
                    onSelect: (i) => setState(
                      () => _wsId = i == 0 ? null : data.workspaces[i - 1].id,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: S.s5),
              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: S.s5),
                  child: StateView(
                    icon: Icons.calendar_today_outlined,
                    title: tr('Kalender masih kosong', 'Calendar is empty'),
                    body: data.workspaces.isEmpty
                        ? tr(
                            'Buat workspace dulu atau gabung ke kelompok untuk mulai menjadwalkan rapat.',
                            'Create a workspace or join a group to start scheduling meetings.',
                          )
                        : tr(
                            'Jadwal yang dibuat di kalender workspace akan muncul di sini.',
                            'Schedules created in a workspace calendar will appear here.',
                          ),
                    action: Btn(
                      data.workspaces.isEmpty
                          ? tr('Kembali ke Beranda', 'Back to Home')
                          : tr('Buka kalender workspace', 'Open workspace calendar'),
                      kind: BtnKind.primary,
                      onPressed: () => context.go(
                        data.workspaces.isEmpty
                            ? '/'
                            : '/w/${data.workspaces.first.id}/calendar',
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
                            tr(
                              '${hhmm(s.startsAt)} sampai ${hhmm(s.endsAt)} di $name${s.location.isEmpty ? '' : ', ${s.location}'}',
                              '${hhmm(s.startsAt)} to ${hhmm(s.endsAt)} in $name${s.location.isEmpty ? '' : ', ${s.location}'}',
                            ),
                            style: T.small,
                          ),
                          onTap: () =>
                              context.go('/w/${s.workspaceId}/calendar'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
          ),
        );
      },
    );
  }
}

class _HomeSync extends StatefulWidget {
  const _HomeSync({
    required this.home,
    required this.shouldIgnore,
    required this.onChanged,
    required this.child,
  });

  final HomeStore home;
  final bool Function() shouldIgnore;
  final VoidCallback onChanged;
  final Widget child;

  @override
  State<_HomeSync> createState() => _HomeSyncState();
}

class _HomeSyncState extends State<_HomeSync> {
  HomeData? _last;

  @override
  void initState() {
    super.initState();
    _last = widget.home.data;
    widget.home.addListener(_onHome);
  }

  @override
  void didUpdateWidget(covariant _HomeSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.home != widget.home) {
      oldWidget.home.removeListener(_onHome);
      _last = widget.home.data;
      widget.home.addListener(_onHome);
    }
  }

  void _onHome() {
    final next = widget.home.data;
    if (next == null || identical(next, _last)) return;
    _last = next;
    if (widget.shouldIgnore()) return;
    widget.onChanged();
  }

  @override
  void dispose() {
    widget.home.removeListener(_onHome);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
