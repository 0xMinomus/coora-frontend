/// Data terakhir tiap halaman agar pindah menu tidak berkedip memuat.
/// Dikosongkan saat sesi berakhir supaya tidak terbawa ke akun lain.
final pageCache = <String, Object?>{};
