---
title: "Testing & CI"
description: "Numbered modular suites, targeted runs, and the lab powershell CI profile."
slug: "developer/testing-and-ci"
category: "Developer"
weight: 3
---

## Suites

Tests live in `tests\` as numbered suites over a shared `_harness.ps1`, driven by `Run-Tests.ps1` (`-Filter` targeted runs, `-ListSuites`):

1. AST parse & PS 5.1 compatibility (first, always)
2. Canonical glyph standard
3. Frame pure helpers (inset/truncation/wrap/denoise/progress)
4. Elevation (stubbed `Start-Process`: relaunch capture, hidden worker, resident broker)

```powershell
pwsh -File tests\Run-Tests.ps1                 # full suite
pwsh -File tests\Run-Tests.ps1 -Filter Elevation  # one suite
```

## Verification Rules

- Never trigger UAC from agent/automated contexts; elevation paths are verified via stubs (simulated broker/worker processes).
- The full suite must pass on both Windows PowerShell 5.1 and PowerShell 7+ before moving on.

## CI

CI is a thin caller into the org test gate (`helix-test-lab` `powershell` profile), which runs the suite under both Windows PowerShell 5.1 and PowerShell 7 plus a headless smoke (`app.ps1 -List -Json`).

## Suite Map

| Suite | Covers |
| --- | --- |
| 01 AST/compat | Parse + PS 5.1-only syntax on every script (first, always) |
| 02 Glyphs | Canonical Theme field set + frame keys |
| 03 FrameHelpers | Inset/truncation/wrap/denoise/progress pure helpers |
| 04 Elevation | Admin check, relaunch capture, hidden worker + resident broker (stubbed) |
