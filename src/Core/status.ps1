# status.ps1 — per-app version/status reporting (read-only) + env summary.
# Dot-sourced by app.ps1. Expects $orgRoot from config.ps1.

function Get-AppVersion($AppObj) {
    $dir = Join-Path $orgRoot (Join-Path 'repos' $AppObj.Slug)
    $vFile = Join-Path $dir 'VERSION'
    if (Test-Path -LiteralPath $vFile) {
        $v = (Get-Content -LiteralPath $vFile -Raw).Trim()
        if ($v) { return $v }
    }
    $pkg = Join-Path $dir 'package.json'
    if (Test-Path -LiteralPath $pkg) {
        try { return [string]((Get-Content -LiteralPath $pkg -Raw | ConvertFrom-Json).version) } catch { }
    }
    return '(unknown)'
}

function Get-AppStatus($AppObj) {
    $dir = Join-Path $orgRoot (Join-Path 'repos' $AppObj.Slug)
    $lines = @()
    $lines += "$($AppObj.Name)  ($($AppObj.Slug))"
    $lines += "Path:      repos\$($AppObj.Slug)"
    $lines += "Version:   $(Get-AppVersion $AppObj)"
    if (-not (Test-Path -LiteralPath $dir)) {
        $lines += 'Repo:      NOT FOUND'
        return $lines
    }
    try {
        $branch = (& git -C $dir branch --show-current 2>$null | Select-Object -First 1)
        $dirty = @(& git -C $dir status --porcelain 2>$null).Count
        $tag = (& git -C $dir describe --tags --abbrev=0 2>$null | Select-Object -First 1)
        $lines += "Branch:    $(if ($branch) { $branch } else { '(detached)' })"
        $lines += "Dirty:     $dirty file(s)"
        $lines += "Last tag:  $(if ($tag) { $tag } else { '(none)' })"
    } catch {
        $lines += 'Git:       (unavailable)'
    }
    $lines += "node_modules: $(if (Test-Path (Join-Path $dir 'node_modules')) { 'present' } else { 'MISSING - run npm install' })"
    return $lines
}

# Status is cached per app (git calls are too slow to run per frame);
# invalidated after any run completes.
$script:StatusCache = @{}
function Get-AppStatusCached($AppObj) {
    if ($script:StatusCache.ContainsKey($AppObj.Slug)) { return $script:StatusCache[$AppObj.Slug] }
    $lines = @(Get-AppStatus $AppObj)
    $script:StatusCache[$AppObj.Slug] = $lines
    return $lines
}

function Get-EnvSummary {
    $lines = @()
    foreach ($n in @('MAKENSIS', 'OSSLSIGNCODE', 'NSIS_PLUGIN_DIR', 'HELIX_CODESIGN_PFX', 'CSC')) {
        $v = [Environment]::GetEnvironmentVariable($n, 'Process')
        if ($n -eq 'HELIX_CODESIGN_PFX' -and $v) { $v = '(set)' }
        if (-not $v) { $v = '(unset)' }
        $lines += "  $n = $v"
    }
    $lines += '  HELIX_CODESIGN_PASSWORD = ' + $(if ([Environment]::GetEnvironmentVariable('HELIX_CODESIGN_PASSWORD', 'Process')) { '(set)' } else { '(unset)' })
    return $lines
}

function Test-SignReady {
    return [bool]([Environment]::GetEnvironmentVariable('HELIX_CODESIGN_PFX', 'Process') -and
                  [Environment]::GetEnvironmentVariable('HELIX_CODESIGN_PASSWORD', 'Process'))
}
