# Coora — Frontend Flutter/Dart

Tim 0xAlpha · STACK 2026 · Semifinal · Penanggung jawab: Anggra (`@NeffexRa`).
Aplikasi web **Flutter/Dart** untuk Coora Student Space (`pubspec.yaml`, Dart SDK `^3.14.0`) yang live di https://www.coora.tech/.

Baca `AGENTS.md` sebelum pekerjaan apa pun.
Clone `coora-knowledge` di sebelah repo ini, lalu baca `PRD.md`, `TRD.md`,
`Coora - Memori Proyek.md` dan `Coora - Roadmap Semifinal dan Final.md`.
Vault: https://github.com/0xMinomus/coora-knowledge

`AGENTS.md` tidak boleh diedit/dihapus tanpa izin eksplisit Andika (`@0xMinomus`).

## Fitur & Arsitektur Utama (v0.4)

- **Auth & Sesi (`lib/core/session.dart`, `lib/core/pkce.dart`):** Google Sign-In PKCE S256, manajemen token refresh otomatis, one-time WebSocket ticket (`/auth/ws-ticket`), penutupan seluruh stream/voice pada logout/401 (`_onSessionChanged`: `voice.leave()`, `realtime.closeAll()`, `unsubscribeWebPush()`).
- **Beranda & Notifikasi (`lib/features/home/`, `lib/features/notifications/`, `web/sw.js`):** Ringkasan tugas/jadwal lintas workspace, mention chat, Web Push OS via `/sw.js`, dan notifikasi suara lintas browser (WAV PCM + Web Audio fallback).
- **Workspace, Kanban, Chat & Attachments (`lib/features/workspace/`, `lib/features/chat/`):** Papan tugas dengan progress/masalah (`Problem`), chat realtime WebSocket, mention `@all`/anggota, unggah gambar/dokumen multipart, dan voice note.
- **Kalender & Ketersediaan Rapat `FR-19` (`lib/features/calendar/`):** Tampilan Minggu, Bulan, dan **Ketersediaan** (`GET/POST/DELETE /workspaces/:id/availabilities`), perhitungan otomatis irisan **Rekomendasi waktu sepakat**, serta validasi bentrok ketersediaan saat membuat/mengubah jadwal.
- **Google Workspace Embed Keep-Alive (`lib/features/files/`):** Pratinjau Docs, Sheets, dan Slides (tipe tautan Keep dan Forms disiapkan di kode di balik flag nonaktif untuk tahap Final Day) dengan validasi allowlist domain `https://docs.google.com` & `https://drive.google.com`, plus `Stack` + `Offstage` keep-alive DOM `<iframe>` per `(fileId + previewMode)` dan per workspace agar pindah tab/file tidak mereset sesi dokumen.
- **Voice Room & YouTube Jam (`lib/features/voice/`, `web/vendor/`):** Voice chat LiveKit JS SDK dengan background keep-alive (`disconnectOnPageLeave: false`, `dtx: false`, Web Lock + watchdog pemulihan mic saat pindah tab/minimize) dan pemutar YouTube Music Jam tersinkronisasi (`jam.state` + heartbeat `jam.sync`).

## Struktur Kode

- `lib/app/` — router (`go_router`), scope state (`AppScope`), dan tema (`InstrumentSans`, mode terang/gelap, bilingual ID/EN).
- `lib/core/` — kontrak API (`CooraApi`, `HttpApi`, `DemoApi`), model data, PKCE, audio chime, cache, sesi, Web Push, dan klien realtime.
- `lib/features/` — layar dan alur fitur (`auth`, `home`, `workspace`, `chat`, `files`, `calendar`, `voice`, `notifications`, `settings`).
- `lib/shared/` — shell navigasi responsif, komponen UI bersama, dan utilitas keamanan URL (`isAllowedExternalUrl`).
- `web/` — aset web statis, `vercel.json` (COOP/COEP hanya pada rute tamu landing page dan dilepas untuk sesi terautentikasi agar OAuth/embed berjalan, dengan `frame-ancestors 'none'`), `sw.js`, dan skrip `vendor/` (`livekit-client.umd.js`, `coora_voice.js`, `coora_music.js`).
- `test/` — unit dan widget test Flutter (`flutter test`).

## Prasyarat, Menjalankan, Uji & Build

Pastikan Flutter SDK (mendukung Web + WASM, Dart `^3.14.0`) sudah terpasang:

```sh
flutter pub get
flutter analyze
flutter test -r compact
flutter run -d chrome
```

Build produksi Web + WASM yang dipakai untuk deploy https://www.coora.tech/:

```sh
flutter build web --release --wasm --no-web-resources-cdn --tree-shake-icons --pwa-strategy=none
```

### Konfigurasi Publik & Demo Mode

- `COORA_API` (`String.fromEnvironment('COORA_API')` pada `lib/core/api.dart`): override URL backend API saat run/build (`--dart-define=COORA_API=<url>`). Default mengarah ke backend produksi Coora; tidak ada secret/API key tertanam di client.
- `COORA_DEMO` (`--dart-define=COORA_DEMO=true`): mengaktifkan `DemoApi` offline di browser untuk demonstrasi UI tanpa backend. Build produksi **tidak** menyalakan `COORA_DEMO`.

### Lingkungan Didukung & Batasan Diketahui

- **Browser didukung:** Chrome/Chromium desktop terbaru, Safari macOS terbaru, dan browser mobile modern.
- **Batasan diketahui:**
  - Editor Google Docs/Sheets/Slides mode `/edit` dalam `<iframe>` bergantung pada cookie sesi Google di browser; browser dengan pemblokiran cookie pihak ketiga ketat (misalnya Safari) dapat memakai toggle **Baca saja** (`preview_url`) atau tombol **Buka di Google**.
  - Kebijakan autoplay browser menahan pemutaran audio (suara notifikasi & YouTube Jam) hingga pengguna melakukan klik/ketuk pertama pada tab; tersedia tombol **Tes suara** di Pengaturan dan tombol kontrol audio di Voice room.

## PDF acuan

`references/0xAlpha_Abstract.pdf` dan `references/Handbook STACK 2026.pdf`
adalah snapshot read-only yang sama dengan vault; lihat `references/SHA256SUMS`.

## Provenance & AI Disclosure

- **Bootstrap awal (19 November 2026):** Struktur repositori awal dan dokumen instruksi disiapkan dengan bantuan Codex atas instruksi Andika (`@0xMinomus`) — SHA awal repo: `a974717`.
- **Integrasi & pengembangan frontend v0.4 (23–26 November 2026):** Seluruh kode aplikasi Flutter/Dart (`lib/`), skrip web (`web/vendor/`), service worker Push (`web/sw.js`), dan test (`test/`) dikembangkan oleh Anggra (`@NeffexRa`) dengan bantuan asisten coding AI (**Claude Opus 5.5 / Antigravity**) di bawah ulasan langsung tim untuk integrasi backend v0.4 (`dcf3111` -> rilis live `coora.tech`: PKCE Google OAuth, one-time tickets, attachment & voice note chat, Calendar Availability `FR-19`, keep-alive `<iframe>` Docs/Sheets/Slides, background voice mic keep-alive, dan sinkronisasi YouTube Music Jam).
- **Optimasi performa & UX Semifinal (27–29 November 2026):** Paginasi anggota workspace (`eb7fa0f`), cutover API ke `https://api.coora.tech` (`cd8d561`), optimasi FPS Android & lazy slivers (`50ad5b4`, PR #7), smooth desktop scroll & cache progres Kanban (`f4ff552`, PR #8), serta animasi `ScrollReveal` landing page (`09f3adf`, PR #9).
- **Verifikasi manusia & otomatis:** Perubahan pada rilis ini diverifikasi lewat `flutter analyze`, 10 suite `flutter test` (`test/*.dart`, 101 test), kompilasi `flutter build web --release --wasm`, serta pengujian live di https://www.coora.tech/.
- **Catatan SHA kompetisi:** Baseline awal `a974717`, baseline main sebelum sinkronisasi v0.4 `dcf3111`, dan snapshot optimasi Semifinal `09f3adf`; commit sinkronisasi akhir tercatat langsung pada riwayat `origin/main` setelah push ini.
