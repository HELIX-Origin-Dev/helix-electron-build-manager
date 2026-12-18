# ── 3. Frame Pure Helpers (formatter/wrap/color/denoise/progress) ────
Write-Host '[3] Frame Pure Helpers' -ForegroundColor Yellow

# Format-BoxLine
Assert-Test -Name 'BoxLine inset0 short' -Condition ((Format-BoxLine -Text 'abc' -InnerW 6 -Inset 0) -ceq 'abc   ')
Assert-Test -Name 'BoxLine inset1 fills avail' -Condition ((Format-BoxLine -Text 'abcdef' -InnerW 8 -Inset 1) -ceq ' abcdef ')
Assert-Test -Name 'BoxLine inset1 truncates to avail' -Condition ((Format-BoxLine -Text 'abcdefghij' -InnerW 8 -Inset 1) -ceq ' abc... ')
Assert-Test -Name 'BoxLine length invariant' -Condition ((Format-BoxLine -Text 'hello world this is long' -InnerW 20 -Inset 1).Length -eq 20)

# Wrap-TextLines (all rows within width; blanks preserved)
$w1 = @(Wrap-TextLines -Lines @('short line', '', 'Full package: app payload + Setup installer (unsigned unless cert env is set and sign runs)') -Width 40)
Assert-Test -Name 'Wrap keeps short + blank lines' -Condition ($w1[0] -eq 'short line' -and $w1[1] -eq '')
Assert-Test -Name 'Wrap respects width' -Condition (@($w1 | Where-Object { $_.Length -gt 40 }).Count -eq 0)
$w2 = @(Wrap-TextLines -Lines @('Path: D:\Projects\HELIX-Origin-Dev\repos\lz-launcher\build\installer\staging\embedded.zip') -Width 35)
Assert-Test -Name 'Wrap hard-splits long paths within width' -Condition (@($w2 | Where-Object { $_.Length -gt 35 }).Count -eq 0)

# Get-ColorSegments: concatenation invariant + key classes
function SegText($segs) { $s = ''; foreach ($seg in $segs) { $s += [string]$seg.Text }; return $s }
$cases = @(
    'Version:   0.6.0',
    'Signing env: READY',
    'FAILED exit=1 (NH Reader / package)',
    '[build-apps] OK (NH Reader / typecheck)',
    '(no output yet — run an action)',
    'Error log: C:\Users\Joshu\AppData\Local\Temp\helix-build-r34v-sign.err.log',
    '· electron dist -> build\installer\payload'
)
foreach ($c in $cases) {
    $segs = Get-ColorSegments -Text $c
    Assert-Test -Name "Color concat invariant: $($c.Substring(0, [Math]::Min(38, $c.Length)))" -Condition ((SegText $segs) -ceq $c)
}
$firstErr = (Get-ColorSegments -Text 'Error log: C:\Temp\x.err.log')[0]
Assert-Test -Name 'Error log label is Cyan (not red)' -Condition ($firstErr.Color -eq [ConsoleColor]::Cyan)
$firstPlainErr = (Get-ColorSegments -Text 'Error: something broke badly')[0]
Assert-Test -Name 'Plain Error: line stays Red' -Condition ($firstPlainErr.Color -eq [ConsoleColor]::Red)

# Select-DisplayLines: timings block (blank-separated) + orphan footer + dedupe
$esc = [string][char]27
$raw = @(
    "${esc}[33m[PLUGIN_TIMINGS] JavaScript callbacks ran for 6.1s of the 14.4s build (42%).${esc}[39m",
    '',
    '  total  %build  calls  avg  max  callback',
    '      -       -     16    -    -  plugin vite:css transform',
    '',
    'A "-" means calls of that hook overlapped, so their times include other work.',
    'Learn more at https://rolldown.rs/reference/InputOptions.checks#bundlertimings',
    'real line',
    'real line'
)
$disp = @(Select-DisplayLines -Lines $raw)
Assert-Test -Name 'Denoise drops timings block incl. footers' -Condition (@($disp | Where-Object { $_ -match 'PLUGIN_TIMINGS|%build|rolldown|means calls' }).Count -eq 0)
Assert-Test -Name 'Denoise keeps real line once' -Condition (@($disp | Where-Object { $_ -eq 'real line' }).Count -eq 1)

# Format-ProgressLines
$bar1 = @(Format-ProgressLines -Percent 62 -Activity 'Compressing files... 62% done' -ElapsedSec 95 -Width 60)
Assert-Test -Name 'Progress determinate shows %' -Condition ($bar1[0] -match '62%')
Assert-Test -Name 'Progress lines within width' -Condition (@($bar1 | Where-Object { $_.Length -gt 60 }).Count -eq 0)
$bar2 = @(Format-ProgressLines -Percent -1 -Activity 'zip payload -> build\installer\staging\embedded.zip' -ElapsedSec 42 -Width 44)
Assert-Test -Name 'Progress indeterminate shows elapsed, no fake %' -Condition ($bar2[0] -match '42s' -and $bar2[0] -notmatch '\d+%')

# Get-DisplayedRows modes
$lines = @('one', 'two', 'three', 'four', 'five')
Assert-Test -Name 'DisplayedRows tail' -Condition ((@(Get-DisplayedRows -Lines $lines -InnerH 3 -Mode 'End') -join ',') -ceq 'three,four,five')
Assert-Test -Name 'DisplayedRows head' -Condition ((@(Get-DisplayedRows -Lines $lines -InnerH 3 -Mode 'Start') -join ',') -ceq 'one,two,three')
Assert-Test -Name 'DisplayedRows placeholder' -Condition ((@(Get-DisplayedRows -Lines @() -InnerH 3 -Mode 'End' -Placeholder '(none)') -join ',') -ceq '(none)')
