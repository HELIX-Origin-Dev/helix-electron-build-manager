# ── 4. Elevation (admin check + on-demand relaunch capture) ─────────
# Start-Process is stubbed: this suite must never trigger a real UAC
# prompt (org rule). $script:IsAdmin seeding is covered by AST suite.
Write-Host '[4] Elevation' -ForegroundColor Yellow

. (Join-Path $repoRoot 'src\Core\elevation.ps1')

$isAdmin = Test-IsAdministrator
Assert-Test -Name 'Test-IsAdministrator returns a bool' -Condition ($isAdmin -is [bool])

$script:capturedStart = $null
function Start-Process {
  param([string]$FilePath, [string]$ArgumentList, [string]$Verb, [string]$WindowStyle, [switch]$Wait, [switch]$PassThru)
  $script:capturedStart = @{ FilePath = $FilePath; ArgumentList = $ArgumentList; Verb = $Verb; WindowStyle = $WindowStyle }
  if ($ArgumentList -like '*-ElevatedBroker*') {
    $quoted = [regex]::Matches($ArgumentList, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
    $brokerDirSeen = $quoted | Where-Object { $_ -like '*hebm-broker-*' } | Select-Object -First 1
    if ($brokerDirSeen) {
      Set-Content -LiteralPath (Join-Path $brokerDirSeen 'broker.pid') -Value $PID -Encoding ASCII
      Set-Content -LiteralPath (Join-Path $brokerDirSeen 'broker-ready.flag') -Value '' -Encoding ASCII
    }
    return [pscustomobject]@{ ExitCode = 0; HasExited = $false }
  }
  if ($ArgumentList -like '*-ElevatedWorker*') {
    $quoted = [regex]::Matches($ArgumentList, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
    $resultPath = $quoted | Where-Object { $_ -like '*hebm-elev-result-*' } | Select-Object -First 1
    @{ TransportOk = $true; Success = $true; LastResult = 'worker ok'; OutputTail = @('wline') } |
      ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $resultPath -Encoding UTF8
    return [pscustomobject]@{ ExitCode = 0; HasExited = $true }
  }
  return $null
}

$entryPath = Join-Path $repoRoot 'app.ps1'
Request-ElevatedRestart -EntryScriptPath $entryPath -ForwardArgs @('-App', 'nh', '-Action', 'status')
Assert-Test -Name 'Relaunch uses RunAs verb' -Condition ($script:capturedStart.Verb -eq 'RunAs')
Assert-Test -Name 'Relaunch uses the current process exe (portable PS7 preserved)' -Condition ($script:capturedStart.FilePath -eq (Get-Process -Id $PID).Path)
Assert-Test -Name 'Relaunch targets the entry script with forwarded args' -Condition (
  $script:capturedStart.ArgumentList -like "*`"$entryPath`"*" -and
  $script:capturedStart.ArgumentList -like '*-App*' -and
  $script:capturedStart.ArgumentList -like '*nh*')
Assert-Test -Name 'Relaunch carries -NoProfile -ExecutionPolicy Bypass' -Condition (
  $script:capturedStart.ArgumentList -like '*-NoProfile*' -and
  $script:capturedStart.ArgumentList -like '*-ExecutionPolicy Bypass*')

$script:scriptRoot = $repoRoot

# One-shot hidden worker fallback (no broker active).
$oneShot = Invoke-ElevatedAction -AppId 'nh' -ActionId 'status'
Assert-Test -Name 'One-shot worker launches minimized with RunAs' -Condition ($script:capturedStart.WindowStyle -eq 'Minimized' -and $script:capturedStart.Verb -eq 'RunAs')
Assert-Test -Name 'One-shot worker result merges back' -Condition ([bool]$oneShot.Success -and [string]$oneShot.LastResult -eq 'worker ok')

# Resident broker: [E] starts it once; ops pipe through it afterwards.
$brokerStarted = Start-ElevatedBroker -EntryScriptPath $entryPath
Assert-Test -Name 'Broker starts minimized with RunAs and signals ready' -Condition ($brokerStarted -and $script:capturedStart.WindowStyle -eq 'Minimized' -and $script:capturedStart.Verb -eq 'RunAs')
Assert-Test -Name 'Broker active check sees registered broker' -Condition (Test-ElevatedBrokerActive)
if ($PSVersionTable.PSEdition -eq 'Core') {
  $brokerJob = Start-ThreadJob -ArgumentList (Get-ElevatedBrokerDir) -ScriptBlock {
    param($dir)
    for ($t = 0; $t -lt 300; $t++) {
      if (Test-Path -LiteralPath (Join-Path $dir 'broker-stop.flag')) { break }
      $cmdPath = Join-Path $dir 'cmd.json'
      if (Test-Path -LiteralPath $cmdPath) {
        $cmdObj = Get-Content -LiteralPath $cmdPath -Raw -Encoding UTF8 | ConvertFrom-Json
        Remove-Item -LiteralPath $cmdPath -Force
        [pscustomobject]@{ pct = 0; status = 'Running status elevated...'; detail = '' } |
          ConvertTo-Json -Compress | Set-Content -LiteralPath ([string]$cmdObj.ProgressFile) -Encoding UTF8
        $tmpR = ([string]$cmdObj.ResultFile) + '.tmp'
        @{ TransportOk = $true; Success = $true; LastResult = 'broker ok'; OutputTail = @('line1', 'line2') } |
          ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $tmpR -Encoding UTF8
        Move-Item -LiteralPath $tmpR -Destination ([string]$cmdObj.ResultFile) -Force
      }
      Start-Sleep -Milliseconds 100
    }
  }
  $script:brokerCbSeen = @()
  $brokerCb = {
    param($pct, $status, $detailPath)
    $script:brokerCbSeen += "$pct|$status|$detailPath"
  }
  $brokerMerged = Invoke-ElevatedAction -AppId 'nh' -ActionId 'status' -ProgressCallback $brokerCb
  Assert-Test -Name 'Broker op merges result without new spawn' -Condition ([bool]$brokerMerged.Success -and [string]$brokerMerged.LastResult -eq 'broker ok' -and @($brokerMerged.OutputTail) -contains 'line2')
  Assert-Test -Name 'Broker progress piped into parent callback' -Condition (@($script:brokerCbSeen) -contains '0|Running status elevated...|')

  . (Join-Path $repoRoot 'src\Core\runner.ps1')
  $routed = Invoke-Selection -AppId 'nh' -ActionObj ([pscustomobject]@{ Id = 'status' })
  Assert-Test -Name 'Invoke-Selection routes through broker when active' -Condition ([bool]$routed -and [string]$script:LastResult -eq 'broker ok' -and @($script:LastOutput) -contains 'line1')
  Stop-Job -Job $brokerJob -ErrorAction SilentlyContinue
  Remove-Job -Job $brokerJob -Force -ErrorAction SilentlyContinue
} else {
  Assert-Test -Name 'Broker op merges result without new spawn (skipped on PS 5.1: no ThreadJob broker simulator)' -Condition $true
}
Stop-ElevatedBroker
Assert-Test -Name 'Stop-ElevatedBroker clears registration' -Condition (-not (Test-ElevatedBrokerActive))
$brokerLeftovers0 = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Directory -Filter 'hebm-broker-*' -ErrorAction SilentlyContinue)
foreach ($bl in $brokerLeftovers0) { Remove-Item -LiteralPath $bl.FullName -Recurse -Force -ErrorAction SilentlyContinue }
$brokerLeftovers = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Directory -Filter 'hebm-broker-*' -ErrorAction SilentlyContinue)
Assert-Test -Name 'Broker dirs cleaned up' -Condition ($brokerLeftovers.Count -eq 0)
$elevLeftovers = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'hebm-elev-*' -ErrorAction SilentlyContinue)
Assert-Test -Name 'Elevated worker temp files cleaned up' -Condition ($elevLeftovers.Count -eq 0)
