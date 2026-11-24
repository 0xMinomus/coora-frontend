# Coora — Frontend Flutter/Dart

Tim 0xAlpha · STACK 2026 · Semifinal · Penanggung jawab: Anggra.
Aplikasi web **Flutter/Dart** untuk Coora Student Space (`pubspec.yaml`, Dart SDK `^3.14.0`).

Baca `AGENTS.md` sebelum pekerjaan apa pun.
Clone `coora-knowledge` di sebelah repo ini, lalu baca `PRD.md`, `TRD.md`,
`Coora - Memori Proyek.md` dan `Coora - Roadmap Semifinal dan Final.md`.
Vault: https://github.com/0xMinomus/coora-knowledge

Sangat boleh membuat catatan Markdown baru di vault mengikuti protokol memori.
Gunakan branch/worktree knowledge per sesi dan catatan unik per area.
`AGENTS.md` tidak boleh diedit/dihapus tanpa izin eksplisit Andika.

## Struktur Kode

- `lib/app/` — router (`go_router`), scope state, dan tema aplikasi (`InstrumentSans`).
- `lib/core/` — kontrak API (`CooraApi`, `HttpApi`, `DemoApi`), model data, cache, sesi, dan klien realtime.
- `lib/features/` — layar dan alur fitur (`auth`, `home`, `workspace`, `chat`, `files`, `calendar`, `voice` dengan `livekit_client`, `notifications`, `settings`).
- `lib/shared/` — komponen UI bersama.
- `test/` — unit/widget test Flutter.

## Menjalankan & Build

Pastikan Flutter SDK (dengan dukungan web dan Dart `^3.14.0`) sudah terpasang:

```sh
flutter pub get
flutter run -d chrome
flutter test
flutter build web
```

Endpoint API default dikonfigurasi melalui `String.fromEnvironment('COORA_API')` pada `lib/core/api.dart` (dapat ditimpa dengan `--dart-define=COORA_API=<url>`).

## PDF acuan

`references/0xAlpha_Abstract.pdf` dan `references/Handbook STACK 2026.pdf`
adalah snapshot read-only yang sama dengan vault; lihat `references/SHA256SUMS`.

## Provenance

Repo/instruksi awal disiapkan dengan bantuan Codex atas instruksi Andika pada 19 November 2026.
Material bantuan AI selanjutnya dicatat untuk deklarasi kompetisi.
Sebelum Final Day catat SHA awal; setelah build catat SHA akhir, perubahan dan kontribusi.
