HELIX Electron Build Manager (HEBM)
=====================================

Local three-pane PowerShell TUI + CLI for building, packaging,
signing, checking, and testing the HELIX Electron apps
(LZ Launcher, NH Reader, R34V Player) from one place.

Quick start
-----------
  app.cmd                      Interactive TUI (no arguments)
  app.ps1 -List                Print the app/action catalog
  app.ps1 -List -Json          Catalog as JSON (for scripting)
  app.ps1 -App nh -Action package
                               Build + package + installer for NH Reader
  app.ps1 -App all -Action status
                               Status for every app

Configuration lives in config\app.ini (org root, tool paths,
signing env pointer); the launcher resolves PowerShell via
config\powershell.ini (portable PS7 override), then installed
PS7, then Windows PowerShell 5.1. Build logs are retained
under logs\.

Requirements: Windows, PowerShell 5.1 or 7+, Node.js, and the
org tool paths configured in config\app.ini. No downloads at
runtime beyond your registries' normal installs.

License: MIT (see LICENSE).
Documentation: https://helix-electron-build-manager.helix-origin.club/
