---
title: Check Coora score drops against an older build before blaming code; matching the loading shell did not help
author: Anggra
date: 2026-11-24
branch: feat/revisi-andika-20261124
cost: { minutes: 18, tokens: 74712 }
id: l-47206d94
scope: repo
status: active
src: agent
touches:
  - lib/app/theme.dart
  - lib/core/demo_api.dart
  - lib/features/auth/login_page.dart
  - lib/features/calendar/calendar_page.dart
  - lib/features/chat/chat_page.dart
  - lib/features/files/files_page.dart
  - lib/features/home/home_page.dart
  - lib/features/notifications/notifications_page.dart
  - lib/features/settings/account_page.dart
  - lib/features/settings/workspace_settings_page.dart
---

## Decided
A drop in Coora's live mobile Lighthouse score is checked against an older build first, on the same machine and alternating runs, before any code is blamed. On 24 November the live score fell from 91-92 to 82-89 after the revision deploy, while the old and new builds both scored 91-98 locally. The live drop came from slower engine downloads from Vercel (skwasm.wasm took 1.8-7.6 s instead of 0.4 s), not from the code.

## Tried and ruled out
Making the HTML loading shell match the Flutter login pixel for pixel (same font, field heights, eye icon, footer text) to lower Speed Index. Speed Index got worse, 4.9 s against 3.8 s, with both font-display swap and optional, so the change was reverted.

## Watch out
Mobile Performance sits right around 90 because the Flutter engine is large, so network noise alone can push it below 90. When testing a raw web/index.html outside a Flutter build, replace $FLUTTER_BASE_HREF first, or the app fails with an opaque wasm exception. The PageSpeed API refuses calls without an API key (HTTP 429).

In the code: compare by building the old commit in a separate worktree and serving both builds with brotli and COOP/COEP headers on two ports.
