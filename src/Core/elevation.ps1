# elevation.ps1 -- privilege detection + on-demand self-elevation.
# Org elevation design (helix-standards TUI invariants): strictly
# on-demand -- probe first (Test-IsAdministrator), prompt only when the
# specific action actually needs it. This tool's dashboard is a
# stateless surface, so a MANUAL [E] relaunch from there is the pattern
# (trio/DCM dashboards); mid-operation work never relaunches-and-loses
# state (DCM uses an elevated worker for that case). Never trigger UAC
# from automated/test contexts -- stub Start-Process in tests.
# Dot-sourced by app.ps1; app.ps1 seeds $script:IsAdmin from it.

function Test-IsAdministrator {
  try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  } catch {
    return $false
  }
}

function Request-ElevatedRestart {
  param(
    [Parameter(Mandatory = $true)][string]$EntryScriptPath,
    [string[]]$ForwardArgs = @()
  )

  # Relaunch with the exact exe hosting this process (portable PS7
  # choice from config\powershell.ini is preserved across elevation).
  $psExe = (Get-Process -Id $PID).Path
  if (-not $psExe) { $psExe = 'powershell.exe' }

  $argList = New-Object System.Collections.Generic.List[string]
  $argList.Add('-NoProfile')
  $argList.Add('-ExecutionPolicy')
  $argList.Add('Bypass')
  $argList.Add('-File')
  $argList.Add("`"$EntryScriptPath`"")
  foreach ($a in $ForwardArgs) {
    $argList.Add($a)
  }

  Start-Process -FilePath $psExe -ArgumentList ($argList -join ' ') -Verb RunAs
}

# Resident hidden elevated broker (org PS TUI standard, DDCM reference):
# one UAC consent at [E] starts a minimized self-hidden broker process
# that stays alive; Invoke-ElevatedAction then pipes ops through it
# (plan/result/progress temp files) in THIS window instead of
# relaunching the TUI or spawning per op. Falls back to a one-shot
# hidden worker when no broker is active.
function Start-ElevatedBroker {
  param(
    [Parameter(Mandatory = $true)][string]$EntryScriptPath
  )

  $brokerDir = Join-Path ([IO.Path]::GetTempPath()) ("hebm-broker-" + [Guid]::NewGuid().ToString('N'))
  $null = New-Item -ItemType Directory -Path $brokerDir -Force
  $psExe = (Get-Process -Id $PID).Path
  if (-not $psExe) { $psExe = 'powershell.exe' }
  $argList = '-NoProfile -ExecutionPolicy Bypass -File "' + $EntryScriptPath + '" -ElevatedBroker -BrokerDir "' + $brokerDir + '"'
  try {
    $proc = Start-Process -FilePath $psExe -ArgumentList $argList -Verb RunAs -WindowStyle Minimized -PassThru
  } catch {
    Remove-Item -LiteralPath $brokerDir -Recurse -Force -ErrorAction SilentlyContinue
    throw
  }
  $readyFile = Join-Path $brokerDir 'broker-ready.flag'
  for ($try = 0; $try -lt 240; $try++) {
    if (Test-Path -LiteralPath $readyFile) {
      $script:ElevatedBrokerDir = $brokerDir
      return $true
    }
    if ($proc.HasExited) { break }
    Start-Sleep -Milliseconds 250
    $proc.Refresh()
  }
  try { Set-Content -LiteralPath (Join-Path $brokerDir 'broker-stop.flag') -Value '' } catch { }
  Remove-Item -LiteralPath $brokerDir -Recurse -Force -ErrorAction SilentlyContinue
  return $false
}

function Stop-ElevatedBroker {
  $brokerDir = $null
  try { $brokerDir = [string]$script:ElevatedBrokerDir } catch { }
  if (-not $brokerDir) { return }
  try { Set-Content -LiteralPath (Join-Path $brokerDir 'broker-stop.flag') -Value '' } catch { }
  try { $script:ElevatedBrokerDir = $null } catch { }
}

function Test-ElevatedBrokerActive {
  $brokerDir = $null
  try { $brokerDir = [string]$script:ElevatedBrokerDir } catch { }
  if (-not $brokerDir) { return $false }
  if (-not (Test-Path -LiteralPath (Join-Path $brokerDir 'broker-ready.flag'))) { return $false }
  $pidFile = Join-Path $brokerDir 'broker.pid'
  if (Test-Path -LiteralPath $pidFile) {
    $brokerPid = 0
    try { $brokerPid = [int](Get-Content -LiteralPath $pidFile -Raw) } catch { }
    if ($brokerPid -gt 0 -and -not (Get-Process -Id $brokerPid -ErrorAction SilentlyContinue)) { return $false }
  }
  return $true
}

function Get-ElevatedBrokerDir {
  try { return [string]$script:ElevatedBrokerDir } catch { return '' }
}

# Run one app action elevated through the broker when active, else via
# a one-shot hidden worker. Returns @{ Success; LastResult; OutputTail }.
# Throws when elevation is cancelled or no result comes back.
function Invoke-ElevatedAction {
  param(
    [Parameter(Mandatory = $true)][string]$AppId,
    [Parameter(Mandatory = $true)][string]$ActionId,
    [scriptblock]$ProgressCallback
  )

  $token = [Guid]::NewGuid().ToString('N')
  $plan = @{ App = $AppId; ActionId = $ActionId }

  if (Test-ElevatedBrokerActive) {
    $brokerDir = [string]$script:ElevatedBrokerDir
    $bPlanFile = Join-Path $brokerDir "plan-$token.json"
    $bResultFile = Join-Path $brokerDir "result-$token.json"
    $bProgressFile = Join-Path $brokerDir "progress-$token.jsonl"
    ($plan | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $bPlanFile -Encoding UTF8
    $cmdTmp = Join-Path $brokerDir "cmd-$token.tmp"
    [pscustomobject]@{ Op = 'RunAction'; PlanFile = $bPlanFile; ResultFile = $bResultFile; ProgressFile = $bProgressFile } |
      ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $cmdTmp -Encoding UTF8
    Move-Item -LiteralPath $cmdTmp -Destination (Join-Path $brokerDir 'cmd.json') -Force
    $seenLines = 0
    $drainBrokerProgress = {
      if ($ProgressCallback -and (Test-Path -LiteralPath $bProgressFile)) {
        $lines = @(Get-Content -LiteralPath $bProgressFile -ErrorAction SilentlyContinue)
        for ($li = $seenLines; $li -lt $lines.Count; $li++) {
          try {
            $o = $lines[$li] | ConvertFrom-Json
            $null = & $ProgressCallback ([int]$o.pct) ([string]$o.status) ([string]$o.detail)
          } catch { }
        }
        $seenLines = $lines.Count
      }
    }
    while (-not (Test-Path -LiteralPath $bResultFile)) {
      & $drainBrokerProgress
      if (-not (Test-ElevatedBrokerActive)) { throw 'elevated broker exited before completing the operation' }
      Start-Sleep -Milliseconds 250
    }
    & $drainBrokerProgress
    $bRes = Get-Content -LiteralPath $bResultFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not [bool]$bRes.TransportOk) { throw [string]$bRes.Error }
    $tailRaw = $bRes.OutputTail
    return [pscustomobject]@{ Success = [bool]$bRes.Success; LastResult = [string]$bRes.LastResult; OutputTail = @($tailRaw) }
  }

  # One-shot hidden worker fallback.
  $planFile = Join-Path ([IO.Path]::GetTempPath()) "hebm-elev-plan-$token.json"
  $resultFile = Join-Path ([IO.Path]::GetTempPath()) "hebm-elev-result-$token.json"
  $progressFile = Join-Path ([IO.Path]::GetTempPath()) "hebm-elev-progress-$token.jsonl"
  try {
    ($plan | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $planFile -Encoding UTF8
    $entryScriptPath = Join-Path $scriptRoot 'app.ps1'
    $psExe = (Get-Process -Id $PID).Path
    if (-not $psExe) { $psExe = 'powershell.exe' }
    $argList = '-NoProfile -ExecutionPolicy Bypass -File "' + $entryScriptPath + '" -ElevatedWorker -WorkerOp RunAction -WorkerPlanFile "' + $planFile + '" -WorkerResultFile "' + $resultFile + '" -WorkerProgressFile "' + $progressFile + '"'
    $proc = Start-Process -FilePath $psExe -ArgumentList $argList -Verb RunAs -WindowStyle Minimized -PassThru
    $seenLines = 0
    $drainProgress = {
      if ($ProgressCallback -and (Test-Path -LiteralPath $progressFile)) {
        $lines = @(Get-Content -LiteralPath $progressFile -ErrorAction SilentlyContinue)
        for ($li = $seenLines; $li -lt $lines.Count; $li++) {
          try {
            $o = $lines[$li] | ConvertFrom-Json
            $null = & $ProgressCallback ([int]$o.pct) ([string]$o.status) ([string]$o.detail)
          } catch { }
        }
        $seenLines = $lines.Count
      }
    }
    while (-not $proc.HasExited) {
      & $drainProgress
      Start-Sleep -Milliseconds 250
      $proc.Refresh()
    }
    & $drainProgress
    if (-not (Test-Path -LiteralPath $resultFile)) {
      throw "elevated worker produced no result (exit $($proc.ExitCode))"
    }
    $res = Get-Content -LiteralPath $resultFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not [bool]$res.TransportOk) { throw [string]$res.Error }
    $tailRaw = $res.OutputTail
    return [pscustomobject]@{ Success = [bool]$res.Success; LastResult = [string]$res.LastResult; OutputTail = @($tailRaw) }
  } finally {
    if (Test-Path -LiteralPath $planFile) { Remove-Item -LiteralPath $planFile -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $resultFile) { Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $progressFile) { Remove-Item -LiteralPath $progressFile -Force -ErrorAction SilentlyContinue }
  }
}
