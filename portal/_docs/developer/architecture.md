---
title: "Architecture"
description: "Entry script, Core modules (config/status/runner/elevation), UI frame primitives, retained logs, and the release cutter."
slug: "developer/architecture"
category: "Developer"
weight: 1
---

## Layout

| Path | Role |
| --- | --- |
| `app.ps1` / `app.cmd` | Generic entry + launcher (portable-PS7 override -> installed PS7 -> 5.1). Headless modes, TUI loop, hidden broker/worker modes. |
| `src\Core\config.ps1` | `config\app.ini` loading (env > ini > defaults), tool-env seeding, signing-env bridge, app/action catalog. |
| `src\Core\status.ps1` | Per-app version/status + environment summary (read-only). |
| `src\Core\runner.ps1` | `Invoke-AppAction` / `Invoke-Selection` (shared CLI + TUI); routes through the elevated broker when active. |
| `src\Core\elevation.ps1` | `Test-IsAdministrator`, current-exe relaunch, and the hidden broker/worker plumbing (minimized separate process, JSONL progress pipe, result merge). |
| `src\UI\frame.ps1` | Three-pane primitives: canonical glyph trio, layout, framed boxes/title/bottom bars, console pane, diff updates, denoise/progress helpers. |
| `config\` | `app.ini` (paths/tools/signing), `powershell.ini`, `release.ini` (cutter). |
| `cutreleases.ps1` | Org release cutter (preflight → tag/push → poll + verify). |
| `logs\` | Retained stamped build logs (gitignored). |
| `tests\` | Numbered suites (01 AST/compat first) + harness + runner. |

## Run Model

The TUI run view streams the child `node` process output files into the CONSOLE pane (denoised) while DETAILS tracks progress/elapsed; the same actions run headlessly via `-App`/`-Action` through the shared runner. With the broker active, the whole selection runs in the elevated broker and its result (success, last-result line, output tail) merges back into the parent session.

## Selection-to-Build Flow

```mermaid
flowchart LR
    Entry["app.ps1 entry<br/>(TUI loop / CLI dispatch)"] --> Modules["config · status · runner<br/>+ elevation"]
    Modules --> Resolve["Resolve-App<br/>(catalog + ini)"]
    Resolve --> Run["Invoke-Selection<br/>(per-target actions)"]
    Run --> Node["node scripts/...<br/>(child, logs retained)"]
    Node --> Tail["Denoised tail -> LastOutput<br/>LastResult summary"]
    Entry -. broker active .-> Broker["Hidden elevated broker<br/>(same runner, elevated)"]
    Broker --> Run
```
