---
title: Coora runs as a static browser-only test site on Vercel until the backend VM is opened
author: Anggra
date: 2026-11-23
branch: feat/core-flow-20261123
cost: { minutes: 23, tokens: 109610 }
id: l-5a18ff22
scope: repo
status: active
src: agent
touches:
  - lib/core/demo_api.dart
  - lib/core/session.dart
  - lib/shared/shell.dart
  - lib/features/files/files_page.dart
  - lib/features/home/home_page.dart
  - lib/features/settings/account_page.dart
  - lib/features/auth/auth_form.dart
---

## Decided
Until the backend VM is opened for this site, Coora on Vercel runs as a static test build. Each tester's account and changes stay in their own browser, and the site makes no backend calls. Vercel deploys use a clean copy of the build outside the repo, as Anggra approved.

## Tried and ruled out
- Waiting for the VM change before user testing: Anggra chose to test the static site first.
- Deploying from inside the repo, including after a commit under Anggra's name: Vercel still blocked it because the commit author has no access to the team.

## Watch out
- Testers cannot see each other's data, so real collaboration, realtime chat and voice cannot be validated on this build.
- Never copy `.env.local` from the linked build folder into a deployment.
- When the VM is ready, rebuild without `COORA_DEMO` before deploying.

In the code:
- `coora-workspace/coora-frontend/lib/core/demo_api.dart`: browser-stored static backend.
- Build flag: `--dart-define=COORA_DEMO=true`; Vercel project `coora-workspace`.
