---
title: Coora web serves its engine and fallback font locally so mobile load stays fast
author: Anggra
date: 2026-11-23
branch: feat/perf-ui-polish-20261123
cost: { minutes: 100, tokens: 1568524 }
id: l-d7714e67
scope: repo
status: active
src: agent
touches:
  - assets/fonts/InstrumentSans-Medium.ttf
  - assets/fonts/InstrumentSans-Regular.ttf
  - lib/app/theme.dart
  - lib/core/api.dart
  - lib/core/demo_api.dart
  - lib/core/models.dart
  - lib/features/auth/auth_form.dart
  - lib/features/auth/login_page.dart
  - lib/features/calendar/calendar_page.dart
  - lib/features/chat/chat_page.dart
---

## Decided
Coora web loads its rendering engine from our own host, and registers a Roboto family that points at Instrument Sans. Without these the browser downloads the engine twice (local preload plus Google CDN) and fetches Roboto from Google on every first load. Together with splitting boot work, mobile Lighthouse went from 85 to 96 on the login page.

## Tried and ruled out
Trusting a single Lighthouse score after a small change: scores fell from 96 to about 65 with no boot-related code change. The Lighthouse CPU benchmark had dropped from about 3600 to 230-680, so those runs say nothing about the code.

## Watch out
Always compare environment.benchmarkIndex before reading a score drop as a regression. A hidden browser pane suspends animation frames, so Flutter dialogs do not appear there and UI checks give false failures.

In the code: web/flutter_bootstrap.js sets config.canvasKitBaseUrl to canvaskit/; pubspec.yaml declares family Roboto; lib/main.dart delays ensureSemantics by 600 ms after the first frame.
