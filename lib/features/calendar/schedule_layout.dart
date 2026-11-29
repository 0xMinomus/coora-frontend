import 'dart:math' as math;
import 'dart:ui' show Rect;

import '../../core/models.dart';

/// Posisi horizontal satu blok jadwal agar jadwal bertumpuk tampil berdampingan.
class PositionedSchedule {
  const PositionedSchedule({
    required this.schedule,
    required this.column,
    required this.columnCount,
  });

  final Schedule schedule;
  final int column;
  final int columnCount;
}

/// Menghitung kolom samping untuk jadwal yang bertumpuk pada satu hari.
List<PositionedSchedule> layoutOverlappingSchedules(
  List<Schedule> items, {
  Duration minVisualDuration = const Duration(minutes: 30),
}) {
  if (items.isEmpty) return const [];

  DateTime visualEnd(Schedule s) {
    final minEnd = s.startsAt.add(minVisualDuration);
    return s.endsAt.isAfter(minEnd) ? s.endsAt : minEnd;
  }

  final sorted = List<Schedule>.from(items)
    ..sort((a, b) {
      final startCmp = a.startsAt.compareTo(b.startsAt);
      if (startCmp != 0) return startCmp;
      final endCmp = visualEnd(b).compareTo(visualEnd(a));
      if (endCmp != 0) return endCmp;
      return a.id.compareTo(b.id);
    });

  final out = <PositionedSchedule>[];
  var cluster = <Schedule>[];
  var clusterMaxEnd = DateTime.fromMillisecondsSinceEpoch(0);

  void flushCluster() {
    if (cluster.isEmpty) return;
    final laneEnds = <DateTime>[];
    final assigned = <(Schedule, int)>[];
    for (final s in cluster) {
      var lane = -1;
      for (var i = 0; i < laneEnds.length; i++) {
        if (!s.startsAt.isBefore(laneEnds[i])) {
          lane = i;
          laneEnds[i] = visualEnd(s);
          break;
        }
      }
      if (lane == -1) {
        lane = laneEnds.length;
        laneEnds.add(visualEnd(s));
      }
      assigned.add((s, lane));
    }
    final cols = laneEnds.length;
    for (final (s, col) in assigned) {
      out.add(PositionedSchedule(schedule: s, column: col, columnCount: cols));
    }
  }

  for (final s in sorted) {
    final end = visualEnd(s);
    if (cluster.isNotEmpty && !s.startsAt.isBefore(clusterMaxEnd)) {
      flushCluster();
      cluster = <Schedule>[];
      clusterMaxEnd = end;
    } else if (cluster.isEmpty || end.isAfter(clusterMaxEnd)) {
      clusterMaxEnd = end;
    }
    cluster.add(s);
  }
  flushCluster();
  return out;
}

double scheduleY(
  DateTime t, {
  required double hourHeight,
  int startHour = 0,
  int endHour = 24,
}) =>
    ((t.hour + t.minute / 60.0) - startHour).clamp(
      0.0,
      (endHour - startHour).toDouble(),
    ) *
    hourHeight;

double scheduleBlockHeight(
  Schedule s,
  DateTime start,
  DateTime day, {
  required double hourHeight,
  int startHour = 0,
  int endHour = 24,
}) {
  final end = start.add(s.endsAt.difference(s.startsAt));
  final dayEnd = DateTime(day.year, day.month, day.day + 1);
  final topY = scheduleY(
    start,
    hourHeight: hourHeight,
    startHour: startHour,
    endHour: endHour,
  );
  final double bottomY;
  if (!end.isBefore(dayEnd)) {
    bottomY = (endHour - startHour) * hourHeight;
  } else {
    bottomY = scheduleY(
      end,
      hourHeight: hourHeight,
      startHour: startHour,
      endHour: endHour,
    );
  }
  return (bottomY - topY - 2).clamp(24.0, (endHour - startHour) * hourHeight);
}

bool _sameCalDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Menghitung posisi horizontal `(left, width)` blok jadwal di dalam kolom hari selebar [usableWidth].
({double left, double width}) scheduleColumnBounds({
  required int column,
  required int columnCount,
  required double usableWidth,
  double pad = 2.0,
  double gap = 2.0,
}) {
  if (usableWidth <= 0) return (left: pad, width: 0.0);
  if (columnCount <= 1) return (left: pad, width: usableWidth);
  final rawW = (usableWidth - gap * (columnCount - 1)) / columnCount;
  final w = math.min(usableWidth, math.max(12.0, rawW));
  final maxOffset = math.max(0.0, usableWidth - w);
  final step = rawW >= 12.0 ? (w + gap) : maxOffset / (columnCount - 1);
  final offset = (column * step).clamp(0.0, maxOffset);
  final clampedW = math.min(w, usableWidth - offset);
  return (left: pad + offset, width: clampedW);
}

/// Mengembalikan id jadwal yang tersentuh kotak seleksi [marquee] pada grid kalender.
Set<String> schedulesIntersectingMarquee({
  required Rect marquee,
  required List<DateTime> days,
  required List<Schedule> items,
  required double gridWidth,
  required double hourHeight,
  int startHour = 0,
  int endHour = 24,
  double timeAxisWidth = 56.0,
}) {
  if (days.isEmpty || gridWidth <= timeAxisWidth || items.isEmpty) {
    return const {};
  }
  final dayWidth = (gridWidth - timeAxisWidth) / days.length;
  const pad = 2.0;
  const gap = 2.0;
  final usable = math.max(0.0, dayWidth - pad * 2);
  final hit = <String>{};

  for (var di = 0; di < days.length; di++) {
    final day = days[di];
    final colX0 = timeAxisWidth + di * dayWidth;
    final dayItems = items.where((s) => _sameCalDay(s.startsAt, day)).toList();
    if (dayItems.isEmpty) continue;
    for (final entry in layoutOverlappingSchedules(dayItems)) {
      final s = entry.schedule;
      final bounds = scheduleColumnBounds(
        column: entry.column,
        columnCount: entry.columnCount,
        usableWidth: usable,
        pad: pad,
        gap: gap,
      );
      final w = bounds.width;
      final left = colX0 + bounds.left;
      final top =
          scheduleY(
            s.startsAt,
            hourHeight: hourHeight,
            startHour: startHour,
            endHour: endHour,
          ) +
          1;
      final h = scheduleBlockHeight(
        s,
        s.startsAt,
        day,
        hourHeight: hourHeight,
        startHour: startHour,
        endHour: endHour,
      );
      final rect = Rect.fromLTWH(left, top, w, h);
      if (rect.overlaps(marquee)) {
        hit.add(s.id);
      }
    }
  }
  return hit;
}

/// Menggeser seluruh jadwal dalam [items] sebesar [delta] tanpa mengubah metadata lain.
List<Schedule> shiftSchedules(List<Schedule> items, Duration delta) => [
  for (final s in items)
    Schedule(
      id: s.id,
      workspaceId: s.workspaceId,
      workspaceName: s.workspaceName,
      title: s.title,
      startsAt: s.startsAt.add(delta),
      endsAt: s.endsAt.add(delta),
      location: s.location,
      color: s.color,
    ),
];

/// Slot waktu sepakat hasil irisan ketersediaan anggota pada rentang yang sama.
class AgreedSlot {
  const AgreedSlot({
    required this.start,
    required this.end,
    required this.availableUserIds,
    required this.maybeUserIds,
    required this.unavailableUserIds,
  });

  final DateTime start;
  final DateTime end;
  final List<String> availableUserIds;
  final List<String> maybeUserIds;
  final List<String> unavailableUserIds;

  int get availableCount => availableUserIds.length;
  int get positiveCount => availableUserIds.length + maybeUserIds.length;
}

int _availabilityRank(String status) => switch (status) {
  'unavailable' => 2,
  'maybe' => 1,
  _ => 0,
};

bool _sameStringList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Menghitung interval waktu paling sepakat untuk rapat dari slot ketersediaan anggota.
List<AgreedSlot> computeAgreedAvailabilitySlots(List<Availability> slots) {
  final valid = slots.where((s) => s.slotEnd.isAfter(s.slotStart)).toList();
  if (valid.isEmpty) return const [];

  final boundariesMs = <int>{};
  for (final s in valid) {
    boundariesMs.add(s.slotStart.millisecondsSinceEpoch);
    boundariesMs.add(s.slotEnd.millisecondsSinceEpoch);
  }
  final sortedMs = boundariesMs.toList()..sort();
  final rawIntervals = <AgreedSlot>[];

  for (var i = 0; i < sortedMs.length - 1; i++) {
    final t0 = DateTime.fromMillisecondsSinceEpoch(sortedMs[i]);
    final t1 = DateTime.fromMillisecondsSinceEpoch(sortedMs[i + 1]);
    if (!t1.isAfter(t0)) continue;

    final byUser = <String, String>{};
    for (final s in valid) {
      if (!s.slotStart.isAfter(t0) && !s.slotEnd.isBefore(t1)) {
        final key = s.userId.isNotEmpty ? s.userId : s.id;
        final prev = byUser[key];
        if (prev == null ||
            _availabilityRank(s.status) > _availabilityRank(prev)) {
          byUser[key] = s.status;
        }
      }
    }
    if (byUser.isEmpty) continue;

    final avail = <String>[];
    final maybe = <String>[];
    final unavail = <String>[];
    byUser.forEach((uid, status) {
      switch (status) {
        case 'unavailable':
          unavail.add(uid);
        case 'maybe':
          maybe.add(uid);
        default:
          avail.add(uid);
      }
    });
    if (avail.isEmpty && maybe.isEmpty) continue;
    avail.sort();
    maybe.sort();
    unavail.sort();

    final cur = AgreedSlot(
      start: t0,
      end: t1,
      availableUserIds: List<String>.unmodifiable(avail),
      maybeUserIds: List<String>.unmodifiable(maybe),
      unavailableUserIds: List<String>.unmodifiable(unavail),
    );
    if (rawIntervals.isNotEmpty) {
      final last = rawIntervals.last;
      if (last.end == cur.start &&
          _sameStringList(last.availableUserIds, cur.availableUserIds) &&
          _sameStringList(last.maybeUserIds, cur.maybeUserIds) &&
          _sameStringList(last.unavailableUserIds, cur.unavailableUserIds)) {
        rawIntervals[rawIntervals.length - 1] = AgreedSlot(
          start: last.start,
          end: cur.end,
          availableUserIds: last.availableUserIds,
          maybeUserIds: last.maybeUserIds,
          unavailableUserIds: last.unavailableUserIds,
        );
        continue;
      }
    }
    rawIntervals.add(cur);
  }

  rawIntervals.sort((a, b) {
    final unavailCmp = a.unavailableUserIds.length.compareTo(
      b.unavailableUserIds.length,
    );
    if (unavailCmp != 0) return unavailCmp;
    final availCmp = b.availableCount.compareTo(a.availableCount);
    if (availCmp != 0) return availCmp;
    final posCmp = b.positiveCount.compareTo(a.positiveCount);
    if (posCmp != 0) return posCmp;
    return a.start.compareTo(b.start);
  });
  return rawIntervals;
}

/// Menghitung jumlah anggota yang tersedia, mungkin, atau berhalangan pada rentang `[start, end)`.
({int available, int maybe, int unavailable}) evaluateScheduleConsensus(
  DateTime start,
  DateTime end,
  List<Availability> slots,
) {
  if (!end.isAfter(start) || slots.isEmpty) {
    return (available: 0, maybe: 0, unavailable: 0);
  }
  final byUser = <String, String>{};
  for (final s in slots) {
    if (!s.slotEnd.isAfter(s.slotStart)) continue;
    if (s.slotStart.isBefore(end) && s.slotEnd.isAfter(start)) {
      final key = s.userId.isNotEmpty ? s.userId : s.id;
      final prev = byUser[key];
      if (prev == null ||
          _availabilityRank(s.status) > _availabilityRank(prev)) {
        byUser[key] = s.status;
      }
    }
  }
  var available = 0;
  var maybe = 0;
  var unavailable = 0;
  for (final status in byUser.values) {
    switch (status) {
      case 'unavailable':
        unavailable++;
      case 'maybe':
        maybe++;
      default:
        available++;
    }
  }
  return (available: available, maybe: maybe, unavailable: unavailable);
}
