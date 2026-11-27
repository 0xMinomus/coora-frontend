---
title: "Coora's guest landing runs cross-origin isolated so the engine renders off the main thread; the app document never does"
author: Anggra
date: 2026-11-27
branch: main
cost: { minutes: 38, tokens: 248889 }
id: l-bac40f3f
scope: repo
status: active
src: agent
touches:
  - web/index.html
  - lib/features/landing/landing_page.dart
  - web/vercel.json
---

## Decided
- 27 Nov 2026: `/` and `/welcome` get COOP same-origin + COEP credentialless only when the browser has no `coora_auth` cookie (signed-out visitors). skwasm then renders on a worker instead of the main thread. Local mobile Lighthouse, same machine, alternating: 78-82 -> 90-92 (TBT 550-730 -> 230-310 ms), Best Practices 81 -> 100 (SharedArrayBuffer warning gone).
- The app document is never isolated, so Google Docs embeds keep working: index.html sets/clears `coora_auth` from the stored session, reloads once if a signed-in browser landed in an isolated document, and the landing CTA uses a full page load to /login when `crossOriginIsolated`.
- Below-the-fold landing sections are built only after the first pointer, wheel, key, or screen reader; this adds ~2 points on top of isolation (TBT ~300 -> ~240 ms). Nav jumps reveal first and wait a frame for the target.

## Tried and ruled out
- Blue loading shell to match the hero: no Speed Index change. Lantern's simulated SI is driven by simulated CPU/network timing, not by the colour of the first paint.
- Shortening the hero entrance 1400 -> 900 ms, and removing it entirely: no measurable TBT/SI change.
- Lazy sections without isolation: no change; the engine's own render cost on the main thread dominates.
- The ~45 ms task Lighthouse blames on flutter_bootstrap.js is not the v8BreakIterator shim nor WebGL detection (both <5 ms headless); left as is.

## Watch out
- PSI on the live site (before this change): mobile TBT 1,000 ms, SI 7.8 s. PSI runs slower than a laptop, so local 91 may still land in the high 80s there.
- Vercel header `missing` conditions must keep working on the cached `/`; check with curl -I with and without `Cookie: coora_auth=1` after deploy.
- A local test server must precompress files; brotli-on-first-request added a 10 s gap that skewed one round of runs.

In the code: web/vercel.json (two cookie-conditioned header rules), web/index.html (coora_auth cookie sync + one-time reload), lib/features/landing/landing_page.dart (_full gate, _start, _jump).
