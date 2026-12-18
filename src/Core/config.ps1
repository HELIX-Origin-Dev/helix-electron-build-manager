# config.ps1 — script-root/org-root resolution, app.ini loading,
# tool env defaults, org signing env bridge, and the app/action catalog.
# Dot-sourced by app.ps1 (entry), which sets $scriptRoot first.
# NOTE: never reassign $scriptRoot here — inside a dot-sourced file
# $PSScriptRoot is THIS module's folder, not the entry's.

# ── Config (config\app.ini) ──────────────────────────────────────────────────
# Changeable strings live in the ini so paths can be edited without
# touching code. Precedence: process env (explicitly set) > ini >
# built-in defaults below.
$script:Ini = @{}
$configPath = Join-Path $scriptRoot 'config\app.ini'
if (Test-Path -LiteralPath $configPath) {
    $section = ''
    foreach ($rawLine in (Get-Content -LiteralPath $configPath)) {
        $line = $rawLine.Trim()
        if (-not $line -or $line.StartsWith(';') -or $line.StartsWith('#')) { continue }
        if ($line.StartsWith('[') -and $line.EndsWith(']')) { $section = $line.Substring(1, $line.Length - 2).Trim().ToLowerInvariant(); continue }
        $eq = $line.IndexOf('=')
        if ($eq -lt 1) { continue }
        $key = $line.Substring(0, $eq).Trim().ToLowerInvariant()
        $val = $line.Substring($eq + 1).Trim()
        $script:Ini["$section.$key"] = $val
    }
}
function Get-IniValue {
    param([string]$Section, [string]$Key, [string]$Default)
    $k = "$($Section.ToLowerInvariant()).$($Key.ToLowerInvariant())"
    if ($script:Ini.ContainsKey($k) -and $script:Ini[$k]) { return [string]$script:Ini[$k] }
    return $Default
}

# Exact org-root path (this tool lives in <org-root>\appBuilder and
# must run from any working directory / shortcut target).
$orgRoot = Get-IniValue 'paths' 'OrgRoot' 'D:\Projects\HELIX-Origin-Dev'

# ── Tool environment (defaults only when unset + path exists) ─────────────────
foreach ($pair in @(
    @{ Name = 'MAKENSIS';        IniKey = 'Makensis';       Path = 'D:\Tools\nsis-3.11\makensis.exe' },
    @{ Name = 'OSSLSIGNCODE';    IniKey = 'Osslsigncode';   Path = 'D:\Tools\osslsigncode\osslsigncode.exe' },
    @{ Name = 'NSIS_PLUGIN_DIR'; IniKey = 'NsisPluginDir';  Path = 'D:\Tools\NSIS-plugins' }
)) {
    if (-not [Environment]::GetEnvironmentVariable($pair.Name, 'Process')) {
        $candidate = Get-IniValue 'paths' $pair.IniKey $pair.Path
        if (Test-Path -LiteralPath $candidate) {
            Set-Item -Path "Env:$($pair.Name)" -Value $candidate
        }
    }
}
# Stale per-project npm env defeats per-project caches — clear in this process.
Remove-Item Env:NPM_CONFIG_CACHE -ErrorAction SilentlyContinue
Remove-Item Env:NPM_CONFIG_PREFIX -ErrorAction SilentlyContinue

# ── Org signing env (signing\.env -> HELIX_CODESIGN_*) ─────────────────────────
# Values are loaded into this process only and never printed. Explicit
# process env wins; relative cert paths resolve against the env file.
$signEnvFile = Get-IniValue 'signing' 'EnvFile' ''
if ($signEnvFile -and (Test-Path -LiteralPath $signEnvFile)) {
    $signValues = @{}
    foreach ($rawLine in (Get-Content -LiteralPath $signEnvFile)) {
        $line = $rawLine.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        $eq = $line.IndexOf('=')
        if ($eq -lt 1) { continue }
        $signValues[$line.Substring(0, $eq).Trim()] = $line.Substring($eq + 1).Trim().Trim('"').Trim("'")
    }
    $certVar = Get-IniValue 'signing' 'CertVar' 'WINDOWS_CERTIFICATE'
    $passVar = Get-IniValue 'signing' 'PasswordVar' 'WINDOWS_CERTIFICATE_PASSWORD'
    if (-not [Environment]::GetEnvironmentVariable('HELIX_CODESIGN_PFX', 'Process') -and $signValues.ContainsKey($certVar) -and $signValues[$certVar]) {
        $certPath = $signValues[$certVar]
        if (-not [System.IO.Path]::IsPathRooted($certPath)) {
            $certPath = Join-Path (Split-Path -Parent $signEnvFile) $certPath
        }
        # WINDOWS_CERTIFICATE may hold embedded base64 content (the CI
        # form — see certs\*.pfx.base64.txt) rather than a file path,
        # and installers resolve HELIX_CODESIGN_PFX strictly as a .pfx
        # file (osslsigncode -pkcs12). Only map values that are real
        # files; otherwise fall back to the org pfx beside the env file.
        $certExists = $false
        try { $certExists = Test-Path -LiteralPath $certPath -PathType Leaf } catch { $certExists = $false }
        if (-not $certExists) {
            $orgPfx = Join-Path (Split-Path -Parent $signEnvFile) 'certs\helix-origin-codesign.pfx'
            if (Test-Path -LiteralPath $orgPfx -PathType Leaf) { $certPath = $orgPfx; $certExists = $true }
        }
        if ($certExists) {
            Set-Item -Path 'Env:HELIX_CODESIGN_PFX' -Value $certPath
        }
    }
    if (-not [Environment]::GetEnvironmentVariable('HELIX_CODESIGN_PASSWORD', 'Process') -and $signValues.ContainsKey($passVar) -and $signValues[$passVar]) {
        Set-Item -Path 'Env:HELIX_CODESIGN_PASSWORD' -Value $signValues[$passVar]
    }
    $signValues = $null
}

# ── Catalog ────────────────────────────────────────────────────────────────────
$script:Apps = @(
    [pscustomobject]@{ Id = 'lz';   Name = 'LZ Launcher'; Slug = 'lz-launcher' },
    [pscustomobject]@{ Id = 'nh';   Name = 'NH Reader';   Slug = 'nh-reader' },
    [pscustomobject]@{ Id = 'r34v'; Name = 'R34V Player'; Slug = 'r34v-player' }
)

$script:Actions = @(
    [pscustomobject]@{ Id = 'build';     Label = 'Build (compile only)';      Args = @('scripts/build/all.mjs', '--no-package'); Confirm = $false; NeedsSign = $false; Desc = 'Renderer + Electron build, no packaging. Fastest sanity lane.' }
    [pscustomobject]@{ Id = 'package';   Label = 'Package (+ installer)';     Args = @('scripts/build/all.mjs');                  Confirm = $false; NeedsSign = $false; Desc = 'Full package: app payload + Setup installer (unsigned unless cert env is set and sign runs).' }
    [pscustomobject]@{ Id = 'sign';      Label = 'Sign package';              Args = @('scripts/build/all.mjs', '--sign');        Confirm = $true;  NeedsSign = $true;  Desc = 'Full package with signed installer. Needs HELIX_CODESIGN_PFX + HELIX_CODESIGN_PASSWORD.' }
    [pscustomobject]@{ Id = 'typecheck'; Label = 'Typecheck';                 Args = @('scripts/check/typecheck.mjs');          Confirm = $false; NeedsSign = $false; Desc = 'Both TypeScript projects (renderer + electron).' }
    [pscustomobject]@{ Id = 'lint';      Label = 'Lint';                      Args = @('scripts/check/lint.mjs');               Confirm = $false; NeedsSign = $false; Desc = 'ESLint over src/ + scripts/ (warnings fail).' }
    [pscustomobject]@{ Id = 'cdp';       Label = 'CDP smoke test';            Args = @('scripts/check/cdp-smoke.mjs');          Confirm = $false; NeedsSign = $false; Desc = 'Local CDP boot/smoke lane (needs a display; isolated temp profile).' }
    [pscustomobject]@{ Id = 'status';    Label = 'Status info';               Args = @();                                         Confirm = $false; NeedsSign = $false; Desc = 'Version, git branch/dirty state, latest tag, env resolution. Read-only.' }
    [pscustomobject]@{ Id = 'dev';       Label = 'Dev loop (long-running)';   Args = @('scripts/dev/start.mjs');                Confirm = $true;  NeedsSign = $false; Desc = 'Dev server + Electron. Runs until you stop it (Ctrl+C).' }
    [pscustomobject]@{ Id = 'clean';     Label = 'Clean dist';                Args = @('scripts/clean/dist.mjs');               Confirm = $true;  NeedsSign = $false; Desc = 'Deletes build outputs (dist/). Confirms first in the TUI.' }
)

function Resolve-App($Id) {
    if ($Id -eq 'all') { return $script:Apps }
    return @($script:Apps | Where-Object { $_.Id -eq $Id })
}
