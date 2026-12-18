---
title: "HELIX Electron Build Manager Documentation"
description: "User and developer documentation for HELIX Electron Build Manager — local three-pane PowerShell TUI and CLI for building, packaging, signing, checking, and testing the HELIX Electron apps."
permalink: /
layout: docs
book: docs
modal: false
hero:
  eyebrow: HELIX Origin • Documentation
  title: "HELIX Electron Build Manager"
  lead: "HELIX Electron Build Manager (HEBM) is the local build console for the HELIX Electron apps: one three-pane PowerShell TUI and CLI to build, package, sign, check, and test LZ Launcher, NH Reader, and R34V Player."
  actions:
    - label: "Getting Started"
      url: /user/getting-started/
      style: primary
    - label: GitHub Repository
      url: https://github.com/HELIX-Origin-Dev/helix-electron-build-manager
---

**HELIX Electron Build Manager (HEBM)** is a **PowerShell 5.1 & 7+ TUI and CLI** built by **HELIX Origin** for managing the local build lifecycle of the org's Electron apps — **LZ Launcher**, **NH Reader**, and **R34V Player** — from one console.

```mermaid
flowchart LR
    Pick["Pick app<br/>(or All apps)"] --> Action["Pick action<br/>(build/package/sign/...)"]
    Action --> Run["Run via org build scripts<br/>(streamed to CONSOLE)"]
    Run --> Tail["Denoised tail + retained stamped logs"]
```

> [!TIP]
> The retained log is the point: the console shows a denoised tail live, while the full stamped build log stays on disk under `logs\` with its path in DETAILS & STATUS.

![HELIX Electron Build Manager TUI — three-pane dashboard](/assets/img/tui-preview.png)
## Actions

| Action | Runs |
| --- | --- |
| build | `node scripts/build/all.mjs --no-package` |
| package | `node scripts/build/all.mjs` |
| sign | `node scripts/build/all.mjs --sign` |
| typecheck / lint / cdp | `node scripts/check/*.mjs` |
| status / clean / dev | status info / dist clean / dev loop |

## Where to Start

- **New users:** Read [Getting Started](/user/getting-started/) and [Safety & Signing](/user/safety-and-signing/).
- **Daily workflows:** Explore [TUI Guide](/user/tui/) and [CLI Reference](/user/cli-reference/).
- **Contributors:** See [Architecture](/developer/architecture/) and [Testing & CI](/developer/testing-and-ci/).
