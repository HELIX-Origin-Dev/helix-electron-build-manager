<#
.SYNOPSIS
    HELIX Electron Build Manager — three-pane TUI + CLI for building, packaging, signing,
    checking and testing all HELIX Electron apps (LZ Launcher, NH Reader,
    R34V Player) from the org root.

.DESCRIPTION
    Interactive mode (no parameters, real console): shared HELIX three-pane
    design — cyan title bar, ACTIONS menu pane on the left, DETAILS & STATUS
    pane on the right, a wide CONSOLE pane underneath streaming live output,
    and the hint footer below that. Pick an app (or All apps) in the main
    menu, then an action in the submenu; running commands stream into the
    CONSOLE pane and their tail stays visible there afterwards.

    CLI mode: pass -App and -Action to run one action directly (scripting,
    CI-style local runs, the app.cmd wrapper).

    Paths live in config\app.ini ([paths] OrgRoot /
    Makensis / Osslsigncode / NsisPluginDir) so they can be changed
    without editing code. Precedence: process env > ini > defaults.
    Tool env vars are set from the ini only when unset AND the path
    exists (MAKENSIS / OSSLSIGNCODE / NSIS_PLUGIN_DIR).
    CSC auto-resolves from %WINDIR%\Microsoft.NET\Framework64\v4.0.30319.
    Signing env comes from the org signing folder: [signing] in the
    ini points at signing\.env, whose WINDOWS_CERTIFICATE(_PASSWORD)
    values map to HELIX_CODESIGN_PFX/PASSWORD for this process only
    (values never printed; explicit process env still wins).

.PARAMETER App
    lz | nh | r34v | all. Enables CLI mode when combined with -Action.

.PARAMETER Action
    build | package | sign | typecheck | lint | cdp | dev | clean | status

.PARAMETER List
    Print the app/action catalog and exit (headless).

.PARAMETER Json
    With -List, emit the catalog as JSON.

.EXAMPLE
    .\app.ps1
    Launches the interactive three-pane TUI.

.EXAMPLE
    pwsh -File .\app.ps1 -App nh -Action package
    Builds + packages + installer for NH Reader.

.EXAMPLE
    pwsh -File .\app.ps1 -App all -Action sign
    Signed-package every app sequentially (needs cert env).
#>
[CmdletBinding()]
param(
    [string]$App = '',
    [string]$Action = '',
    [switch]$List,
    [switch]$Json,
    [switch]$ElevatedWorker,
    [string]$WorkerOp = '',
    [string]$WorkerPlanFile = '',
    [string]$WorkerResultFile = '',
    [string]$WorkerProgressFile = '',
    [switch]$ElevatedBroker,
    [string]$BrokerDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# Native commands (node/git) write progress to stderr; never let that
# terminate a lane under Stop — exit codes are read explicitly instead.
try { $PSNativeCommandUseErrorActionPreference = $false } catch { }

try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$scriptRoot = $PSScriptRoot
if (-not $scriptRoot -and $PSCommandPath) { $scriptRoot = Split-Path -Parent $PSCommandPath }

# ── Modules (split by function, flat beside this entry; backup of the
# pre-split monolith is in backup/) ──
. (Join-Path $scriptRoot 'src\Core\elevation.ps1')
$script:IsAdmin = Test-IsAdministrator
. (Join-Path $scriptRoot 'src\Core\config.ps1')
. (Join-Path $scriptRoot 'src\Core\status.ps1')
. (Join-Path $scriptRoot 'src\Core\runner.ps1')
. (Join-Path $scriptRoot 'src\UI\frame.ps1')
if ($ElevatedBroker) {
    # Resident hidden broker (separate minimized process): hide own
    # console, signal ready, then loop taking RunAction ops from
    # cmd.json in the broker dir — each op runs Invoke-Selection
    # elevated with progress piped (JSONL) to the parent and the
    # merged result (LastResult + output tail) written back.
  try {
    if (-not ('HelixWin32.ConsoleWindow' -as [type])) {
      Add-Type -Namespace HelixWin32 -Name ConsoleWindow -MemberDefinition '
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
      '
    }
    $workerHwnd = [HelixWin32.ConsoleWindow]::GetConsoleWindow()
    if ($workerHwnd -ne [IntPtr]::Zero) { $null = [HelixWin32.ConsoleWindow]::ShowWindow($workerHwnd, 0) }
  } catch { }
    $null = New-Item -ItemType Directory -Path $BrokerDir -Force
    Set-Content -LiteralPath (Join-Path $BrokerDir 'broker.pid') -Value $PID -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $BrokerDir 'broker-ready.flag') -Value '' -Encoding ASCII
    $script:AppMgrInElevatedWorker = $true
    $stopFile = Join-Path $BrokerDir 'broker-stop.flag'
    $cmdFile = Join-Path $BrokerDir 'cmd.json'
    while (-not (Test-Path -LiteralPath $stopFile)) {
        if (Test-Path -LiteralPath $cmdFile) {
            $cmd = $null
            $cmdResultObj = $null
            try {
                $cmd = Get-Content -LiteralPath $cmdFile -Raw -Encoding UTF8 | ConvertFrom-Json
                Remove-Item -LiteralPath $cmdFile -Force -ErrorAction SilentlyContinue
                $brokerPlan = Get-Content -LiteralPath ([string]$cmd.PlanFile) -Raw -Encoding UTF8 | ConvertFrom-Json
                $brokerProgressPath = [string]$cmd.ProgressFile
                [pscustomobject]@{ pct = 0; status = "Running $([string]$brokerPlan.ActionId) elevated..."; detail = '' } |
                    ConvertTo-Json -Compress | Set-Content -LiteralPath $brokerProgressPath -Encoding UTF8
                $brokerActionObj = @($script:Actions | Where-Object { [string]$_.Id -eq [string]$brokerPlan.ActionId } | Select-Object -First 1)
                if ($brokerActionObj.Count -eq 0) { throw "unknown action id '$($brokerPlan.ActionId)'" }
                $brokerOk = Invoke-Selection -AppId ([string]$brokerPlan.App) -ActionObj $brokerActionObj[0]
                [pscustomobject]@{ pct = 100; status = 'Worker done'; detail = '' } |
                    ConvertTo-Json -Compress | Add-Content -LiteralPath $brokerProgressPath -Encoding UTF8
                $cmdResultObj = [pscustomobject]@{ TransportOk = $true; Success = [bool]$brokerOk; LastResult = [string]$script:LastResult; OutputTail = @($script:LastOutput) }
            } catch {
                $cmdResultObj = [pscustomobject]@{ TransportOk = $false; Success = $false; LastResult = "Elevation worker failed: $($_.Exception.Message)"; OutputTail = @(); Error = $_.Exception.Message }
            }
            if ($null -ne $cmd) {
                try {
                    $tmpResult = ([string]$cmd.ResultFile) + '.tmp'
                    $cmdResultObj | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tmpResult -Encoding UTF8
                    Move-Item -LiteralPath $tmpResult -Destination ([string]$cmd.ResultFile) -Force
                } catch { }
            }
        }
        Start-Sleep -Milliseconds 200
    }
    exit 0
}

if ($ElevatedWorker) {
    # One-shot hidden worker: hide own console, run one RunAction op
    # elevated, pipe progress (JSONL) + result (JSON) to the parent.
  try {
    if (-not ('HelixWin32.ConsoleWindow' -as [type])) {
      Add-Type -Namespace HelixWin32 -Name ConsoleWindow -MemberDefinition '
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
      '
    }
    $workerHwnd = [HelixWin32.ConsoleWindow]::GetConsoleWindow()
    if ($workerHwnd -ne [IntPtr]::Zero) { $null = [HelixWin32.ConsoleWindow]::ShowWindow($workerHwnd, 0) }
  } catch { }
    $script:AppMgrInElevatedWorker = $true
    $workerResultObj = $null
    try {
        if ($WorkerProgressFile) {
            [pscustomobject]@{ pct = 0; status = "Running $WorkerOp elevated..."; detail = '' } |
                ConvertTo-Json -Compress | Set-Content -LiteralPath $WorkerProgressFile -Encoding UTF8
        }
        $workerPlan = Get-Content -LiteralPath $WorkerPlanFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $workerActionObj = @($script:Actions | Where-Object { [string]$_.Id -eq [string]$workerPlan.ActionId } | Select-Object -First 1)
        if ($workerActionObj.Count -eq 0) { throw "unknown action id '$($workerPlan.ActionId)'" }
        $workerOk = Invoke-Selection -AppId ([string]$workerPlan.App) -ActionObj $workerActionObj[0]
        if ($WorkerProgressFile) {
            [pscustomobject]@{ pct = 100; status = 'Worker done'; detail = '' } |
                ConvertTo-Json -Compress | Add-Content -LiteralPath $WorkerProgressFile -Encoding UTF8
        }
        $workerResultObj = [pscustomobject]@{ TransportOk = $true; Success = [bool]$workerOk; LastResult = [string]$script:LastResult; OutputTail = @($script:LastOutput) }
    } catch {
        $workerResultObj = [pscustomobject]@{ TransportOk = $false; Success = $false; LastResult = "Elevation worker failed: $($_.Exception.Message)"; OutputTail = @(); Error = $_.Exception.Message }
    }
    $workerResultObj | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $WorkerResultFile -Encoding UTF8
    exit $(if ([bool]$workerResultObj.Success) { 0 } else { 1 })
}

# ── Headless modes ─────────────────────────────────────────────────────────────
if ($List) {
    if ($Json) {
        $catalog = [pscustomobject]@{
            apps = @($script:Apps | ForEach-Object { [pscustomobject]@{ id = $_.Id; name = $_.Name; slug = $_.Slug; version = (Get-AppVersion $_); path = "repos/$($_.Slug)" } })
            actions = @($script:Actions | ForEach-Object { [pscustomobject]@{ id = $_.Id; label = $_.Label; args = $_.Args; confirm = $_.Confirm; needsSign = $_.NeedsSign } })
            env = [pscustomobject]@{
                MAKENSIS = [Environment]::GetEnvironmentVariable('MAKENSIS', 'Process')
                OSSLSIGNCODE = [Environment]::GetEnvironmentVariable('OSSLSIGNCODE', 'Process')
                NSIS_PLUGIN_DIR = [Environment]::GetEnvironmentVariable('NSIS_PLUGIN_DIR', 'Process')
                signReady = (Test-SignReady)
            }
        }
        $catalog | ConvertTo-Json -Depth 5
    } else {
        Write-Host 'HELIX Electron Build Manager — catalog'
        Write-Host ''
        foreach ($a in $script:Apps) { Write-Host "  app $($a.Id.PadRight(5)) $($a.Name) [$($a.Slug)] v$(Get-AppVersion $a)" }
        Write-Host ''
        foreach ($act in $script:Actions) { Write-Host "  $($act.Id.PadRight(10)) $($act.Label)  -> node $($act.Args -join ' ')" }
        Write-Host ''
        Write-Host 'Env:'
        Get-EnvSummary | ForEach-Object { Write-Host $_ }
    }
    exit 0
}

if ($App -or $Action) {
    $appObj = Resolve-App $App
    $actObj = $script:Actions | Where-Object { $_.Id -eq $Action } | Select-Object -First 1
    if (-not $App -or $appObj.Count -eq 0 -or -not $actObj) {
        Write-Host "Usage: app.ps1 -App <lz|nh|r34v|all> -Action <$(($script:Actions | ForEach-Object { $_.Id }) -join '|')>"
        exit 2
    }
    $ok = Invoke-Selection $App $actObj
    if ($actObj.Id -eq 'status') { $script:LastOutput | ForEach-Object { Write-Host $_ } }
    Write-Host "[appmanager] $script:LastResult"
    exit ($(if ($ok) { 0 } else { 1 }))
}

if ([Console]::IsInputRedirected) {
    Write-Host 'Interactive TUI requires a real console. Use -List, or -App/-Action for headless runs.'
    exit 2
}

# No auto-maximize (user preference, all HELIX TUIs, 2026-12-17): the
# layout reads the actual terminal size every frame and fits terminal
# or cmd windows as-is; forcing maximize only locks the user's display
# config. Manual resizes are handled by the size-change check + settle
# wait in the loop below.
# Hide the cursor for the TUI's lifetime: absolute-positioned writes
# otherwise leave a blinking block teleporting around the panes on
# every poll (visible flicker). Restored on every exit path below.
try { [Console]::CursorVisible = $false } catch { }

$glyphs = Get-TuiGlyphs
$view = 'apps'
$appCursor = 0
$actionCursor = 0
$selectedAppId = 'all'
$pendingAction = $null
$script:LastLogPath = ''
$script:LastErrLogPath = ''
# Content-only refresh state (entry-owned; frame.ps1 helpers are stateless):
# frames are drawn once per view+size ($drawnView/$drawnW/$drawnH), then
# navigation rewrites only interior rows whose text changed ($prev*).
$frameDrawn = $false
$drawnView = ''
$drawnW = 0
$drawnH = 0
$prevLeft = @()
$prevRight = @()
$prevConsole = @()
$prevBottomRight = ''

try {
while ($true) {
    $size = Get-TuiSize
    # Resize invalidates the cached frame: wait for the new size to
    # settle, then force exactly one full redraw at the settled size.
    if ($frameDrawn -and ($size.Width -ne $drawnW -or $size.Height -ne $drawnH)) {
        $size = Wait-TuiSizeStable
        $frameDrawn = $false
    }
    if ($size.Width -lt 60 -or $size.Height -lt 18) {
        Clear-Host
        Write-Host 'Terminal too small (minimum 60x18). Resize and press any key.'
        $null = [Console]::ReadKey($true)
        $frameDrawn = $false
        continue
    }

    # Outer margin: every element (title bar, both upper panes, console,
    # bottom bar) aligns to the same content column, inset 1 from the
    # window edges so nothing rides the console edge.
    $marginX = 1
    $contentX = $marginX
    $contentW = [Math]::Max(10, $size.Width - (2 * $marginX))
    $listWidth = [Math]::Max(28, [int]($contentW * 0.38))
    $detailWidth = $contentW - $listWidth - 1
    $layout = Get-PaneLayout $size.Height
    $paneHeight = $layout.UpperH

    $privText = if ($script:IsAdmin) { 'ADMIN' } elseif (Test-ElevatedBrokerActive) { 'WORKER' } else { 'STANDARD' }
    $envText = "PS $($PSVersionTable.PSVersion.Major).$($PSVersionTable.PSVersion.Minor) | $privText"
    $elevHint = if (-not $script:IsAdmin -and -not (Test-ElevatedBrokerActive)) { '[E] Elevate Admin  ' } else { '' }
    $appsHint = "[Up/Dn] Navigate  [Enter] Actions  ${elevHint}[Q] Quit"

    if ($view -eq 'apps') {
        $menu = @([pscustomobject]@{ Id = 'all'; Label = 'All apps' })
        foreach ($a in $script:Apps) { $menu += [pscustomobject]@{ Id = $a.Id; Label = "$($a.Name) (v$(Get-AppVersion $a))" } }
        if ($appCursor -ge $menu.Count) { $appCursor = $menu.Count - 1 }
        if ($appCursor -lt 0) { $appCursor = 0 }
        $visible = @()
        for ($i = 0; $i -lt $menu.Count; $i++) {
            $mark = if ($i -eq $appCursor) { '> ' } else { '  ' }
            $visible += "$mark$($menu[$i].Label)"
        }
        $sel = $menu[$appCursor]
        $detail = @('Select an app — Enter opens its actions.', '')
        if ($sel.Id -eq 'all') {
            foreach ($a in $script:Apps) { $detail += (Get-AppStatusCached $a); $detail += '' }
        } else {
            $detail += (Get-AppStatusCached ($script:Apps | Where-Object { $_.Id -eq $sel.Id } | Select-Object -First 1))
        }
        $detail += 'Tool environment:'
        $detail += (Get-EnvSummary)
        if ($script:LastResult) { $detail += ''; $detail += "Last run: $($script:LastResult)" }
        if ($script:LastLogPath) { $detail += "Full log: $($script:LastLogPath)"; $detail += "Error log: $($script:LastErrLogPath)" }
        $detail = @(Wrap-TextLines -Lines $detail -Width ([Math]::Max(10, $detailWidth - 4)))
        # Frame drawn once per view+size; navigation updates only the
        # interior rows that changed (menu cursor, details, bottom-bar
        # context). Details/console text is inset 1 from the borders.
        $needsFull = (-not $frameDrawn) -or ($drawnView -ne 'apps') -or ($size.Width -ne $drawnW) -or ($size.Height -ne $drawnH)
        if ($needsFull) {
            Clear-Host
            Write-TitleBar -Text 'HEBM' -RightText $envText -Width $contentW -Glyphs $glyphs -Left $contentX
            Write-FrameBox -Title 'APPS' -Lines $visible -Width $listWidth -Height $paneHeight -Left $contentX -Glyphs $glyphs -BorderColor ([ConsoleColor]::Cyan) -Inset 1 -Colorize
            Write-FrameBox -Title 'DETAILS & STATUS' -Lines $detail -Width $detailWidth -Height $paneHeight -Left ($contentX + $listWidth + 1) -Glyphs $glyphs -BorderColor ([ConsoleColor]::Gray) -Inset 1 -Colorize
            Write-ConsolePane -Lines $script:LastOutput -Width $contentW -Top $layout.ConsoleTop -Height $layout.ConsoleH -Title 'CONSOLE' -Glyphs $glyphs -Inset 1 -Left $contentX -Colorize
            Write-BottomBar -LeftText $appsHint -RightText $sel.Label -Width $contentW -Height $size.Height -Glyphs $glyphs -Left $contentX
            $prevLeft = @(Get-DisplayedRows -Lines $visible -InnerH ([Math]::Max(0, $paneHeight - 2)) -Mode 'Start')
            $prevRight = @(Get-DisplayedRows -Lines $detail -InnerH ([Math]::Max(0, $paneHeight - 2)) -Mode 'Start')
            $prevConsole = @(Get-DisplayedRows -Lines $script:LastOutput -InnerH ([Math]::Max(0, $layout.ConsoleH - 2)) -Mode 'End' -Placeholder '(no output yet — run an action)')
            $prevBottomRight = $sel.Label
            $frameDrawn = $true; $drawnView = 'apps'; $drawnW = $size.Width; $drawnH = $size.Height
        } else {
            $prevLeft = @(Update-BoxContent -Lines $visible -Width $listWidth -TopRow 3 -Height $paneHeight -Left $contentX -Mode 'Start' -PrevLines $prevLeft -Inset 1 -Colorize)
            $prevRight = @(Update-BoxContent -Lines $detail -Width $detailWidth -TopRow 3 -Height $paneHeight -Left ($contentX + $listWidth + 1) -Mode 'Start' -PrevLines $prevRight -Inset 1 -Colorize)
            $prevConsole = @(Update-BoxContent -Lines $script:LastOutput -Width $contentW -TopRow $layout.ConsoleTop -Height $layout.ConsoleH -Left $contentX -Mode 'End' -Placeholder '(no output yet — run an action)' -PrevLines $prevConsole -Inset 1 -Colorize)
            if ($sel.Label -ne $prevBottomRight) {
                Update-BottomBarText -LeftText $appsHint -RightText $sel.Label -Width $contentW -Height $size.Height -Left $contentX
                $prevBottomRight = $sel.Label
            }
        }

        $key = [Console]::ReadKey($true)
        switch ($key.Key) {
            ([ConsoleKey]::UpArrow)   { $appCursor = [Math]::Max(0, $appCursor - 1) }
            ([ConsoleKey]::DownArrow) { $appCursor = [Math]::Min($menu.Count - 1, $appCursor + 1) }
            ([ConsoleKey]::Enter) {
                $selectedAppId = $menu[$appCursor].Id; $actionCursor = 0; $pendingAction = $null; $view = 'actions'
            }
            ([ConsoleKey]::Escape) { Stop-ElevatedBroker; try { [Console]::CursorVisible = $true } catch { }; Clear-Host; return }
            ([ConsoleKey]::E) {
                # Start the resident hidden elevated broker from this
                # stateless dashboard (one UAC consent; later actions pipe
                # through it in this window instead of relaunching).
                if (-not $script:IsAdmin -and -not (Test-ElevatedBrokerActive)) {
                    try {
                        if (Start-ElevatedBroker -EntryScriptPath (Join-Path $scriptRoot 'app.ps1')) {
                            $frameDrawn = $false
                            $script:LastResult = 'Elevated worker active (hidden broker).'
                        } else {
                            $script:LastResult = 'Elevation cancelled or failed: broker did not signal ready (UAC declined or timed out).'
                        }
                    } catch {
                        $script:LastResult = "Elevation cancelled or failed: $($_.Exception.Message)"
                    }
                }
            }
            default { if ($key.KeyChar -in @('q', 'Q')) { Stop-ElevatedBroker; try { [Console]::CursorVisible = $true } catch { }; Clear-Host; return } }
        }
        continue
    }

    # Actions view
    $selApp = Resolve-App $selectedAppId
    $appLabel = if ($selectedAppId -eq 'all') { 'All apps' } else { ($selApp | Select-Object -First 1).Name }
    if ($actionCursor -ge $script:Actions.Count) { $actionCursor = $script:Actions.Count - 1 }
    if ($actionCursor -lt 0) { $actionCursor = 0 }
    $visible = @()
    for ($i = 0; $i -lt $script:Actions.Count; $i++) {
        $mark = if ($i -eq $actionCursor) { '> ' } else { '  ' }
        $visible += "$mark$($script:Actions[$i].Label)"
    }
    $act = $script:Actions[$actionCursor]
    $detail = @(
        "App: $appLabel",
        "Action: $($act.Label)",
        '',
        "Command: node $($act.Args -join ' ')",
        '',
        $act.Desc,
        ''
    )
    if ($act.NeedsSign) {
        $detail += "Signing env: $(if (Test-SignReady) { 'READY' } else { 'MISSING (HELIX_CODESIGN_PFX/PASSWORD)' })"
        $detail += ''
    }
    if ($script:LastResult) { $detail += "Last run: $($script:LastResult)"; $detail += '' }
    if ($script:LastOutput.Count -gt 0) { $detail += '(output tail in CONSOLE pane below)' }
    if ($script:LastLogPath) { $detail += "Full log: $($script:LastLogPath)"; $detail += "Error log: $($script:LastErrLogPath)" }
    $detail = @(Wrap-TextLines -Lines $detail -Width ([Math]::Max(10, $detailWidth - 4)))
    $actionViewKey = "actions|$selectedAppId"
    $needsFull = (-not $frameDrawn) -or ($drawnView -ne $actionViewKey) -or ($size.Width -ne $drawnW) -or ($size.Height -ne $drawnH)
    if ($needsFull) {
        Clear-Host
        Write-TitleBar -Text 'HEBM' -RightText $envText -Width $contentW -Glyphs $glyphs -Left $contentX
        Write-FrameBox -Title $appLabel.ToUpper() -Lines $visible -Width $listWidth -Height $paneHeight -Left $contentX -Glyphs $glyphs -BorderColor ([ConsoleColor]::Cyan) -Inset 1 -Colorize
        Write-FrameBox -Title 'DETAILS & STATUS' -Lines $detail -Width $detailWidth -Height $paneHeight -Left ($contentX + $listWidth + 1) -Glyphs $glyphs -BorderColor ([ConsoleColor]::Gray) -Inset 1 -Colorize
        Write-ConsolePane -Lines $script:LastOutput -Width $contentW -Top $layout.ConsoleTop -Height $layout.ConsoleH -Title 'CONSOLE' -Glyphs $glyphs -Inset 1 -Left $contentX -Colorize
        Write-BottomBar -LeftText '[Up/Dn] Navigate  [Enter] Run  [Esc] Back  [Q] Quit' -RightText $appLabel -Width $contentW -Height $size.Height -Glyphs $glyphs -Left $contentX
        $prevLeft = @(Get-DisplayedRows -Lines $visible -InnerH ([Math]::Max(0, $paneHeight - 2)) -Mode 'Start')
        $prevRight = @(Get-DisplayedRows -Lines $detail -InnerH ([Math]::Max(0, $paneHeight - 2)) -Mode 'Start')
        $prevConsole = @(Get-DisplayedRows -Lines $script:LastOutput -InnerH ([Math]::Max(0, $layout.ConsoleH - 2)) -Mode 'End' -Placeholder '(no output yet — run an action)')
        $prevBottomRight = $appLabel
        $frameDrawn = $true; $drawnView = $actionViewKey; $drawnW = $size.Width; $drawnH = $size.Height
    } else {
        $prevLeft = @(Update-BoxContent -Lines $visible -Width $listWidth -TopRow 3 -Height $paneHeight -Left $contentX -Mode 'Start' -PrevLines $prevLeft -Inset 1 -Colorize)
        $prevRight = @(Update-BoxContent -Lines $detail -Width $detailWidth -TopRow 3 -Height $paneHeight -Left ($contentX + $listWidth + 1) -Mode 'Start' -PrevLines $prevRight -Inset 1 -Colorize)
        $prevConsole = @(Update-BoxContent -Lines $script:LastOutput -Width $contentW -TopRow $layout.ConsoleTop -Height $layout.ConsoleH -Left $contentX -Mode 'End' -Placeholder '(no output yet — run an action)' -PrevLines $prevConsole -Inset 1 -Colorize)
        if ($appLabel -ne $prevBottomRight) {
            Update-BottomBarText -LeftText '[Up/Dn] Navigate  [Enter] Run  [Esc] Back  [Q] Quit' -RightText $appLabel -Width $contentW -Height $size.Height -Left $contentX
            $prevBottomRight = $appLabel
        }
    }

    $key = [Console]::ReadKey($true)
    switch ($key.Key) {
        ([ConsoleKey]::UpArrow)   { $actionCursor = [Math]::Max(0, $actionCursor - 1) }
        ([ConsoleKey]::DownArrow) { $actionCursor = [Math]::Min($script:Actions.Count - 1, $actionCursor + 1) }
        ([ConsoleKey]::Escape)    { $view = 'apps' }
        ([ConsoleKey]::Enter) {
            # Selection IS the choice: Enter runs immediately, no prompt.
            $pendingAction = $act
            $view = 'run'
        }
        default { if ($key.KeyChar -in @('q', 'Q')) { try { [Console]::CursorVisible = $true } catch { }; Clear-Host; return } }
    }
    if ($view -ne 'run') { continue }

    # Run view: stream into the CONSOLE pane (poll child output files,
    # redraw the three-pane frame), then return with tail captured.
    $runTargets = Resolve-App $selectedAppId
    foreach ($target in $runTargets) {
        $targetDir = Join-Path $orgRoot (Join-Path 'repos' $target.Slug)
        if (-not (Test-Path -LiteralPath (Join-Path $targetDir 'scripts/build/all.mjs'))) {
            $script:LastOutput = @("Repo not found or incomplete: $targetDir")
            $script:LastResult = 'blocked: repo missing'
            continue
        }
        if ($pendingAction.Id -eq 'status') {
            $script:LastOutput = @(Get-AppStatus $target)
            $script:LastResult = 'status shown (read-only)'
            continue
        }
        if ($pendingAction.NeedsSign -and -not (Test-SignReady)) {
            $script:LastOutput = @(
                'SIGNING NOT CONFIGURED — set once in your user environment:',
                '  setx HELIX_CODESIGN_PFX "path\to\cert.pfx"',
                '  setx HELIX_CODESIGN_PASSWORD "********"',
                'then reopen the terminal. Nothing was built.'
            )
            $script:LastResult = 'blocked: signing env missing'
            continue
        }
        # Broker route: with the resident hidden elevated broker active,
        # the action runs elevated there and merges back here (progress
        # piped into this window's console pane; tail shown on return).
        if ((Get-Command Test-ElevatedBrokerActive -ErrorAction SilentlyContinue) -and (Test-ElevatedBrokerActive)) {
            Clear-Host
            Write-TitleBar -Text "HEBM — RUNNING $($target.Name) / $($pendingAction.Label)" -RightText '' -Width $contentW -Glyphs $glyphs -Left $contentX
            Write-FrameBox -Title $appLabel.ToUpper() -Lines $visible -Width $listWidth -Height $paneHeight -Left $contentX -Glyphs $glyphs -BorderColor ([ConsoleColor]::Cyan) -Inset 1 -Colorize
            Write-FrameBox -Title 'DETAILS & STATUS' -Lines $detail -Width $detailWidth -Height $paneHeight -Left ($contentX + $listWidth + 1) -Glyphs $glyphs -BorderColor ([ConsoleColor]::Gray) -Inset 1 -Colorize
            Write-ConsolePane -Lines @() -Width $contentW -Top $layout.ConsoleTop -Height $layout.ConsoleH -Title "CONSOLE — RUNNING $($target.Name) (ELEVATED WORKER)" -Glyphs $glyphs -Inset 1 -Left $contentX -Colorize
            Write-BottomBar -LeftText 'Running via elevated worker... (Ctrl+C aborts the whole TUI)' -RightText "$($target.Name) / $($pendingAction.Label)" -Width $contentW -Height $size.Height -Glyphs $glyphs -Left $contentX
            $frameDrawn = $true; $drawnView = 'run'; $drawnW = $size.Width; $drawnH = $size.Height
            $script:BrokerLines = @(); $script:BrokerPrev = @()
            $brokerCb = {
                param($pct, $status, $detailPath)
                $script:BrokerLines += [string]$status
                $script:BrokerPrev = @(Update-BoxContent -Lines $script:BrokerLines -Width $contentW -TopRow $layout.ConsoleTop -Height $layout.ConsoleH -Left $contentX -Mode 'End' -PrevLines $script:BrokerPrev -Inset 1 -Colorize)
            }
            try {
                $brokerRes = Invoke-ElevatedAction -AppId $target.Id -ActionId ([string]$pendingAction.Id) -ProgressCallback $brokerCb
                $script:LastOutput = @($brokerRes.OutputTail)
                $script:LastResult = [string]$brokerRes.LastResult
            } catch {
                $script:LastOutput = @($script:BrokerLines) + @("Elevation cancelled or failed: $($_.Exception.Message)")
                $script:LastResult = 'blocked: elevation failed'
            }
            $script:StatusCache = @{}
            continue
        }
        # Retained stamped logs (display is denoised; full detail lives
        # here and its path is shown in DETAILS & STATUS).
        $logStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $logsDir = Join-Path $scriptRoot 'logs'
        if (-not (Test-Path -LiteralPath $logsDir)) { $null = New-Item -ItemType Directory -Path $logsDir -Force }
        $logOut = Join-Path $logsDir "helix-build-$($target.Id)-$($pendingAction.Id)-$logStamp.out.log"
        $logErr = Join-Path $logsDir "helix-build-$($target.Id)-$($pendingAction.Id)-$logStamp.err.log"
        $script:LastLogPath = $logOut
        $script:LastErrLogPath = $logErr
        $proc = Start-Process -FilePath 'node' -ArgumentList $pendingAction.Args -WorkingDirectory $targetDir -RedirectStandardOutput $logOut -RedirectStandardError $logErr -NoNewWindow -PassThru
        # Draw the full three-pane frame ONCE (upper panes stay static
        # while running); each poll then rewrites only the console
        # interior rows whose text changed — borders/title/bottom bar
        # are never redrawn during the run. $drawnView='run' forces
        # exactly one full redraw back in the actions view afterwards.
        Clear-Host
        Write-TitleBar -Text "HEBM — RUNNING $($target.Name) / $($pendingAction.Label)" -RightText '' -Width $contentW -Glyphs $glyphs -Left $contentX
        Write-FrameBox -Title $appLabel.ToUpper() -Lines $visible -Width $listWidth -Height $paneHeight -Left $contentX -Glyphs $glyphs -BorderColor ([ConsoleColor]::Cyan) -Inset 1 -Colorize
        Write-FrameBox -Title 'DETAILS & STATUS' -Lines $detail -Width $detailWidth -Height $paneHeight -Left ($contentX + $listWidth + 1) -Glyphs $glyphs -BorderColor ([ConsoleColor]::Gray) -Inset 1 -Colorize
        Write-ConsolePane -Lines @() -Width $contentW -Top $layout.ConsoleTop -Height $layout.ConsoleH -Title "CONSOLE — RUNNING $($target.Name)" -Glyphs $glyphs -Inset 1 -Left $contentX -Colorize
        Write-BottomBar -LeftText 'Running... (Ctrl+C aborts the whole TUI)' -RightText "$($target.Name) / $($pendingAction.Label)" -Width $contentW -Height $size.Height -Glyphs $glyphs -Left $contentX
        $frameDrawn = $true; $drawnView = 'run'; $drawnW = $size.Width; $drawnH = $size.Height; $prevConsole = @()
        $runStart = Get-Date
        $lastSeenCount = 0
        $lastChangeAt = $runStart
        $quietSec = 0
        $prevRightRun = @(Get-DisplayedRows -Lines $detail -InnerH ([Math]::Max(0, $paneHeight - 2)) -Mode 'Start')
        while (-not $proc.HasExited) {
            Start-Sleep -Milliseconds 400
            $proc.Refresh()
            $liveLines = @()
            if (Test-Path -LiteralPath $logOut) { $liveLines += @(Get-Content -LiteralPath $logOut -Tail 200 -ErrorAction SilentlyContinue) }
            if (Test-Path -LiteralPath $logErr) { $liveLines += @(Get-Content -LiteralPath $logErr -Tail 50 -ErrorAction SilentlyContinue) }
            if ($liveLines.Count -ne $lastSeenCount) { $lastSeenCount = $liveLines.Count; $lastChangeAt = Get-Date }
            $quietSec = [int]((Get-Date) - $lastChangeAt).TotalSeconds
            $displayLines = @(Select-DisplayLines -Lines $liveLines)
            $prevConsole = @(Update-BoxContent -Lines $displayLines -Width $contentW -TopRow $layout.ConsoleTop -Height $layout.ConsoleH -Left $contentX -Mode 'End' -PrevLines $prevConsole -Inset 1 -Colorize)
            # Details-pane progress: determinate % if the stream carried
            # one, else indeterminate elapsed/activity (the long zip/NSIS
            # steps emit no percent into the logs). Content-only update.
            try {
                $elapsedSec = [int]((Get-Date) - $runStart).TotalSeconds
                $quietSec = [int]((Get-Date) - $lastChangeAt).TotalSeconds
                $prog = Get-ProgressState -RawLines $liveLines -DisplayLines $displayLines
                $activityText = [string]$prog.Activity
                if ($quietSec -ge 10 -and $prog.Percent -lt 0) { $activityText = "$activityText (quiet ${quietSec}s)" }
                $progLines = @(Format-ProgressLines -Percent $prog.Percent -Activity $activityText -ElapsedSec $elapsedSec -Width ([Math]::Max(10, $detailWidth - 4)))
                $runDetailNow = @(Wrap-TextLines -Lines (@($detail) + @('') + $progLines) -Width ([Math]::Max(10, $detailWidth - 4)))
                $prevRightRun = @(Update-BoxContent -Lines $runDetailNow -Width $detailWidth -TopRow 3 -Height $paneHeight -Left ($contentX + $listWidth + 1) -Mode 'Start' -PrevLines $prevRightRun -Inset 1 -Colorize)
            } catch { }
            # NO top-row repairs here: during Compress-Archive the child
            # host-progress redraws its rect continuously on the console
            # screen; rewriting identical frame cells against it just
            # shimmers (proven: repair-every-poll = static flicker).
            # The blue host bar sits over the title rows during that one
            # step (pre-existing behavior) and the full redraw when the
            # run returns to the actions view restores the frame cleanly.
            # Details-pane elapsed/quiet keeps updating meanwhile, so a
            # quiet zip step still visibly progresses elapsed + quiet Ns.
        }
        $proc.WaitForExit()
        $rc = $proc.ExitCode
        $finalLines = @()
        if (Test-Path -LiteralPath $logOut) { $finalLines += @(Get-Content -LiteralPath $logOut -Tail 200 -ErrorAction SilentlyContinue) }
        if (Test-Path -LiteralPath $logErr) { $finalLines += @(Get-Content -LiteralPath $logErr -Tail 50 -ErrorAction SilentlyContinue) }
        # Logs retained on disk (paths in DETAILS); console tail is denoised.
        $denoisedFinal = @(Select-DisplayLines -Lines $finalLines)
        $script:LastOutput = if ($denoisedFinal.Count -gt 60) { @($denoisedFinal[($denoisedFinal.Count - 60)..($denoisedFinal.Count - 1)]) } else { $denoisedFinal }
        $script:LastResult = if ($rc -eq 0) { "OK ($($target.Name) / $($pendingAction.Id))" } else { "FAILED exit=$rc ($($target.Name) / $($pendingAction.Id))" }
    }
    $script:StatusCache = @{}
    $view = 'actions'
    continue
}
} catch {
    $errText = ($_ | Out-String)
    $logPath = Join-Path $scriptRoot 'appmanager-tui.log'
    try {
        ("[{0}]`r`n{1}`r`n---`r`n" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $errText) | Out-File -LiteralPath $logPath -Append -Encoding utf8
    } catch { }
    try { [Console]::CursorVisible = $true } catch { }
    Clear-Host
    Write-Host 'HEBM — TUI crashed. Error:' -ForegroundColor Red
    Write-Host $errText -ForegroundColor Yellow
    Write-Host "Full error logged to: $logPath" -ForegroundColor Gray
    Write-Host 'Press any key to exit...'
    try { $null = [Console]::ReadKey($true) } catch { }
    exit 1
}
