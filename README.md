<p align="center">
  <img src=".github/branding/banners/readme-banner-1280x320-dark.png" alt="HELIX Electron Build Manager Banner" width="100%" />
</p>

<p>
  <a href="https://github.com/HELIX-Origin-Dev/helix-electron-build-manager/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/HELIX-Origin-Dev/helix-electron-build-manager/ci.yml?branch=main&amp;label=CI&amp;style=plastic&amp;labelColor=090b12" alt="CI" height="22" /></a>
  <a href="https://github.com/HELIX-Origin-Dev/helix-electron-build-manager/releases"><img src="https://img.shields.io/github/v/release/HELIX-Origin-Dev/helix-electron-build-manager?display_name=tag&amp;label=Release&amp;style=plastic&amp;labelColor=090b12&amp;color=f43f5e" alt="Release" height="22" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-38bdf8?style=plastic&amp;labelColor=090b12" alt="License: MIT" height="22" /></a>
</p>

# HELIX Electron Build Manager

A local **PowerShell 5.1 & 7+ TUI and CLI** by **HELIX Origin** for building, packaging, signing, checking, and testing the HELIX Electron apps — **LZ Launcher**, **NH Reader**, and **R34V Player** — from one console, with retained build logs and a hidden elevated broker for privileged actions.

- **Documentation:** [helix-electron-build-manager.helix-origin.club](https://helix-electron-build-manager.helix-origin.club/)
- **HELIX Origin Portal:** [www.helix-origin.club](https://www.helix-origin.club/)

> **Hub note:** HEBM is intentionally excluded from the org hub site catalog (`"exclude": true` in `.github/hub.json`) — it is a local operator tool, not a hub-listed project. Its docs site and health categorization still apply.

---

![HELIX Electron Build Manager TUI — three-pane dashboard](portal/assets/img/tui-preview.png)
## Key Features

- **One console for every app:** pick an app (or All apps) and an action — build, package, sign, typecheck, lint, CDP smoke, dev, clean, status.
- **Streaming runs with retained logs:** output streams into the CONSOLE pane denoised live; the full stamped log stays under `logs\` with its path in DETAILS & STATUS.
- **Headless CLI:** `-App`/`-Action` runs and a `-List -Json` catalog for scripting, sharing the TUI runner.
- **Signing bridge:** PFX/password read from your user environment/files into this process only — never printed or committed.
- **Hidden elevated broker:** `[E]` starts a resident minimized elevated worker (one UAC consent); actions then pipe through it in the same window.

## Quick Start

```powershell
# Interactive TUI
.\app.cmd

# Catalog (read-only)
.\app.ps1 -List -Json

# Build + package NH Reader
.\app.ps1 -App nh -Action package

# Status for every app
.\app.ps1 -App all -Action status
```

Configuration lives in `config\app.ini` (org root, tool paths, signing pointer); the launcher resolves PowerShell via `config\powershell.ini` (portable PS7 override), then installed PS7, then Windows PowerShell 5.1.

## Tests

```powershell
pwsh -File tests\Run-Tests.ps1            # full suite (PowerShell 5.1 + 7+)
pwsh -File tests\Run-Tests.ps1 -Filter Elevation   # one suite
```

## License

MIT — see [LICENSE](LICENSE).
