---
title: "Coora's API moves to api.coora.tech: the frontend switch waits until the backend's HTTPS health check passes, then ships together with the backend redirect cha…"
author: Anggra
date: 2026-11-28
branch: main
cost: { minutes: 6, tokens: 287137 }
id: l-1d96b4c3
scope: repo
status: active
src: agent
touches:
  - lib/features/settings/workspace_settings_page.dart
  - lib/core/api.dart
  - lib/core/realtime.dart
  - test/auth_integration_test.dart
---

## Decided
- 28 Nov 2026 (handoff from Art): the backend moves from the sslip.io host to api.coora.tech. The DNS A record api -> 20.205.4.142 is already added in Vercel. The frontend switch is prepared on a local branch, not pushed or deployed.
- Deploy the frontend switch only after api.coora.tech/api/v1/health returns 200 over HTTPS. Then deploy it at the same time as the backend's GOOGLE_REDIRECT_URL change, because the OAuth PKCE cookie is bound to the domain.

## Watch out
- Vercel's default wildcard ALIAS for coora.tech stays in place. The specific api record takes precedence over it. Do not add api.coora.tech as a domain on any Vercel project.
- CAA on coora.tech allows letsencrypt.org, so Caddy on the VM can issue the certificate.
- Keep the old sslip.io endpoint and its Google redirect URI until the cutover is verified (Google login, WebSocket, connecting Google Drive).
- To undo the DNS record: vercel dns rm rec_5566a751eea61e70274430d6.

In the code: lib/core/api.dart apiBase default (the WebSocket URL is derived from it in lib/core/realtime.dart); test/auth_integration_test.dart host check; prepared commit cd8d561 on local branch chore/api-coora-tech.
