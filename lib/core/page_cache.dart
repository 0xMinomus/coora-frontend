import 'dart:math' as math;

import 'models.dart';

/// Data terakhir tiap halaman agar pindah menu tidak berkedip memuat.
/// Dikosongkan saat sesi berakhir supaya tidak terbawa ke akun lain.
final pageCache = <String, Object?>{};

/// Menghapus snapshot halaman yang dipengaruhi perubahan pada workspace [workspaceId].
void invalidateWorkspaceCache(
  String workspaceId, {
  bool includeFrame = false,
}) {
  pageCache.remove('overview-v2-$workspaceId');
  pageCache.remove('board-$workspaceId');
  pageCache.remove('progress-$workspaceId');
  pageCache.remove('my-calendar-v2');
  if (includeFrame) pageCache.remove('frame-$workspaceId');
}

/// Menghapus snapshot kalender lintas workspace.
void invalidateCalendarCache() {
  pageCache.remove('my-calendar-v2');
}

/// Cache progres check-in terbaru per tugas di satu workspace.
Map<String, int?> workspaceProgressCache(String workspaceId) {
  final existing = pageCache['progress-$workspaceId'];
  if (existing is Map<String, int?>) return existing;
  final created = <String, int?>{};
  pageCache['progress-$workspaceId'] = created;
  return created;
}

/// Memuat progres terbaru per tugas memakai cache bersama dan batas konkurensi
/// agar perpindahan Board <-> Overview tidak menembak N+1 request berulang.
Future<Map<String, int?>> fetchTaskProgressBatch({
  required String workspaceId,
  required List<Task> tasks,
  required Future<List<Checkin>> Function(String workspaceId, String taskId)
  fetchCheckins,
  int maxConcurrent = 4,
}) async {
  final cache = workspaceProgressCache(workspaceId);
  final result = <String, int?>{};
  final pending = <Task>[];
  for (final t in tasks) {
    if (t.status == TaskStatus.completed) {
      cache[t.id] = 100;
      result[t.id] = 100;
    } else if (cache.containsKey(t.id)) {
      result[t.id] = cache[t.id];
    } else {
      pending.add(t);
    }
  }
  if (pending.isEmpty) return result;

  var cursor = 0;
  final workers = math.min(math.max(1, maxConcurrent), pending.length);
  await Future.wait(
    List.generate(workers, (_) async {
      while (cursor < pending.length) {
        final t = pending[cursor++];
        try {
          final list = await fetchCheckins(workspaceId, t.id);
          final int? value;
          if (list.isEmpty) {
            value = null;
          } else {
            final latest = list.reduce(
              (a, b) => a.createdAt.isAfter(b.createdAt) ? a : b,
            );
            value = latest.progress;
          }
          cache[t.id] = value;
          result[t.id] = value;
        } catch (_) {
          if (cache.containsKey(t.id)) {
            result[t.id] = cache[t.id];
          }
        }
      }
    }),
  );
  return result;
}
