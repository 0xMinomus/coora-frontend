# Security Policy

## Supported versions

Coora Frontend (`coora-frontend`) is developed on `main` alongside the `coora-semifinal` competition snapshot. Only the latest commit on `main` and the active Semifinal tag receive fixes.

## How security and privacy work in this client

- **Authentication:** Google Sign-In uses Authorization Code flow with PKCE S256 (`lib/core/pkce.dart`). Password login is retired. Short-lived access tokens and refresh tokens are rotated via the backend API (`https://api.coora.tech`).
- **One-time WebSocket tickets:** Realtime chat connections exchange an authenticated session for a single-use WebSocket ticket (`/auth/ws-ticket`) instead of passing long-lived bearer tokens in socket URLs.
- **Google Workspace embeds:** File links in `lib/features/files/` enforce an HTTPS allowlist restricted to `https://docs.google.com` and `https://drive.google.com` via `validateGoogleFileRefInput`, plus external URL validation via `isAllowedExternalUrl`.
- **Origin hardening (`web/vercel.json`):** Static deployment enforces `frame-ancestors 'none'`, strict `Referrer-Policy`, `X-Content-Type-Options: nosniff`, and scopes COOP/COEP headers to unauthenticated guest routes so authenticated OAuth and Drive embeds function cleanly.
- **No embedded secrets:** No API keys, OAuth client secrets, or database credentials exist in the Flutter client bundle.
- **Session teardown:** Logging out or receiving `401` disconnects active voice rooms, closes WebSocket streams, and unsubscribes Web Push listeners cleanly.

Server-side controls (token encryption, SQL queries, rate limits, and Web Push SSRF guards) live in [coora-backend](https://github.com/0xMinomus/coora-backend).

## Reporting a vulnerability

Please do not open a public issue for suspected security vulnerabilities. Report findings privately through [GitHub Private Vulnerability Reporting](https://github.com/0xMinomus/coora-frontend/security/advisories/new) so we can verify and ship a fix before disclosure.
