<#
.SYNOPSIS
    Diff a form-dump.json against release.config.json (and optionally manifest.csv).

.DESCRIPTION
    The upload form is the only place where the config actually lands, and the page
    re-renders silently. So the agent dumps what the form currently holds into
    form-dump.json, then lets this script compare it with the config: every human
    eye saved here is an eye that cannot miss a field.

    form-dump.json shape (one dump per checkpoint):
      {
        "release": "<RELEASE_NAME>",
        "saved_at": "<ISO-8601>",
        "fields": { "language": "...", "genre": "...", "ai_work": true,
                    "ai_tool": "...", "song_type": "...", "version": "...",
                    "license": "..." },
        "tracks": [ { "title": "<TITLE>", "lyric_lines": 21, "filled": true } ]
      }

    Comparisons:
      release name           config.release.name      vs dump.release
      scalar fields          config.defaults.<key>    vs dump.fields.<key>
      track titles           config.tracks[].title    vs dump.tracks[].title
      lyric line counts      manifest.csv LyricLines  vs dump.tracks[].lyric_lines

    Exit codes:
      0  no differences
      1  differences found (printed, one line each)
      2  input unusable (missing file, bad JSON, nothing compared)

.EXAMPLE
    pwsh ./scripts/diff-form.ps1 -Dump '.ncm/form-dump.json' -Config '.ncm/release.config.json'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Dump,
    [Parameter(Mandatory = $true)][string]$Config,
    [string]$Manifest,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

$DumpPath     = $Dump
$ConfigPath   = $Config
$ManifestPath = $Manifest

foreach ($pair in @(@('dump', $DumpPath), @('config', $ConfigPath))) {
    If (-not (Test-Path -LiteralPath $pair[1])) {
        Write-Output ("ERROR {0} not found: {1}" -f $pair[0], $pair[1])
        exit 2
    }
}
if ($ManifestPath -and -not (Test-Path -LiteralPath $ManifestPath)) {
    Write-Output ("ERROR manifest not found: {0}" -f $ManifestPath)
    exit 2
}

$dumpObj = $null
$cfgObj  = $null
try {
    $dumpObj = Get-Content -LiteralPath $DumpPath -Raw -Encoding UTF8 | ConvertFrom-Json
} catch {
    Write-Output ("ERROR dump is not valid JSON: {0}" -f $DumpPath)
    exit 2
}
try {
    $cfgObj = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
} catch {
    Write-Output ("ERROR config is not valid JSON: {0}" -f $ConfigPath)
    exit 2
}

if (-not $dumpObj.fields) {
    Write-Output 'ERROR dump has no "fields" block'
    exit 2
}

$diffs = New-Object System.Collections.Generic.List[string]
function Add-Diff([string]$kind, [string]$name, [string]$detail) {
    $diffs.Add(('{0,-9} {1,-24} {2}' -f $kind, $name, $detail))
}
function Norm([object]$v) {
    if ($null -eq $v) { return '' }
    if ($v -is [bool]) { if ($v) { return 'true' } else { return 'false' } }
    return ([string]$v).Trim().ToLowerInvariant()
}

# --- release name -----------------------------------------------------------
if ($cfgObj.release -and $cfgObj.release.name -and $dumpObj.release) {
    if ((Norm $cfgObj.release.name) -ne (Norm $dumpObj.release)) {
        Add-Diff 'MISMATCH' 'release.name' ("config={0} form={1}" -f $cfgObj.release.name, $dumpObj.release)
    }
}

# --- scalar fields ----------------------------------------------------------
$keys = @('language', 'genre', 'ai_work', 'ai_tool', 'song_type', 'version', 'license')
foreach ($k in $keys) {
    $want = $cfgObj.defaults.$k
    $got  = $dumpObj.fields.$k
    if ($null -eq $want -and $null -eq $got) { continue }
    if ((Norm $want) -ne (Norm $got)) {
        Add-Diff 'MISMATCH' $k ("config={0} form={1}" -f $want, $got)
    }
}

# --- track titles -----------------------------------------------------------
$cfgTitles  = @(@($cfgObj.tracks) | ForEach-Object { [string]$_.title } | Where-Object { $_ })
$dumpTitles = @(@($dumpObj.tracks) | ForEach-Object { [string]$_.title } | Where-Object { $_ })
foreach ($t in $cfgTitles) { if ($dumpTitles -notcontains $t) { Add-Diff 'MISSING' 'track' $t } }
foreach ($t in $dumpTitles) { if ($cfgTitles -notcontains $t) { Add-Diff 'EXTRA' 'track' $t } }

# --- lyric line counts vs manifest -----------------------------------------
if ($ManifestPath) {
    try { $rows = @(Import-Csv -LiteralPath $ManifestPath -Encoding UTF8) }
    catch { Write-Output ("ERROR manifest not readable: {0}" -f $ManifestPath); exit 2 }
    $byTitle = @{}
    foreach ($r in $rows) { $byTitle[[string]$r.Title] = $r.LyricLines }
    foreach ($t in @($dumpObj.tracks)) {
        if (-not $t.title) { continue }
        $want = $byTitle[[string]$t.title]
        if ($null -eq $want) { continue }
        if ([string]$t.lyric_lines -ne [string]$want) {
            Add-Diff 'MISMATCH' ("lines:" + $t.title) ("manifest={0} form={1}" -f $want, $t.lyric_lines)
        }
    }
}

# --- result -----------------------------------------------------------------
if (-not $Quiet) {
    if ($diffs.Count -eq 0) {
        Write-Output ("OK       release={0} tracks={1} fields={2}" -f $dumpObj.release, $dumpTitles.Count, $keys.Count)
    } else {
        foreach ($d in $diffs) { Write-Output $d }
        Write-Output ('--- {0} difference(s): fix the form, not the config' -f $diffs.Count)
    }
}

if ($diffs.Count -gt 0) { exit 1 }
exit 0
