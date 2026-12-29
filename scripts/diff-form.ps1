<#
.SYNOPSIS
    Diff a form-dump.json against release.config.json (and optionally manifest.csv).

.DESCRIPTION
    The upload form is the only place where the config actually lands, and the page
    re-renders silently. So the agent dumps what the form currently holds into
    form-dump.json, then lets this script compare it with the config: every human
    eye saved here is an eye that cannot miss a field.

    form-dump.json shape (one dump per checkpoint). Produce it with
    scripts/dump-form.ps1 so it always has this shape -- hand-transcribing a page
    read-back into JSON defeats the point of the checkpoint:
      {
        "release": "<RELEASE_NAME>",
        "saved_at": "<ISO-8601>",
        "container": { "album_id": "...", "name": "...", "type": "Single",
                       "release_date": "YYYY-MM-DD", "description_filled": true },
        "fields": { "language": "...", "genre": "...", "ai_work": true,
                    "ai_tool": "...", "song_type": "...", "version": "...",
                    "license": "...", "publish_timing": "...", "artist": "..." },
        "tracks": [ { "title": "<TITLE>", "lyric_lines": 21, "filled": true,
                      "mood": ["..."], "scene": ["..."],
                      "credits_done": true, "cover_saved": true } ],
        "notes": "<post note text>"
      }

    Comparisons:
      release name           config.release.name        vs dump.release and dump.container.name
      container              config.release.unit        vs dump.container.type
      release date           config.release.release_date vs dump.container.release_date
                             (skipped when the config says "auto" or omits it)
      scalar fields          config.defaults.<key>      vs dump.fields.<key>
                             (language, genre, ai_work, ai_tool, song_type,
                              version, license, publish_timing)
      performer              config.artist               vs dump.fields.artist
      track titles           config.tracks[].title      vs dump.tracks[].title
      tags                   config.tracks[].mood/scene vs dump.tracks[].mood/scene
      lyric line counts      manifest.csv LyricLines    vs dump.tracks[].lyric_lines
      post note              config.notes_template      vs dump.notes

    Exit codes:
      0  no differences
      1  differences found (printed, one line each)
      2  input unusable (missing file, bad JSON, nothing compared)

.EXAMPLE
    pwsh ./scripts/dump-form.ps1 -Out '.ncm/form-dump.json'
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

# A key the dump does not carry means "this page has no such field" (license lives on
# the authorization step, publish_timing is one radio on the upload page), which is not
# the same as "the field is empty". Only real values are compared, so a dump taken at
# the upload checkpoint does not report the license as a mismatch.
function Has-Prop($obj, [string]$name) {
    if ($null -eq $obj) { return $false }
    return (@($obj.PSObject.Properties.Name) -contains $name)
}

# --- release name -----------------------------------------------------------
if ($cfgObj.release -and $cfgObj.release.name) {
    foreach ($pair in @(@('release.name', $dumpObj.release), @('container.name', $dumpObj.container.name))) {
        if (-not $pair[1]) { continue }
        if ((Norm $cfgObj.release.name) -ne (Norm $pair[1])) {
            Add-Diff 'MISMATCH' $pair[0] ("config={0} form={1}" -f $cfgObj.release.name, $pair[1])
        }
    }
}

# --- container type / release date ------------------------------------------
# The config speaks unit (single/ep/album/series), the form speaks its own labels
# (Single / EP / 专辑 / 精选集 / 合集 / DEMO). Compare on a canonical token so a
# translated label is not reported as a mismatch.
function Norm-Unit([object]$v) {
    if ($null -eq $v) { return '' }
    $s = ([string]$v).Trim().ToLowerInvariant()
    switch -Regex ($s) {
        '^(single|\u5355\u66f2)$'          { return 'single' }
        '^(ep)$'                            { return 'ep' }
        '^(album|\u4e13\u8f91)$'            { return 'album' }
        '^(series|\u7cfb\u5217)$'           { return 'series' }
        '^(\u7cbe\u9009\u96c6|\u5408\u96c6|demo|\u7cbe\u9009)$' { return 'other' }
        default                             { return $s }
    }
}
if ($cfgObj.release -and $cfgObj.release.unit -and $dumpObj.container.type) {
    $want = Norm-Unit $cfgObj.release.unit
    $got  = Norm-Unit $dumpObj.container.type
    if ($got -ne 'other' -and $want -ne 'series' -and $want -ne $got) {
        Add-Diff 'MISMATCH' 'container.type' ("config={0} form={1}" -f $cfgObj.release.unit, $dumpObj.container.type)
    }
}
if ($cfgObj.release) {
    $wantDate = [string]$cfgObj.release.release_date
    $gotDate  = [string]$dumpObj.container.release_date
    if ($wantDate -and $wantDate -ne 'auto' -and $gotDate -and $wantDate -ne $gotDate) {
        Add-Diff 'MISMATCH' 'container.release_date' ("config={0} form={1}" -f $wantDate, $gotDate)
    }
    if ($dumpObj.container -and $dumpObj.container.description_filled -eq $false) {
        Add-Diff 'MISSING' 'container.description' 'the album description is empty (form requires 10-2000 chars)'
    }
}

# --- scalar fields ----------------------------------------------------------
$keys = @('language', 'genre', 'ai_work', 'ai_tool', 'song_type', 'version', 'license', 'publish_timing')
foreach ($k in $keys) {
    if (-not (Has-Prop $dumpObj.fields $k)) { continue }
    $want = $cfgObj.defaults.$k
    # A fillable field with mode blank / ai has nothing to compare: blank means the
    # form default is the answer, ai means the agent drafts one later. Only a literal
    # under defaults or a custom value under fill is brought to the form.
    if (($null -eq $want) -or ([string]$want).Trim() -eq '') {
        $want = $null
        if ($cfgObj.fill -and $cfgObj.fill.$k -and [string]$cfgObj.fill.$k.mode -eq 'custom') { $want = [string]$cfgObj.fill.$k.value }
    }
    $got  = $dumpObj.fields.$k
    if ($null -eq $want -and $null -eq $got) { continue }
    if ((Norm $want) -ne (Norm $got)) {
        Add-Diff 'MISMATCH' $k ("config={0} form={1}" -f $want, $got)
    }
}

# --- performer name ---------------------------------------------------------
# artist_mode=keep means "whatever the form pre-filled", so only custom names are
# compared; a keep run has nothing to disagree with.
if ([string]$cfgObj.defaults.artist_mode -ne 'keep' -and $cfgObj.artist -and (Has-Prop $dumpObj.fields 'artist') -and $dumpObj.fields.artist) {
    if ((Norm $cfgObj.artist) -ne (Norm $dumpObj.fields.artist)) {
        Add-Diff 'MISMATCH' 'artist' ("config={0} form={1}" -f $cfgObj.artist, $dumpObj.fields.artist)
    }
}

# --- track titles -----------------------------------------------------------
$cfgTitles  = @(@($cfgObj.tracks) | ForEach-Object { [string]$_.title } | Where-Object { $_ })
$dumpTitles = @(@($dumpObj.tracks) | ForEach-Object { [string]$_.title } | Where-Object { $_ })
foreach ($t in $cfgTitles) { if ($dumpTitles -notcontains $t) { Add-Diff 'MISSING' 'track' $t } }
foreach ($t in $dumpTitles) { if ($cfgTitles -notcontains $t) { Add-Diff 'EXTRA' 'track' $t } }

# --- mood / scene tags ------------------------------------------------------
# Tags are the field agents misclick most (a genre tag lands in the mood grid), and
# a wrong tag is invisible in a screenshot, so they are compared as sets per track.
function Get-TagSet([object]$v) {
    $out = @()
    foreach ($x in @($v)) { if ($null -ne $x -and ([string]$x).Trim()) { $out += ([string]$x).Trim() } }
    return @($out | Sort-Object -Unique)
}
foreach ($ct in @($cfgObj.tracks)) {
    if (-not $ct.title) { continue }
    $dt = @($dumpObj.tracks) | Where-Object { [string]$_.title -eq [string]$ct.title } | Select-Object -First 1
    if (-not $dt) { continue }
    foreach ($field in @('mood', 'scene')) {
        # Same rule as the scalar fields: no key in the dump means this checkpoint has
        # no tag grid (a dump taken before the card renders, or a container form), so
        # there is nothing to disagree with.
        if (-not (Has-Prop $dt $field)) { continue }
        $want = Get-TagSet $ct.$field
        if ($want.Count -eq 0) { continue }
        $got = Get-TagSet $dt.$field
        foreach ($t in $want) { if ($got -notcontains $t) { Add-Diff 'MISSING' ("{0}:{1}" -f $field, $ct.title) $t } }
        foreach ($t in $got) { if ($want -notcontains $t) { Add-Diff 'EXTRA' ("{0}:{1}" -f $field, $ct.title) $t } }
    }
}

# --- post note --------------------------------------------------------------
# The note has to be retyped every batch; an empty one is the failure mode, and a
# drifted one is worse than empty because it ships the wrong copy.
if ($cfgObj.notes_template -and $null -ne $dumpObj.notes) {
    # Case and spacing are compared as-is here (the note is user-facing copy), only
    # leading/trailing space and line breaks are flattened.
    $wantNote = ([string]$cfgObj.notes_template).Trim() -replace '\s+', ''
    $gotNote  = ([string]$dumpObj.notes).Trim() -replace '\s+', ''
    if ($wantNote -ne $gotNote) {
        if (-not $gotNote) { Add-Diff 'MISSING' 'notes' 'the post note is empty (form blocks the next step)' }
        else { Add-Diff 'MISMATCH' 'notes' ("config={0} form={1}" -f $cfgObj.notes_template, $dumpObj.notes) }
    }
}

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
