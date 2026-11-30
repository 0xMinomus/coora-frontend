<p align="center">
  <img src="web/og-image.png" alt="Coora Student Space" width="760" />
</p>

<h3 align="center">Coora Student Space: the workspace for student group projects, bringing tasks, schedules, Drive files, chat, and voice into one tab.</h3>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache_2.0-green.svg" alt="License: Apache-2.0" /></a>
  <img src="https://img.shields.io/badge/flutter-web_%2B_wasm-blue.svg" alt="Flutter Web + WASM" />
  <img src="https://img.shields.io/badge/dart-%5E3.14-0175C2.svg" alt="Dart ^3.14" />
  <a href="https://drive.google.com/file/d/1GSLH2XDq0W08hIcj3gD82PB-VDPrDKUG/view"><img src="https://img.shields.io/badge/registered_users-350%2B_live-0EA5E9.svg" alt="350+ Registered Users" /></a>
  <img src="https://img.shields.io/badge/tests-101_VM_%2B_34_Chrome-brightgreen.svg" alt="Tests: 101 VM + 34 Chrome" />
  <a href="#stack-2026-and-team-0xalpha"><img src="https://img.shields.io/badge/GDGoC_ITB-STACK_2026_Semifinalist-2563EB.svg" alt="GDGoC ITB STACK 2026 Semifinalist" /></a>
</p>

<p align="center">
  <a href="https://www.coora.tech"><strong>Live App</strong></a>
  ·
  <a href="https://drive.google.com/drive/folders/1fWxvbUeUnuXVsB0xnOVbVnyhI3I7-6T6">UI Screenshots</a>
  ·
  <a href="https://docs.google.com/spreadsheets/d/1uayOfMc37_R8AMjUISCHCv_kG3CkYfFlu0mCPVlzy2A/edit#gid=512864113">Public Backlog</a>
  ·
  <a href="https://github.com/0xMinomus/coora-backend">Backend API</a>
  ·
  <a href="https://github.com/0xMinomus/coora-knowledge">Knowledge Vault</a>
  ·
  <a href="https://github.com/0xMinomus/coora-frontend/releases">Releases</a>
</p>

---

## Table of contents

- [About](#about)
- [STACK 2026 and Team 0xAlpha](#stack-2026-and-team-0xalpha)
- [Screenshots](#screenshots)
- [Features](#features)
- [Validation and Testing](#validation-and-testing)
- [Tech stack](#tech-stack)
- [Getting started](#getting-started)
  - [Prerequisites](#prerequisites)
  - [Compile-time configuration](#compile-time-configuration)
  - [Run locally](#run-locally)
  - [Run tests](#run-tests)
  - [Production WASM build](#production-wasm-build)
  - [Known browser caveats](#known-browser-caveats)
- [Project structure](#project-structure)
- [Provenance and AI Disclosure](#provenance-and-ai-disclosure)
- [Code of Conduct](#code-of-conduct)
- [Security](#security)
- [License](#license)

## About

University coursework groups normally split across four disconnected apps: messaging threads, a calendar or availability poll, a task tracker, and Google Docs. **Coora Student Space** puts those daily workflows into a single browser workspace so every task keeps a clear owner, deadline, and blocker status alongside live files and group voice rooms. During our Semifinal public testing period, the live deployment at `https://www.coora.tech` reached **350+ registered users** (`382` registered accounts total / `373` active non-deleted accounts in our [30 Nov 2026 live database snapshot](https://drive.google.com/file/d/1GSLH2XDq0W08hIcj3gD82PB-VDPrDKUG/view)).

Coora runs across three coordinated repositories:

| Repository | Role | Runtime / Format |
|---|---|---|
| **coora-frontend** (this repo) | Web application UI, Web Push worker, and LiveKit/YouTube wrappers | Flutter Web compiled to WASM, served on Vercel at `https://www.coora.tech` |
| [coora-backend](https://github.com/0xMinomus/coora-backend) | REST API, WebSocket hub, LiveKit signer, and PostgreSQL migrations | Go 1.27 + Supabase PostgreSQL at `https://api.coora.tech` |
| [coora-knowledge](https://github.com/0xMinomus/coora-knowledge) | Shared PRD, TRD, roadmap, competition PDFs, and session logs | Markdown / Obsidian vault |

For team contributors: read [AGENTS.md](AGENTS.md) before making code changes, and do not modify or delete `AGENTS.md` without explicit approval from `@0xMinomus`.

## STACK 2026 and Team 0xAlpha

We built Coora for **STACK 2026** (Case 1: Smarter Campus and Learning), organized by **Google Developer Groups on Campus, Institut Teknologi Bandung (GDGoC ITB)**. We thank the GDGoC ITB committee and mentors for running the competition and shaping clear engineering milestones from the Preliminary round through Semifinal and Final Day.

| Member | GitHub | Role |
|---|---|---|
| I Komang Andika Putra | `@0xMinomus` | Leader / Product Manager |
| A.A. Anggra Krishna Dananjaya | `@NeffexRa` | UI/UX and Frontend |
| Art Darrell Ridel Rumagit | `@adrr-dev` | Backend and Database |
| Kadek Sabda Abilian | - | QA and UX |

### Scope boundary: Semifinal vs Final Day

To report progress accurately under competition guidelines:

- **Semifinal Core (Built and Live):** Google Sign-In (PKCE S256), Home dashboard, Web Push and chime notifications, multi-workspace Kanban board, real-time WebSocket chat with image/document attachments and voice notes, Calendar with group Availability intersection (`FR-19`), Keep-Alive Google Docs/Sheets/Slides embeds (`drive.file`), LiveKit voice rooms, and synchronized YouTube Music Jam.
- **Planned for Final Day (16 December 2026, Not Built Yet):**
  1. **AI audio-room summary and automatic task delegation:** participant consent controls, temporary LiveKit audio capture sent to server-side Gemini within a 60 min/user/day free cap, buffer deletion after processing, and bilingual ID/EN extraction with edit/undo.
  2. **Voice room camera and screen sharing:** optional camera toggle (off by default) and screen/window/tab sharing inside LiveKit rooms with zero video recording.
  3. **Expanded workspace tools:** Google Forms, Keep, and Colab connectors with external link fallback (type definitions sit behind a disabled flag for Final Day), plus a built-in workspace notepad and drawing canvas stored in PostgreSQL.

## Screenshots

Every core Semifinal workflow captured directly from the live Coora web application:

<p align="center">
  <img src="assets/landing/overview-en-light.webp" alt="Coora workspace overview (light mode)" width="900" />
</p>

| Cross-Workspace Home | Kanban Board |
|---|---|
| ![Cross-Workspace Home](docs/screenshots/03_Cross_Workspace_Home.png) | ![Kanban Board](assets/landing/board-en-light.webp) |

| Task Detail, Check-ins, and Problem Flags | Real-Time Group Chat and Media |
|---|---|
| ![Task Check-in and Problem Flags](docs/screenshots/06_Task_Checkin_Problem.png) | ![Real-Time Group Chat](docs/screenshots/10_Group_Chat.png) |

| Calendar Week View | Group Availability Intersection (FR-19) |
|---|---|
| ![Calendar Week View](assets/landing/calendar-en-light.webp) | ![Group Availability](docs/screenshots/16_Calendar_Availability.png) |

| Keep-Alive Google Docs Embed | Voice Room and YouTube Music Jam |
|---|---|
| ![Google Docs Embed](docs/screenshots/07_Google_Docs_Embed.png) | ![Voice Room and Music Jam](docs/screenshots/17_Voice_Room_YouTube_Music_Jam.png) |

| Paginated Member Management | Notifications and Web Push |
|---|---|
| ![Member Management](docs/screenshots/12_Workspace_Manage_Pagination.png) | ![Notifications](docs/screenshots/13_Notifications.png) |

<details>
<summary>Dark mode overview and full live gallery</summary>

<p align="center">
  <img src="assets/landing/overview-en-dark.webp" alt="Coora workspace overview (dark mode)" width="900" />
</p>

All `19` live and QA screenshots (including auth flow, settings, account deletion, and database snapshot proof) are archived in the public [Google Drive Screenshots Folder](https://drive.google.com/drive/folders/1fWxvbUeUnuXVsB0xnOVbVnyhI3I7-6T6).

</details>

## Features

- **Google Sign-In with PKCE S256, Legal Consent, and Interactive Demo Mode (`lib/core/pkce.dart`, `lib/core/session.dart`, `lib/core/demo_api.dart`, `lib/features/legal/`):** Password login is retired. Login gates both Google Sign-In and **Continue as Demo** behind mandatory Privacy Policy (`/privacy`) and Terms of Service (`/terms`) agreement, while Demo Mode runs 100% locally in the browser against pre-seeded workspace data with interactive tasks, chat, files, calendar, notifications, and simulated voice room state without backend or database calls. Refresh rotation, one-time WebSocket tickets (`/auth/ws-ticket`), and full stream teardown (`voice.leave()`, `realtime.closeAll()`, `unsubscribeWebPush()`) trigger automatically on logout or `401`.
- **Home, Command Search, and Notifications (`lib/features/home/`, `lib/features/notifications/`, `lib/shared/shell.dart`, `web/sw.js`):** Cross-workspace task/schedule feed, `Ctrl+K` live task search backed by synced workspace caches, OS Web Push via `/sw.js`, and cross-browser WAV PCM + Web Audio chimes.
- **Kanban Tasks and Check-ins (`lib/features/workspace/`):** Structured cards with owner picker prioritizing the signed-in member as `(You)`, progress sliders, `Problem` blocker flags, and instant switching when creating unassigned tasks.
- **Workspace Chat (`lib/features/chat/`):** Real-time WebSocket messaging, `@all` and member mentions, normalized image/JPEG/document multipart uploads, and playable voice notes.
- **Calendar and Availability `FR-19` (`lib/features/calendar/`):** Week and Month schedule views, timezone labels (`WIB`/`WITA`/`WIT`), group Availability slots (`GET/POST/DELETE /workspaces/:id/availabilities`), automatic overlap recommendations, and pinned action footers for mobile viewports (`390x620`).
- **Keep-Alive Google Workspace Embeds (`lib/features/files/`):** Docs, Sheets, and Slides inside persistent `Stack` + `Offstage` DOM iframes keyed by `(fileId, previewMode)` so switching workspace tabs keeps document sessions alive. Enforces strict URL/ID validation (`validateGoogleFileRefInput` for HTTPS `docs.google.com`/`drive.google.com` hosts) and disables iframe pointer interception whenever modals or menus open.
- **Voice Room and YouTube Music Jam (`lib/features/voice/`, `web/vendor/`):** LiveKit JS SDK room with background keep-alive (`disconnectOnPageLeave: false`, `dtx: false`, Web Lock mic watchdog) paired with a room-synced YouTube player (`jam.state` + `jam.sync`).
- **Bilingual UI and Dual Themes:** Instant Indonesian/English copy switching (`tr(...)`), Light/Dark theme modes, responsive mobile drawer, and tabular typography using `Instrument Sans`.

## Validation and Testing

Every test number below was observed directly on this repository and linked logs:

- **Static analysis:** `flutter analyze` passes with `No issues found!`.
- **Automated tests:** `19` test suites pass cleanly: `101` Dart VM unit/widget tests (`flutter test -r compact`) plus `34` headless Chrome browser tests covering `P0` and `P1` regressions (`test/p0_*.dart`, `test/p1_*.dart`) and Privacy Policy, Terms of Service, consent gating, and Demo Mode (`test/legal_and_demo_mode_test.dart`).
- **Scripted Two-User QA (26 Nov 2026):** `10/10` end-to-end cases passed across macOS, Linux, and Windows on Safari and Chrome, logged in the [QA Log Sheet](https://docs.google.com/spreadsheets/d/1y-TBDJ3jktmKYRJ3drRd7oOPcBsDioP-0gcoWA2aeSQ/edit). This verifies functional flow rather than external usability.
- **Exploratory Public Usability Test (27-29 Nov 2026):** `200` valid self-reported responses across **350+ registered users** (`382` registered accounts / `373` active in our [30 Nov 2026 live database snapshot](https://drive.google.com/file/d/1GSLH2XDq0W08hIcj3gD82PB-VDPrDKUG/view) across `152` dummy workspaces) scored overall ease `4.41/5` and Kanban clarity `95%`. Because participants were self-selected and offered an optional Google AI Pro invite, these figures are exploratory rather than causal proof of time saved.
- **Semifinal Triage Resolution:** All `17` `Semifinal Freeze (29-30 Nov)` backlog items (`6 P0`, `11 P1`) are closed (`14 Fixed`, `3 Improved`) in the public [Improvement_Backlog](https://docs.google.com/spreadsheets/d/1uayOfMc37_R8AMjUISCHCv_kG3CkYfFlu0mCPVlzy2A/edit#gid=512864113). One honest caveat remains on `DRV-03`: client validation blocks invalid/spoofed Google links, whereas live HTTP 404 probing of well-formed forged Drive IDs requires a server-side check in `coora-backend`.

## Tech stack

| Layer | Technology |
|---|---|
| UI Framework | Flutter Web (CanvasKit / WASM, `flutter build web --wasm`) |
| Language | Dart (`^3.14.0`) |
| Routing and State | `go_router`, `AppScope` / `ValueNotifier` caches (`lib/core/page_cache.dart`) |
| Voice and Media | LiveKit Client UMD JS SDK (`web/vendor/livekit-client.umd.js`), YouTube IFrame API (`web/vendor/coora_music.js`), Service Worker Web Push (`web/sw.js`) |
| Typography | Bundled `Instrument Sans` (`assets/fonts/`, SIL OFL 1.1) |
| Hosting | Vercel static WASM deployment (`web/vercel.json`) at `https://www.coora.tech` |

## Getting started

### Prerequisites

- Flutter SDK with Web and WebAssembly (`--wasm`) support enabled
- Dart SDK `^3.14.0`
- Google Chrome / Chromium (only needed for `--platform chrome` browser tests or `flutter run -d chrome`)

### Compile-time configuration

No secrets or private API keys are embedded in this repository. Supported `--dart-define` flags:

| Flag | Default | Purpose |
|---|---|---|
| `COORA_API` | Production API (`https://api.coora.tech`) | Overrides the Go backend base URL (`String.fromEnvironment('COORA_API')` in `lib/core/api.dart`) |
| `COORA_DEMO` | `false` | Enables offline browser `DemoApi` without hitting the backend. Never enabled in production builds |

### Run locally

```sh
flutter pub get
flutter run -d chrome
```

To point a local frontend session at a local Go backend (`http://localhost:8080`):

```sh
flutter run -d chrome --dart-define=COORA_API=http://localhost:8080
```

### Run tests

Run static analysis and the `101` VM unit/widget tests:

```sh
flutter analyze
flutter test -r compact
```

Run the `34` Chrome browser tests (`P0`, `P1`, and Legal/Demo Mode suites):

```sh
flutter test --platform chrome -r compact \
  test/p0_input_and_copy_test.dart \
  test/p0_calendar_layout_test.dart \
  test/p0_files_drive_test.dart \
  test/p0_task_creation_test.dart \
  test/p1_shell_search_and_drawer_test.dart \
  test/p1_calendar_fixes_test.dart \
  test/p1_files_validation_and_modal_test.dart \
  test/p1_task_owner_and_chat_jpg_test.dart \
  test/legal_and_demo_mode_test.dart
```

### Production WASM build

Exact flags used for the production deployment on `https://www.coora.tech`:

```sh
flutter build web --release --wasm --no-web-resources-cdn --tree-shake-icons --pwa-strategy=none
```

### Known browser caveats

- Interactive Google Docs/Sheets/Slides `/edit` mode inside an `<iframe>` depends on the user's active Google session cookie. Browsers with strict third-party cookie blocking (such as Safari) can switch to **Read only** (`preview_url`) or use **Open in Google**.
- Browser autoplay policies pause notification chimes and YouTube Music Jam audio until the user clicks or taps inside the page. Settings provides a **Test sound** control and Voice Room provides direct audio toggles.
- `web/vercel.json` sends `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: credentialless` only when `coora_auth` is absent so landing-page WASM loads fast while authenticated Google OAuth popups and Drive embeds remain unblocked.

## Project structure

```text
coora-frontend/
├── assets/
│   ├── fonts/               # Instrument Sans weights + OFL.txt
│   └── landing/             # 12 WebP screenshots (EN/ID, light/dark)
├── docs/
│   └── screenshots/         # Core feature PNG captures from live QA
├── lib/
│   ├── app/                 # go_router routes, AppScope, theme tokens
│   ├── core/                # API client, models, PKCE, page cache, Web Push, web media helpers
│   ├── features/
│   │   ├── auth/            # Google Sign-In + profile onboarding
│   │   ├── calendar/        # Week/Month schedule + Availability FR-19
│   │   ├── chat/            # Real-time WebSocket chat, uploads, voice notes
│   │   ├── files/           # Keep-alive Google Workspace iframe embed + URL validator
│   │   ├── home/            # Cross-workspace overview
│   │   ├── landing/         # Public guest landing page + ScrollReveal
│   │   ├── legal/           # Privacy Policy (/privacy) and Terms of Service (/terms) pages
│   │   ├── notifications/   # Notification center
│   │   ├── settings/        # Language, theme, and account deletion
│   │   ├── voice/           # LiveKit voice room + YouTube Music Jam panel
│   │   └── workspace/       # Workspace overview, Kanban board, task detail panel, members
│   └── shared/              # Responsive shell, Ctrl+K search modal, UI primitives, URL guard
├── references/              # Read-only competition PDFs verified by SHA256SUMS
├── test/                    # 19 Flutter VM and Chrome browser test suites
├── web/                     # index.html, sw.js, vercel.json, og-image.png, vendor JS wrappers
├── CODE_OF_CONDUCT.md
├── LICENSE                  # Apache License 2.0
├── NOTICE
└── SECURITY.md
```

## Provenance and AI Disclosure

- **Bootstrap (19 Nov 2026):** Repository layout and instruction files (`AGENTS.md`, reference manifest) were scaffolded with assistance from OpenAI Codex under direction of `@0xMinomus` (initial baseline `a974717`).
- **v0.4 Core Integration (23-26 Nov 2026):** Application code in `lib/`, JS wrappers in `web/vendor/`, Web Push service worker in `web/sw.js`, and tests in `test/` were built by A.A. Anggra Krishna Dananjaya (`@NeffexRa`) with AI coding assistance (Google Gemini and Claude) under direct team review (`dcf3111` onward).
- **Semifinal Performance, QA, Triage, and Legal/Demo Polish (27-30 Nov 2026):** Workspace member pagination (`eb7fa0f`), `api.coora.tech` cutover (`cd8d561`), Android FPS and lazy sliver tuning (`50ad5b4`, PR #7), Kanban progress caching and desktop scroll smoothing (`f4ff552`, PR #8), landing `ScrollReveal` (`09f3adf`, PR #9), `6 P0` fixes (`f1d559e`), `9 P1` fixes (`d2fd19e`), and public Privacy Policy (`/privacy`), Terms of Service (`/terms`), mandatory login consent checkbox, and full frontend interactive Demo Mode were verified using `flutter analyze`, `101` VM tests, `34` Chrome browser tests across `19` suites, WASM builds, and live production checks.
- **Reference Checksums:** `references/0xAlpha_Abstract.pdf` and `references/Handbook STACK 2026.pdf` are read-only snapshots matching `coora-knowledge`, verified via `references/SHA256SUMS`.

## Code of Conduct

This repository follows our [Code of Conduct](CODE_OF_CONDUCT.md).

## Security

See [SECURITY.md](SECURITY.md) for client security boundaries and private vulnerability reporting via GitHub Security Advisories.

## License

Licensed under the Apache License, Version 2.0 (see [LICENSE](LICENSE) and [NOTICE](NOTICE)). Built with appreciation for GDGoC ITB STACK 2026.
