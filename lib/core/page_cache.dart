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
  pageCache.remove('my-calendar-v2');
  if (includeFrame) pageCache.remove('frame-$workspaceId');
}

/// Menghapus snapshot kalender lintas workspace.
void invalidateCalendarCache() {
  pageCache.remove('my-calendar-v2');
}
