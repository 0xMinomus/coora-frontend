---
title: Coora frontend builds the core flow first and keeps the final design structure while polishing it
author: Anggra
date: 2026-11-23
branch: feat/core-flow-20261123
cost: { minutes: 6, tokens: 49198 }
id: l-e98b2c76
scope: repo
status: active
src: agent
touches:
  - lib/core/demo_api.dart
  - lib/features/workspace/dialogs.dart
  - lib/features/workspace/task_panel.dart
---

## Decided
Anggra (23 Nov 2026) chose to build the Coora frontend core flow first and connect it to the live API: login, invitations, home, workspace overview, task board and task detail. Chat, calendar, files, voice and settings follow. The final design keeps its structure and sidebar; antislop and taste only polish hierarchy, contrast, states, focus, motion and mobile layout.

## Tried and ruled out
- All screens on mock data first: quick to show, but it would not prove the product works.
- All semifinal features wired to the API at once: too risky with 7 days left.
- Free visual redesign: it would drift from the design already reviewed with Andika.

## Watch out
- Features not built yet stay visible in the sidebar labelled "Segera", so the agreed navigation stays intact without dead links.
- The taste skill's gate scripts target HTML sites and do not apply to Flutter; use its principles and the antislop Delivery Gate.
- Demo mode is only for local checks and must stay visibly labelled as simulated data.

In the code:
- `coora-workspace/coora-frontend/lib/shared/shell.dart`: sidebar and "Segera" items.
- `coora-workspace/coora-frontend/lib/core/demo_api.dart`: simulated backend, enabled with `--dart-define=COORA_DEMO=true`.
- Flutter 3.50.1 at `D:\dev\flutter`; branch `feat/core-flow-20261123`.
