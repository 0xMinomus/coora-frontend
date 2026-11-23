---
title: Coora user testing uses username and password through the existing backend login
author: Anggra
date: 2026-11-23
branch: feat/core-flow-20261123
cost: { minutes: 28, tokens: 234018 }
id: l-5a169467
scope: repo
status: active
src: agent
touches:
  - lib/core/models_collab.dart
  - lib/core/api.dart
  - lib/core/session.dart
  - lib/core/models.dart
  - lib/core/demo_api.dart
  - lib/core/realtime.dart
  - lib/features/auth/auth_form.dart
  - lib/features/auth/login_page.dart
  - lib/features/auth/join_pending_page.dart
  - lib/features/auth/invite_page.dart
---

## Decided
For the Vercel user test, Coora signs in with a username and password instead of Google. The app uses the backend's existing register and login endpoints and maps each username to an address on the reserved `.invalid` domain, so no Go change is needed.

## Tried and ruled out
- Username only: anyone typing a name could take over that account and its group data.
- Google login for the test: Anggra asked to replace it for now.

## Watch out
- The live backend rejects this login until `ALLOW_PASSWORD_AUTH=true` is set on the VM, and the Vercel domain must be added to `CORS_ALLOWED_ORIGINS`.
- There is no password reset yet, so a tester who forgets a password needs a new account.
- Google Drive features still need each user to connect a Google account separately.

In the code:
- `coora-workspace/coora-frontend/lib/core/session.dart`: `emailFor`, `signIn`, `signUp`.
- `coora-workspace/coora-frontend/lib/features/auth/auth_form.dart`: username rules and error messages.
