---
title: "Coora UI is being raised in quality while keeping its menu, cobalt, and font"
author: Anggra
date: 2026-11-23
branch: feat/perf-ui-polish-20261123
cost: { minutes: 21, tokens: 152054 }
id: l-be7702dc
scope: repo
status: active
src: agent
touches:
  - lib/app/theme.dart
  - lib/features/auth/login_page.dart
  - lib/features/calendar/calendar_page.dart
  - lib/features/home/home_page.dart
  - lib/features/notifications/notifications_page.dart
  - lib/features/settings/account_page.dart
  - lib/features/workspace/board_page.dart
  - lib/features/workspace/overview_page.dart
  - lib/features/workspace/workspace_frame.dart
  - lib/main.dart
---

## Decided
Anggra chose to raise the UI's class while keeping the menu structure, cobalt accent, Instrument Sans, and light mode. Layout, hierarchy, cards, and detail inside each screen may change. Work starts with the core flow: Home, workspace overview, task board, and task detail. Each screen gets one clear focus: the task to do first, who holds what, compact board cards, and one-click status.

## Tried and ruled out
Polish only was dropped because the earlier feedback was that the UI still looked too simple. A full visual redesign was dropped because it would leave the agreed FigCraft identity and needs team agreement.

## Watch out
Numbers on these screens must come from real task data, with no invented metrics. Calendar, chat, login, files, and settings have not had this pass yet. After this rework the local mobile Performance score on the login page read 89, down from 96, and the cause has not been investigated.

In the code: shared section cards and list rows are in lib/shared/blocks.dart.
