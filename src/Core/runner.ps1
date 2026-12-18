# runner.ps1 — Invoke-AppAction / Invoke-Selection (CLI + TUI shared).
# Dot-sourced by app.ps1. Expects $orgRoot from config.ps1.

# ── Runner ─────────────────────────────────────────────────────────────────────
$script:LastOutput = @()
$script:LastResult = ''

function Invoke-AppAction {
    param($AppObj, $ActionObj)
    $dir = Join-Path $orgRoot (Join-Path 'repos' $AppObj.Slug)
    $script:StatusCache = @{}
    $script:LastOutput = @()
    if ($ActionObj.Id -eq 'status') {
        $script:LastOutput = @(Get-AppStatus $AppObj)
        $script:LastResult = 'status shown (read-only)'
        return $true
    }
    if ($ActionObj.NeedsSign -and -not (Test-SignReady)) {
        $script:LastOutput = @(
            'SIGNING NOT CONFIGURED — set once in your user environment:',
            '  setx HELIX_CODESIGN_PFX "path\to\cert.pfx"',
            '  setx HELIX_CODESIGN_PASSWORD "********"',
            'then reopen the terminal. Nothing was built.'
        )
        $script:LastResult = 'blocked: signing env missing'
        return $false
    }
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'scripts/build/all.mjs'))) {
        $script:LastOutput = @("Repo not found or incomplete: $dir")
        $script:LastResult = 'blocked: repo missing'
        return $false
    }
    $logsDir = Join-Path $scriptRoot 'logs'
    if (-not (Test-Path -LiteralPath $logsDir)) { $null = New-Item -ItemType Directory -Path $logsDir -Force }
    $logStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $tempLog = Join-Path $logsDir "helix-build-$($AppObj.Id)-$($ActionObj.Id)-$logStamp.log"
    Push-Location $dir
    try {
        $allArgs = @($ActionObj.Args)
        & node @allArgs 2>&1 | Tee-Object -FilePath $tempLog
        $rc = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    if (Test-Path -LiteralPath $tempLog) {
        $script:LastOutput = @(Get-Content -LiteralPath $tempLog -Tail 60 -ErrorAction SilentlyContinue)
        # Log retained under logs\ (full detail); console shows the tail.
    }
    $script:LastResult = if ($rc -eq 0) { "OK ($($AppObj.Name) / $($ActionObj.Id))" } else { "FAILED exit=$rc ($($AppObj.Name) / $($ActionObj.Id))" }
    return ($rc -eq 0)
}

function Invoke-Selection {
    param([string]$AppId, $ActionObj)
    # Elevated routing (org PS TUI standard): with the resident hidden
    # broker active, the whole selection runs elevated in the broker
    # and merges back here; the caller session survives untouched.
    $inElevatedWorker = $false
    try { $inElevatedWorker = [bool]$script:AppMgrInElevatedWorker } catch { }
    if (-not $inElevatedWorker -and (Get-Command Test-ElevatedBrokerActive -ErrorAction SilentlyContinue) -and (Test-ElevatedBrokerActive)) {
        $brokerRes = Invoke-ElevatedAction -AppId $AppId -ActionId ([string]$ActionObj.Id)
        $script:LastOutput = @($brokerRes.OutputTail)
        $script:LastResult = [string]$brokerRes.LastResult
        return [bool]$brokerRes.Success
    }
    $targets = Resolve-App $AppId
    $allOk = $true
    foreach ($a in $targets) {
        if (-not (Invoke-AppAction $a $ActionObj)) { $allOk = $false }
    }
    return $allOk
}
