---
title: "Safety & Signing"
description: "Signing secrets stay in your environment, explicit actions only, retained logs, and on-demand hidden-broker elevation."
slug: "user/safety-and-signing"
category: "User"
weight: 4
---

## Signing Secrets

- The PFX path/password come from your **user environment** (`HELIX_CODESIGN_PFX` / `HELIX_CODESIGN_PASSWORD`, bridged from the org signing folder's env file into this process only).
- Values are **never printed, logged, or committed**. Explicit process environment always wins over file values.
- If signing env is missing, the sign action stops with setup instructions and builds nothing.

## Explicit Actions Only

- A plain launch changes nothing. Builds, packages, signs, and cleans run only when you pick them in the TUI or pass `-App`/`-Action` headlessly.
- `status` is read-only.

## Logs

- Full raw child output is retained as stamped files under `logs\helix-build-<app>-<action>-<stamp>.log`; the console shows a denoised tail (ANSI stripped, plugin timings/progress noise dropped) and DETAILS shows the full log paths.

## Elevation

Strictly on demand via the hidden broker: press `[E]` once (UAC consent), and later actions run elevated through the broker in this same window — the TUI never relaunches and loses its place, and nothing elevates silently. HEBM remains a native PowerShell script, never a system service, and never modifies UAC policy/registry state.

## How Signing Env Flows

```mermaid
flowchart LR
    Env["Your user environment<br/>(setx HELIX_CODESIGN_*)"] --> Bridge["Process-only bridge<br/>(config signing pointer)"]
    File["Org signing folder<br/>(.env)"] --> Bridge
    Bridge --> Sign["sign action<br/>(osslsigncode)"]
    Sign --> Log["Retained build log<br/>(values never printed)"]
```

Explicit process environment always wins over the file bridge, and neither value is ever written to logs or the console.

## What a Retained Log Looks Like

```text
logs\helix-build-nh-package-20261217-201500.out.log   (stdout)
logs\helix-build-nh-package-20261217-201500.err.log   (stderr)
```

Both paths are shown in DETAILS & STATUS after a run; the console keeps only the denoised tail.
