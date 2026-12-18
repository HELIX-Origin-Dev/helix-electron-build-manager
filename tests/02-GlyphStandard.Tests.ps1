# ── 2. Canonical Glyph Standard ───────────────────────────────────────
Write-Host '[2] Canonical Glyph Standard' -ForegroundColor Yellow

$g = Get-TuiGlyphs
$need = @('TL', 'TR', 'BL', 'BR', 'H', 'V', 'ML', 'MR', 'BTop', 'BBottom', 'BLeft', 'BRight', 'TLq', 'TRq', 'BLq', 'BRq', 'BarFull', 'BarEmpty', 'Ptr', 'Chk', 'Unch', 'Arr', 'Dot')
foreach ($k in $need) {
    Assert-Test -Name "Glyph field present: $k" -Condition ($null -ne $g[$k] -and ([string]$g[$k]).Length -gt 0)
}
$allStrings = $true
foreach ($k in $need) { if ($g[$k] -isnot [string]) { $allStrings = $false } }
Assert-Test -Name 'All glyph values are strings (repeat-safe)' -Condition $allStrings
Assert-Test -Name 'Frame keys TL/H/V set' -Condition (($g.TL.Length -ge 1) -and ($g.H.Length -ge 1) -and ($g.V.Length -ge 1))
