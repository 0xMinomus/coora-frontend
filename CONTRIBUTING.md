# Contributing to Coora Frontend

Thank you for checking out `coora-frontend`. By participating here, you agree to follow our [Code of Conduct](CODE_OF_CONDUCT.md).

## STACK 2026 Competition Window Policy

Coora Student Space is an active entry in **STACK 2026** (Case 1: Smarter Campus and Learning), organized by **GDGoC ITB**. Under the competition's originality rules, substantive code and documentation contributions during the competition period (November to December 2026) are restricted to the 4 registered members of Team `0xAlpha`.

External bug reports in Issues are welcome anytime. External pull requests will be reviewed and merged only after the Final Phase concludes.

## Ground rules for team contributors

- Read [AGENTS.md](AGENTS.md) before modifying code, and never edit or remove `AGENTS.md` without explicit approval from `@0xMinomus`.
- Keep changes inside the existing Coora design family (`C`, `T`, `S`, `ScheduleColors`, `InstrumentSans`) unless a design update is agreed across the team.
- Record meaningful work in `coora-knowledge` (`Memori/frontend/`) using `tools/new_memory.py` from a dedicated branch/worktree.
- Never commit API secrets, tokens, `.env` files, or raw user data.
- Security findings belong in [GitHub Private Vulnerability Reporting](https://github.com/0xMinomus/coora-frontend/security/advisories/new), see [SECURITY.md](SECURITY.md).

## Local setup and checks

Requirements: Flutter SDK with Web and WASM support (Dart SDK `^3.14.0`).

```sh
flutter pub get
flutter analyze
flutter test -r compact
```

To run the Chrome browser test suites:

```sh
flutter test --platform chrome -r compact
```

See [README.md](README.md) for production WASM build flags and compile-time options (`COORA_API`, `COORA_DEMO`).
