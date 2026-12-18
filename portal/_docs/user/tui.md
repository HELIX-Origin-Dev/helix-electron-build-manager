---
title: "The TUI"
description: "Apps menu, actions menu, streaming run view, retained logs, and the hidden elevated broker."
slug: "user/tui"
category: "User"
weight: 2
---

The TUI uses the standard three-pane design: framed title bar, an **APPS**/**ACTIONS** list pane beside **DETAILS & STATUS**, a wide **CONSOLE** pane, and a framed hint bar. Frames draw once per view; navigation rewrites only changed interior rows, and the layout fits your terminal as-is (never auto-maximized).

![HELIX Electron Build Manager TUI — three-pane dashboard (APPS/CONSOLE)](/assets/img/tui-preview.png)

## Layout

![HELIX Electron Build Manager TUI — three-pane dashboard](/assets/img/tui-preview.png)

- **Title bar:** a full-width rounded bar with `HEBM` (left) and `PS x.y | ADMIN|WORKER|STANDARD` on the right.
- **APPS pane (first view) / ACTIONS pane (second view):** short titles only — pick an app, then an action; `Enter` runs it immediately.
- **DETAILS & STATUS:** per-app status (path, version, branch, dirty count, last tag), the tool environment, progress while running, and the retained log paths after a run.
- **CONSOLE pane:** the build stream, denoised live; the full stamped log is retained under `logs\` and its path is shown in DETAILS & STATUS.
- **Hint bar:** a framed bar with segmented `[Key] Label` hints.

## Flow

1. **Apps** — pick LZ Launcher, NH Reader, R34V Player, or **All apps**. DETAILS shows per-app status and the tool environment.
1. **Actions** — pick build, package, sign, typecheck, lint, cdp, dev, clean, or status. **Enter runs immediately** — selection is the choice.
1. **Run** — output streams into the CONSOLE pane (denoised live; full stamped log retained under `logs\`, path shown in DETAILS). Progress appears in DETAILS when the stream carries it; otherwise elapsed/quiet time is shown honestly — never a fake percentage.

## Elevation Broker

Pressing `[E]` on the dashboard starts a resident **hidden elevated worker** (one UAC consent): the console minimizes/hides itself, and later actions pipe through it in this same window — the TUI never relaunches and loses its place. The title badge shows `WORKER` while it is active. Quitting the TUI stops the broker.

## Keybindings

- `[Up/Dn]` navigate · `[Enter]` open/run · `[Esc]` back · `[Q]` quit · `[E]` elevate broker (dashboard, when standard)

## Run Flow

```mermaid
flowchart TD
    Apps["APPS menu"] --> Actions["ACTIONS menu"]
    Actions -- "Enter (runs immediately)" --> Run["RUN view"]
    Run --> Stream["CONSOLE streams<br/>(denoised live)"]
    Run --> Details["DETAILS progress<br/>(% or elapsed/quiet)"]
    Stream --> Tail["Tail kept in CONSOLE<br/>Full log retained under logs\"]
    Details --> Tail
    Tail --> Back["Back to ACTIONS"]
```

## Reading a Run

- The upper panes stay static while a run streams — only changed console rows redraw.
- DETAILS shows a determinate percentage only when the build stream carries one; otherwise it shows elapsed and quiet time. HEBM never invents a percentage.
- The full stamped log (`logs\helix-build-<app>-<action>-<stamp>.log`) is retained for post-mortem; its path appears in DETAILS & STATUS.
