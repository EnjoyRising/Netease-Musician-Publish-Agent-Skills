<#
.SYNOPSIS
    List (and only on request delete) the throwaway parts of a release folder,
    keeping the work that cannot be regenerated.

.DESCRIPTION
    After a batch is submitted the folder holds two kinds of things: assets that
    belong to the user (tracks, lyrics, cover, manifest, archive) and process
    leftovers that can be produced again (_raw source audio, _batch staging
    folders, temp files, empty folders). Sweeping the second kind by hand is how
    people delete the first kind by accident.

    So this script never decides on its own. Default is a dry run: it prints what
    it would remove, with sizes, and touches nothing. -Apply needs -Yes as well;
    without it the script refuses and exits 2.

    Never removed, at any setting: tracks\ (wav + txt), cover.*, manifest.*,
    *.zip archive inside the release folder, and the folder itself.

    Refuses to run (exit 2) when tracks\ holds no wav: a release folder with
    nothing to keep usually means the wrong path was passed.

.PARAMETER Release
    Release folder (the one holding tracks\, cover.jpg, _raw\ ...).

.PARAMETER Apply
    Actually delete. Requires -Yes.

.PARAMETER Yes
    Confirms the deletion. Without it, -Apply refuses.

.PARAMETER IncludeCache
    Also sweep the skill cache folder (<skill>\cache): staging and verify copies
    that packaging leaves behind. Same dry-run rule applies.

.PARAMETER Quiet
    Print only the summary lines.

.EXAMPLE
    pwsh ./scripts/prune-workdir.ps1 -Release 'D:\music\MyEP'
    # dry run: shows what would go, deletes nothing

.EXAMPLE
    pwsh ./scripts/prune-workdir.ps1 -Release 'D:\music\MyEP' -Apply -Yes
    # deletes _raw\, _batch-*\, temp files and empty folders

.NOTES
    Exit codes:
      0  nothing to remove, or everything requested was removed
      1  some item could not be removed (lock, permission)
      2  cannot run: bad path, no wav under tracks\, -Apply without -Yes
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Release,
    [switch]$Apply,
    [switch]$Yes,
    [switch]$IncludeCache,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Release)) {
    Write-Output ("ERROR release folder not found: {0}" -f $Release)
    exit 2
}
$Release = (Resolve-Path -LiteralPath $Release).Path
$tracks = Join-Path $Release 'tracks'
if (-not (Test-Path -LiteralPath $tracks)) {
    Write-Output ("ERROR no tracks folder under: {0}" -f $Release)
    Write-Output 'HINT  point -Release at the folder that holds tracks\ and cover.jpg'
    exit 2
}
$wavs = @(Get-ChildItem -LiteralPath $tracks -File -Recurse -Filter '*.wav')
if ($wavs.Count -eq 0) {
    Write-Output ("ERROR tracks has no wav: refusing to sweep a folder with nothing to keep")
    Write-Output ("      {0}" -f $tracks)
    exit 2
}

if ($Apply -and -not $Yes) {
    Write-Output 'ERROR -Apply deletes files, so it also needs -Yes'
    Write-Output 'HINT  run without -Apply first, read the list, then repeat with -Apply -Yes'
    exit 2
}

# --- collect candidates -----------------------------------------------------
$candidates = New-Object System.Collections.Generic.List[object]

foreach ($dir in @(Get-ChildItem -LiteralPath $Release -Directory)) {
    $n = $dir.Name
    if ($n -eq 'tracks') { continue }
    if ($n -eq '_raw' -or $n -like '_batch*' -or $n -like '_staging*' -or $n -like '_tmp*') {
        $bytes = (@(Get-ChildItem -LiteralPath $dir.FullName -File -Recurse) | Measure-Object -Property Length -Sum).Sum
        $candidates.Add([pscustomobject]@{ Path = $dir.FullName; Kind = 'folder'; Bytes = [long]$(if ($bytes) { $bytes } else { 0 }) })
    }
}

$tempExts = @('.tmp', '.temp', '.part', '.log', '.bak', '.orig')
foreach ($f in @(Get-ChildItem -LiteralPath $Release -File)) {
    if ($tempExts -contains $f.Extension.ToLowerInvariant()) {
        $candidates.Add([pscustomobject]@{ Path = $f.FullName; Kind = 'file'; Bytes = $f.Length })
    }
}

# skill cache: only when asked, and only its children
if ($IncludeCache) {
    $cacheRoot = Join-Path (Split-Path -Parent $PSScriptRoot) 'cache'
    if (Test-Path -LiteralPath $cacheRoot) {
        foreach ($c in @(Get-ChildItem -LiteralPath $cacheRoot -Force)) {
            $bytes = if ($c.PSIsContainer) {
                (@(Get-ChildItem -LiteralPath $c.FullName -File -Recurse -ErrorAction SilentlyContinue) | Measure-Object -Property Length -Sum).Sum
            } else { $c.Length }
            $candidates.Add([pscustomobject]@{ Path = $c.FullName; Kind = 'cache'; Bytes = [long]$(if ($bytes) { $bytes } else { 0 }) })
        }
    }
}

# empty folders, deepest first, inside the release folder
$emptyDirs = @(Get-ChildItem -LiteralPath $Release -Directory -Recurse |
    Where-Object { $_.FullName -ne $tracks -and -not $_.FullName.StartsWith($tracks) -and -not (Get-ChildItem -LiteralPath $_.FullName -Force) } |
    Sort-Object { $_.FullName.Length } -Descending)
foreach ($d in $emptyDirs) {
    if ($candidates.Path -contains $d.FullName) { continue }
    $candidates.Add([pscustomobject]@{ Path = $d.FullName; Kind = 'empty'; Bytes = 0 })
}

# --- report -----------------------------------------------------------------
if (-not $Quiet) {
    Write-Output ("release : {0}" -f $Release)
    Write-Output ("keep    : tracks\ ({0} wav), cover.*, manifest.*, *.zip in this folder" -f $wavs.Count)
    Write-Output ''
}

if ($candidates.Count -eq 0) {
    if (-not $Quiet) { Write-Output 'nothing to remove: the folder is already only work files' }
    Write-Output 'SUMMARY: clean, 0 candidate(s)'
    exit 0
}

$total = [long]0
foreach ($c in $candidates) { $total += $c.Bytes }
if (-not $Quiet) {
    Write-Output ('candidates: {0}  ({1:N1} MB)' -f $candidates.Count, ($total / 1MB))
    Write-Output 'kind     size      path'
    foreach ($c in $candidates) {
        Write-Output ('{0,-8} {1,8:N1}MB  {2}' -f $c.Kind, ($c.Bytes / 1MB), $c.Path)
    }
}

if (-not $Apply) {
    Write-Output '---'
    Write-Output 'DRY RUN: nothing was deleted. Re-run with -Apply -Yes to remove the list above.'
    Write-Output 'SUMMARY: dry run, {0} candidate(s), would free {1:N1} MB' -f $candidates.Count, ($total / 1MB)
    exit 0
}

# --- delete -----------------------------------------------------------------
$failed = 0
foreach ($c in $candidates) {
    try {
        if (Test-Path -LiteralPath $c.Path) {
            Remove-Item -LiteralPath $c.Path -Recurse -Force -ErrorAction Stop
        }
    } catch {
        $failed++
        Write-Output ("FAILED  {0}" -f $c.Path)
    }
}

$left = @($candidates | Where-Object { Test-Path -LiteralPath $_.Path })
if ($failed -gt 0 -or $left.Count -gt 0) {
    Write-Output ("SUMMARY: {0} item(s) still present -- close players/explorer windows and retry" -f $left.Count)
    exit 1
}
Write-Output ("SUMMARY: removed {0} item(s), freed {1:N1} MB; tracks\ and cover untouched" -f $candidates.Count, ($total / 1MB))
exit 0
