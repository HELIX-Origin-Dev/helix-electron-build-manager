# Security Policy

## Safety Guarantees

HELIX Electron Build Manager (HEBM) runs local build, packaging, and signing commands for the HELIX Electron apps, so it is built to be careful with credentials and side effects:

- **Signing secrets stay in your environment.** The PFX path/password are read from the org signing folder's env file into this process only; values are never printed, logged, or committed. Explicit process environment always wins over file values.
- **Explicit actions only.** Builds, packages, signs, and cleans run only when you pick them (TUI) or pass them (`-App`/`-Action`); a plain launch changes nothing.
- **Retained logs, denoised display.** Raw child output goes to stamped files under `logs\` and only the denoised tail is shown; log paths are displayed in DETAILS & STATUS.
- **On-demand elevation only.** `[E]` starts a hidden elevated broker (one UAC consent); later actions pipe through it in the same window. Nothing elevates silently and UAC policy/registry state is never modified.
- **No downloads at runtime.** Packaging uses the bundled pinned tools (NSIS/osslsigncode from config) — the tool never fetches executables.

## Reporting a Vulnerability

If you discover a safety bug — for example signing material leaking into logs/output, an action running outside the intended repo, or privilege handling issues — please report it privately via [GitHub Security Advisories](https://github.com/HELIX-Origin-Dev/helix-electron-build-manager/security/advisories/new).
