---
title: "Getting Started"
description: "Operating System: Windows 10 or 11. Shell: Windows PowerShell 5.1 or PowerShell 7+. Node.js required for build actions."
slug: "user/getting-started"
category: "User"
weight: 1
---

## Requirements

- **Operating System:** Windows 10 or Windows 11.
- **Shell:** Windows PowerShell **5.1** (built into Windows) or **PowerShell 7+**. The `app.cmd` launcher resolves a portable PS7 from `config\powershell.ini` first, then installed PowerShell 7, then 5.1.
- **Node.js** on PATH (build actions shell out to the apps' `node scripts/...` lanes).
- **Org layout:** the Electron repos under `<OrgRoot>\repos\<slug>` (default OrgRoot in `config\app.ini` `[paths]`).
- **Signing (only for the sign action):** set once in your user environment, then reopen the terminal:

```powershell
setx HELIX_CODESIGN_PFX "path\to\cert.pfx"
setx HELIX_CODESIGN_PASSWORD "********"
```

## Launching

### Option 1: Double-Click Launcher

Run `app.cmd` from File Explorer or `cmd.exe` — no arguments launches the interactive TUI. Positional arguments map to CLI mode (`app.cmd nh status`).

### Option 2: PowerShell Terminal

```powershell
.\app.ps1
```

Pick an app (or **All apps**), then an action. The title bar shows `PS x.y | ADMIN|WORKER|STANDARD`.

## First Look (changes nothing)

```powershell
.\app.ps1 -List -Json
```

prints the app/action catalog with resolved versions and tool environment — read-only.

## Data Locations

| Purpose | Path |
| --- | --- |
| Configuration (`app.ini`, launcher override, cutter ini) | Project-root `config\` |
| Retained build logs (stamped, per app/action) | Project-root `logs\` |

## Your First Status Check, Step by Step

1. Launch `app.cmd` (or `pwsh -File .\app.ps1`) — the dashboard lists the apps and the tool environment.
2. Or headlessly, read-only: `app.ps1 -App all -Action status`.
3. DETAILS shows each app's version/status plus the tool environment (makensis, osslsigncode, signing readiness) without running anything.

Typical catalog output:

```powershell
.\app.ps1 -List
```

```text
HELIX Electron Build Manager — catalog

  app lz    LZ Launcher [lz-launcher] v0.8.2
  app nh    NH Reader [nh-reader] v0.6.1
  app r34v  R34V Player [r34v-player] v0.5.1
```

## Where Things Live

| Thing | Path |
| --- | --- |
| Org root (repos live under it) | `config\app.ini` `[paths] OrgRoot` |
| Signing env file | `config\app.ini` `[signing]` pointer |
| Portable PS7 override | `config\powershell.ini` `[powershell] path=` |
