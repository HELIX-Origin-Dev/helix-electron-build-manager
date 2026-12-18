---
title: "CLI Reference"
description: "Headless parameters: -List/-Json catalog, -App/-Action runs, exit codes, and the release cutter."
slug: "user/cli-reference"
category: "User"
weight: 3
---

Headless mode runs one action directly — the same runner the TUI uses.

## Parameters

| Parameter | Meaning |
| --- | --- |
| `-List` | Print the app/action catalog and exit. |
| `-Json` | With `-List`, emit the catalog as JSON (apps with versions/paths, actions with args/confirm/sign flags, tool env summary). |
| `-App <id>` | `lz` \| `nh` \| `r34v` \| `all`. |
| `-Action <id>` | `build` \| `package` \| `sign` \| `typecheck` \| `lint` \| `cdp` \| `dev` \| `clean` \| `status`. Enables CLI mode with `-App`. |

Exit code is `0` when the action succeeds, `1` on action failure, `2` on usage errors.

## Examples

```powershell
# Catalog as JSON for scripting
.\app.ps1 -List -Json

# Status for every app
.\app.ps1 -App all -Action status

# Build + package NH Reader
.\app.ps1 -App nh -Action package

# Sign every app (needs signing env configured)
.\app.ps1 -App all -Action sign
```

## Release Cutter

`cutreleases.ps1` (config in `config\release.ini`) cuts org releases: ini-driven preflight → annotated tag/push → workflow poll + verify. Supports `-List` (plan view), `-WhatIf` (dry-run), and `-Repo <dir>` (single repo). It never deletes or moves tags.

## More Examples

```powershell
# Package every app sequentially
.\app.ps1 -App all -Action package

# Typecheck one app headlessly
.\app.ps1 -App lz -Action typecheck

# Catalog with search-friendly JSON
.\app.ps1 -List -Json | ConvertFrom-Json | Select-Object -ExpandProperty apps
```

## Exit Codes

| Code | Meaning |
| --- | --- |
| `0` | Action succeeded |
| `1` | Action failed (see `[appmanager]` result line / retained log) |
| `2` | Usage error (missing/invalid `-App`/`-Action` pairing) |
