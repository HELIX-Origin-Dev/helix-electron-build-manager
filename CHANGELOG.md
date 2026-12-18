# Changelog

All notable changes to HELIX Electron Build Manager (HEBM) are documented in this file.

## [0.1.0] - 2026-12-17

Initial org release of HELIX Electron Build Manager (HEBM): the local three-pane TUI + CLI for building, packaging, signing, checking, and testing the HELIX Electron apps.

### Added

- Three-pane TUI (app/action menus, DETAILS & STATUS, streaming CONSOLE) and headless CLI (`-App`/`-Action`, `-List`/`-Json` catalog) covering build, package, sign, typecheck, lint, CDP smoke, dev, clean, and status for LZ Launcher, NH Reader, and R34V Player.
- Retained stamped build logs under `logs\` with denoised console display and progress reporting in DETAILS.
- Portable PowerShell resolution via `config\powershell.ini` with installed-PS7 / PS 5.1 fallback.
- Hidden elevated broker elevation: `[E]` starts a resident minimized worker (one UAC consent); actions pipe through it in the same window.
- Numbered modular test suites (AST/compat, glyphs, frame helpers, elevation) passing on PowerShell 5.1 and 7+.
- Org release cutter (`cutreleases.ps1`, ini-driven preflight + tag/push + verify) for cutting releases across org repos.
