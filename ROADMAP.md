# ROADMAP — HELIX Electron Build Manager (2026-12-17)

## Current state
Shipped and working: three-pane TUI (aligned/margined panes, wrapped +
colorized details, denoised console with retained stamped logs, details
progress bar, content-only redraws, maximize-settle gating), CLI lanes,
signing bridge fix. Renamed to one-word `appmanager.*` and moved to
`D:\Tools\HELIX Electron Build Manager` on 2026-12-17. Details in HANDOFF.md.

## Org adoption (done 2026-12-17)
Adopted as official org project **HELIX Electron Build Manager (HEBM)**
at `repos\helix-electron-build-manager` (GitHub
`HELIX-Origin-Dev/helix-electron-build-manager`, v0.1.0 published):
standard repo set + portal docs site (detailed user/developer pages,
mermaid flows, codeblocks) + targeted branding kit with a new Electron
atom mark in HELIX style + full workflow set + lab `powershell` profile
CI and `org-projects.json` registration. **Excluded from the org hub
site** (`"exclude": true` in hub.json) by design — a local operator
tool, not a hub-listed project; docs site + health categorization
(`category: "Developer Tools"` in `.github/hub.json`) still apply.

## Done (recent)
- Modular flat split (config/status/runner/frame) + this rename/move.
- Content-only diff rendering; pane padding; outer alignment.
- Details wrap, syntax colorization, console denoise + retained logs.
- Details-pane progress (determinate when parsed, indeterminate otherwise).
- Flicker fixes: hidden cursor; no top-row repair fighting during runs.
- Signing bridge: base64 WINDOWS_CERTIFICATE no longer mapped as a path.

## Next / candidates (none started)
- [ ] Details-pane scrolling for the All-apps view (combined status list
      overflows the pane; currently top-down display, no scroll).
- [ ] Sign action decision (parked by user): `Sign package` passes `--sign`
      through Package; consider auto-signing in Package when `signReady`
      and retiring the standalone action. User said "assumed, possibly
      wrong, not a big issue right now" — do not change unprompted.
- [ ] Parker's note: misleading "code signing is not wired yet" log lines in
      the three apps' `scripts/build/package.mjs` were corrected locally but
      left UNCOMMITTED in those repos (awaiting explicit user command).

## Rules for future work
- One small section at a time; prove with harness + CLI lane before/after.
- Never run mutating git commands without the user's explicit command.
- Real-terminal visual verification is via the user's screenshots.
- Update this file + HANDOFF.md in the same pass as any change.
