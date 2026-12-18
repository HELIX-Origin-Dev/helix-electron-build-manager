@echo off
setlocal EnableExtensions
rem ============================================================================
rem  HELIX Origin - build-apps launcher
rem
rem  No arguments      -> interactive two/three-pane TUI (app.ps1)
rem  app.cmd nh build      -> NH Reader, compile only
rem  app.cmd lz package    -> LZ Launcher, package + installer
rem  app.cmd r34v sign     -> R34V Player, signed installer
rem  app.cmd                 (app defaults to all, mode to package)
rem
rem  Runs PowerShell with -ExecutionPolicy Bypass so the .ps1 needs no
rem  signing / policy changes on this machine. Tool env (MAKENSIS,
rem  OSSLSIGNCODE, NSIS_PLUGIN_DIR) is resolved inside app.ps1.
rem ============================================================================

set "SCRIPT=%~dp0app.ps1"
if not exist "%SCRIPT%" (
  echo [appmanager] ERROR: app.ps1 not found next to this file.
  exit /b 1
)

setlocal EnableExtensions EnableDelayedExpansion
set "INI_FILE=%~dp0config\powershell.ini"
rem ── Resolve PowerShell: [powershell] path= in powershell.ini (portable
rem    PS7) -> installed PS7 (known locations / registry / PATH) -> PS 5.1 ──
set "PS_EXE="
set "PS_INI="
if exist "%INI_FILE%" (
  set "IN_PS="
  for /f "usebackq tokens=1,* delims==" %%A in ("%INI_FILE%") do (
    set "TOK=%%A"
    set "TOK=!TOK: =!"
    if /i "!TOK!"=="[powershell]" set "IN_PS=1"
    if defined IN_PS if /i not "!TOK!"=="[powershell]" if "!TOK:~0,1!"=="[" set "IN_PS="
    if defined IN_PS if /i "!TOK!"=="path" if not defined PS_INI set "PS_INI=%%B"
  )
)
if defined PS_INI set "PS_INI=!PS_INI:"=!"
:psini_trim
if not defined PS_INI goto psini_done
if "!PS_INI:~0,1!"==" " (set "PS_INI=!PS_INI:~1!" & goto psini_trim)
:psini_done
if defined PS_INI (
  for /f "tokens=1 delims=;" %%V in ("!PS_INI!") do set "PS_INI=%%V"
  if exist "!PS_INI!" (
    if /i "!PS_INI:~-4!"==".exe" (set "PS_EXE=!PS_INI!") else (set "PS_EXE=!PS_INI!\pwsh.exe")
  )
)
if not defined PS_EXE if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PS_EXE=%ProgramFiles%\PowerShell\7\pwsh.exe"
if not defined PS_EXE if exist "%LOCALAPPDATA%\Microsoft\PowerShell\7\pwsh.exe" set "PS_EXE=%LOCALAPPDATA%\Microsoft\PowerShell\7\pwsh.exe"
if not defined PS_EXE (
  for /f "tokens=2,* delims= " %%A in ('reg query "HKLM\SOFTWARE\Microsoft\PowerShellCore\PowerShell\7" /v InstallLocation 2^>nul') do if not defined PS_EXE if exist "%%B\pwsh.exe" set "PS_EXE=%%B\pwsh.exe"
)
if not defined PS_EXE (
  for /f "delims=" %%I in ('where pwsh 2^>nul') do if not defined PS_EXE set "PS_EXE=%%I"
)
if not defined PS_EXE set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"

if "%~1"=="" (
  "%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
  set "RC=%ERRORLEVEL%"
  if not "%RC%"=="0" (
    echo.
    echo [appmanager] exited with code %RC% - see error above / appmanager-tui.log
    pause
  )
  exit /b %RC%
)

set "APP=%~1"
set "MODE=%~2"
if "%MODE%"=="" set "MODE=package"
rem Passthrough for any extra args (note: %* does not reflect SHIFT on
rem this cmd.exe, so remaining args are rebuilt from %3..%9 explicitly).
set "EXTRA="
if not "%~3"=="" set "EXTRA=!EXTRA! %3"
if not "%~4"=="" set "EXTRA=!EXTRA! %4"
if not "%~5"=="" set "EXTRA=!EXTRA! %5"
if not "%~6"=="" set "EXTRA=!EXTRA! %6"
if not "%~7"=="" set "EXTRA=!EXTRA! %7"
if not "%~8"=="" set "EXTRA=!EXTRA! %8"
if not "%~9"=="" set "EXTRA=!EXTRA! %9"
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -App %APP% -Action %MODE%!EXTRA!
exit /b %ERRORLEVEL%
