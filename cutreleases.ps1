<#
.SYNOPSIS
    HELIX cut-releases — tag + push + verify releases for org repos from ini.

.DESCRIPTION
    Reads release.ini beside this script ([paths] OrgRoot,
    [release] Remote/Branch/TagMessage/PollDelaySeconds/VerifyReleases,
    [repos] dir = owner/repo). Version source per repo: VERSION file if
    present, else plugin.json "version". Preflight (all repos, before any
    mutation): clean tree on the target branch, local HEAD == remote
    branch, declared version has a CHANGELOG.md section, tag does not
    already exist locally or remotely. Only then creates annotated tags,
    pushes them, polls workflows and verifies published releases via gh.

    Modes:
      (default)   preflight, tag, push, poll + verify
      -List       print plan (repo, version, tag, state) and exit
      -WhatIf     dry-run: print exact git/gh commands, execute nothing
      -Repo <d>   limit to one repo directory name from the ini

    Safety: never deletes/moves existing tags, never force-pushes, aborts
    the whole batch if any preflight fails. Main-branch pushes are NOT
    done by this script — commit/push your work first.
#>
[CmdletBinding()]
param(
    [switch]$List,
    [switch]$WhatIf,
    [string]$Repo = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$scriptRoot = $PSScriptRoot
if (-not $scriptRoot -and $PSCommandPath) { $scriptRoot = Split-Path -Parent $PSCommandPath }

# ── Ini (same loader conventions as app.ini) ──
$ini = @{}
$iniPath = Join-Path $scriptRoot 'config\release.ini'
if (Test-Path -LiteralPath $iniPath) {
    $section = ''
    foreach ($rawLine in (Get-Content -LiteralPath $iniPath)) {
        $line = $rawLine.Trim()
        if (-not $line -or $line.StartsWith(';') -or $line.StartsWith('#')) { continue }
        if ($line.StartsWith('[') -and $line.EndsWith(']')) { $section = $line.Substring(1, $line.Length - 2).Trim().ToLowerInvariant(); continue }
        $eq = $line.IndexOf('=')
        if ($eq -lt 1) { continue }
        $key = $line.Substring(0, $eq).Trim().ToLowerInvariant()
        $ini["$section.$key"] = $line.Substring($eq + 1).Trim()
    }
}
$orgRoot = $ini['paths.orgroot']
if (-not $orgRoot) { $orgRoot = 'D:\Projects\HELIX-Origin-Dev' }
$remote = $ini['release.remote']; if (-not $remote) { $remote = 'origin' }
$branch = $ini['release.branch']; if (-not $branch) { $branch = 'main' }
$tagTemplate = $ini['release.tagmessage']; if (-not $tagTemplate) { $tagTemplate = 'Release v{version}' }
$pollDelay = 45
if ($ini['release.polldelayseconds']) { $pollDelay = [int]$ini['release.polldelayseconds'] }
$verifyReleases = ($ini['release.verifyreleases'] -ne 'false')

$repoDirs = @($ini.Keys | Where-Object { $_ -like 'repos.*' } | ForEach-Object { $_.Substring(6) } | Sort-Object)
if ($Repo) { $repoDirs = @($repoDirs | Where-Object { $_ -eq $Repo }) }
if ($repoDirs.Count -eq 0) { throw "No repos configured in $iniPath (or -Repo '$Repo' not found)." }

function Get-RepoVersion {
    param([string]$Dir)
    $vfile = Join-Path $Dir 'VERSION'
    if (Test-Path -LiteralPath $vfile) {
        $v = (Get-Content -LiteralPath $vfile -Raw).Trim()
        if ($v) { return $v }
    }
    $pj = Join-Path $Dir 'plugin.json'
    if (Test-Path -LiteralPath $pj) {
        try {
            $m = Get-Content -LiteralPath $pj -Raw | ConvertFrom-Json
            if ($m.version) { return [string]$m.version }
        } catch { }
    }
    return ''
}

# ── Preflight plan ──
$plan = @()
foreach ($dirName in $repoDirs) {
    $dir = Join-Path $orgRoot (Join-Path 'repos' $dirName)
    $slug = $ini["repos.$dirName"]
    $entry = [pscustomobject]@{ Dir = $dirName; Path = $dir; Slug = $slug; Version = ''; Tag = ''; Problems = @() }
    if (-not (Test-Path -LiteralPath $dir)) { $entry.Problems += 'directory missing'; $plan += $entry; continue }
    $entry.Version = Get-RepoVersion $dir
    if (-not $entry.Version) { $entry.Problems += 'no version source (VERSION/plugin.json)' }
    else { $entry.Tag = 'v' + $entry.Version }
    $curBranch = (& git -C $dir rev-parse --abbrev-ref HEAD 2>$null)
    if ($curBranch -ne $branch) { $entry.Problems += "branch is '$curBranch' (expected '$branch')" }
    $dirty = @(& git -C $dir status --short 2>$null)
    if ($dirty.Count -gt 0) { $entry.Problems += "tree not clean ($($dirty.Count) entries)" }
    if ($entry.Tag) {
        $localTag = (& git -C $dir tag --list $entry.Tag 2>$null)
        if ($localTag) { $entry.Problems += "tag $($entry.Tag) exists locally" }
        $remoteTag = (& git -C $dir ls-remote $remote "refs/tags/$($entry.Tag)" 2>$null)
        if ($remoteTag) { $entry.Problems += "tag $($entry.Tag) exists on remote" }
        # Releases-API rule: an already-published release for the declared
        # version means bump first (tags alone can exist without releases).
        if ($slug) {
            & gh release view $entry.Tag -R $slug --json tagName *> $null
            if ($LASTEXITCODE -eq 0) { $entry.Problems += "release $($entry.Tag) already published — bump version first" }
        }
        $cl = Join-Path $dir 'CHANGELOG.md'
        if (-not (Test-Path -LiteralPath $cl)) { $entry.Problems += 'CHANGELOG.md missing' }
        elseif (-not ((Get-Content -LiteralPath $cl -Raw) -match [regex]::Escape("## [$($entry.Version)]"))) { $entry.Problems += "no CHANGELOG section for $($entry.Version)" }
        $head = (& git -C $dir rev-parse HEAD 2>$null)
        $remoteHeadLine = (& git -C $dir ls-remote $remote "refs/heads/$branch" 2>$null)
        $remoteHead = if ($remoteHeadLine) { ($remoteHeadLine -split '\s+')[0] } else { '' }
        if ($head -ne $remoteHead) { $entry.Problems += "local HEAD != remote $branch (push first)" }
    }
    $plan += $entry
}

Write-Host 'HELIX cut-releases plan'
foreach ($e in $plan) {
    $state = if ($e.Problems.Count -eq 0) { 'READY' } else { 'BLOCKED: ' + ($e.Problems -join '; ') }
    Write-Host "  $($e.Dir)  version=$($e.Version)  tag=$($e.Tag)  slug=$($e.Slug)  [$state]"
}
if ($List) { exit 0 }

$blocked = @($plan | Where-Object { $_.Problems.Count -gt 0 })
if ($blocked.Count -gt 0) {
    Write-Host ''
    Write-Host "Preflight failed for $($blocked.Count) repo(s) — nothing tagged." -ForegroundColor Red
    exit 1
}

foreach ($e in $plan) {
    $msg = $tagTemplate.Replace('{version}', $e.Version)
    Write-Host ''
    Write-Host "== $($e.Dir) $($e.Tag) =="
    Write-Host "  git -C `"$($e.Path)`" tag -a $($e.Tag) -m `"$msg`""
    Write-Host "  git -C `"$($e.Path)`" push $remote $($e.Tag)"
    if (-not $WhatIf) {
        & git -C $e.Path tag -a $e.Tag -m $msg
        if ($LASTEXITCODE -ne 0) { throw "tag failed: $($e.Dir)" }
        & git -C $e.Path push $remote $e.Tag
        if ($LASTEXITCODE -ne 0) { throw "tag push failed: $($e.Dir)" }
        $remoteTag = ((& git -C $e.Path ls-remote $remote "refs/tags/$($e.Tag)") -split '\s+')[0]
        $localTag = (& git -C $e.Path rev-parse $e.Tag).Trim()
        if ($localTag -ne $remoteTag) { throw "tag remote mismatch: $($e.Dir)" }
        Write-Host "  tag pushed + verified"
    }
}
if ($WhatIf) {
    Write-Host ''
    Write-Host 'WhatIf: no tags created, nothing pushed.'
    exit 0
}

if ($pollDelay -gt 0) {
    Write-Host ''
    Write-Host "Waiting ${pollDelay}s for release workflows..."
    Start-Sleep -Seconds $pollDelay
}
foreach ($e in $plan) {
    Write-Host ''
    Write-Host "== $($e.Dir) runs =="
    & gh run list -R $e.Slug --limit 3
    if ($verifyReleases) {
        Write-Host "-- release $($e.Tag):"
        & gh release view $e.Tag -R $e.Slug --json name,tagName,isDraft,isPrerelease,publishedAt,url 2>$null
        if ($LASTEXITCODE -ne 0) { Write-Host "   (no published release yet for $($e.Tag) — workflow may still be running)" }
    }
}
Write-Host ''
Write-Host 'Done. Verify any in-progress runs above complete successfully.'
