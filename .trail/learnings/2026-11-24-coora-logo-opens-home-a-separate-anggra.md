---
title: "Coora logo opens Home, a separate button hides the sidebar, and the calendar keeps one anchor date"
author: Anggra
date: 2026-11-24
branch: feat/revisi-andika-20261124
cost: { minutes: 69, tokens: 959593 }
id: l-bd90fe77
scope: repo
status: active
src: agent
touches:
  - lib/app/theme.dart
  - lib/features/auth/login_page.dart
  - lib/features/calendar/calendar_page.dart
  - lib/features/chat/chat_page.dart
  - lib/features/home/home_page.dart
  - lib/features/notifications/notifications_page.dart
  - lib/features/settings/account_page.dart
  - lib/features/workspace/board_page.dart
  - lib/features/workspace/overview_page.dart
  - lib/features/workspace/task_panel.dart
---

## Decided
The Coora logo always opens Home. Hiding the sidebar uses its own button next to the logo, and a hidden sidebar becomes an icon rail on wide screens. Andika's revision list asked for both a logo that hides the sidebar and a logo that opens Home; Home won because it is the common web convention.

The calendar keeps one anchor date. Week and month views are both derived from it, so switching views never moves the period.

## Tried and ruled out
Deriving the week from the first day of the month when switching from Month to Week: it jumped from 23-29 November to 26 October-1 November.

## Watch out
A selected tab must not get a light hover layer, or its white text disappears while the pointer is still on it.

In the code: Prefs in lib/shared/ui.dart stores sidebar width, hidden state, and reduced motion; calendar _anchor in lib/features/calendar/calendar_page.dart.
