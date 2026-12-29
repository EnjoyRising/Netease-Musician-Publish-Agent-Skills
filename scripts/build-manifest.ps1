<#
.SYNOPSIS
  Build a release manifest from a folder of tracks (subfolder layout or flat layout).

.DESCRIPTION
  Supported layouts:
    subfolder:  <Root>\<TITLE>\<TITLE>.wav + <TITLE>.txt
    flat:       <Root>\<TITLE>.wav + <TITLE>.txt

  Lyrics txt layout (any of the four keys, English or Chinese):
      title: <TITLE>        BPM: 88        instrument: <...>      mood: <...>
      <blank line>
      lyric lines ...

  Output: manifest.csv (UTF-8 with BOM, Excel-friendly) and manifest.json.
  Exit codes: 0 = ok (warnings allowed), 2 = blocking issues (missing audio).

  -OutDir defaults to -Root, never to the current working directory, so a caller
  that only passes -Root cannot pollute an unrelated folder.

  -Config cross-checks the manifest against release.config.json: a track that the
  config promised but the folder does not contain is a blocking error.

  ASCII-only on purpose: Chinese literals in a .ps1 get mangled by legacy
  code-page readers, so every non-ASCII token is read from assets/tokens.json
  (UTF-8) instead of being written inline.

.EXAMPLE
  ./build-manifest.ps1 -Root 'D:\music\my-ep\tracks' -OutDir 'D:\music\my-ep'
.EXAMPLE
  ./build-manifest.ps1 -Root 'D:\music\album' -Config 'D:\music\album\.ncm\release.config.json'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Root,
    [string]$OutDir,
    [string]$PendingDir,
    [int]$ExpectedLyricLines = 0,
    [string]$Config,
    [string]$Tokens,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Root)) { throw "root not found: $Root" }
$Root = (Resolve-Path -LiteralPath $Root).Path
# Never default to the current working directory: an agent that only passes -Root
# would otherwise drop manifest.csv into the user's home or project root.
if (-not $OutDir) { $OutDir = $Root }
if (-not (Test-Path -LiteralPath $OutDir)) { throw "out dir not found: $OutDir" }
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path

# --- non-ASCII tokens from assets/tokens.json (UTF-8) -----------------------
# NOTE: never name a helper "CP"/"LS"/... -- PowerShell aliases win over functions.
function CharSeq([int[]]$codes) { -join ($codes | ForEach-Object { [char]$_ }) }

function Read-Tokens([string]$path) {
    $fallback = [pscustomobject]@{
        lyric_labels = [pscustomobject]@{
            title      = (CharSeq 0x6807, 0x9898)
            instrument = (CharSeq 0x4E50, 0x5668)
            mood       = (CharSeq 0x60C5, 0x7EEA)
        }
        colon_fullwidth = (CharSeq 0xFF1A)
    }
    if (-not $path) { return $fallback }
    if (-not (Test-Path -LiteralPath $path)) { return $fallback }
    try {
        $raw = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json
        if ($obj.lyric_labels -and $obj.colon_fullwidth) { return $obj }
        return $fallback
    } catch { return $fallback }
}

if (-not $Tokens) { $Tokens = Join-Path $PSScriptRoot '..\assets\tokens.json' }
$tk = Read-Tokens $Tokens
$kTitle      = [string]$tk.lyric_labels.title
$kInstrument = [string]$tk.lyric_labels.instrument
$kMood       = [string]$tk.lyric_labels.mood
$cColon      = [string]$tk.colon_fullwidth

# --- helpers ---------------------------------------------------------------
function Read-TextLines([string]$path) {
    $bytes = [System.IO.File]::ReadAllBytes($path)
    $utf8  = New-Object System.Text.UTF8Encoding($false, $true)
    try   { $text = $utf8.GetString($bytes) }
    catch { $text = [System.Text.Encoding]::GetEncoding(936).GetString($bytes) }
    $text = $text.TrimStart([char]0xFEFF)
    return [regex]::Split($text, "\r?\n")
}

function Split-KeyValue([string]$line) {
    $idx = $line.IndexOf($cColon)
    if ($idx -lt 0) { $idx = $line.IndexOf(':') }
    if ($idx -lt 0) { return $null }
    return [pscustomobject]@{
        Key   = $line.Substring(0, $idx).Trim().ToLowerInvariant()
        Value = $line.Substring($idx + 1).Trim()
    }
}

# --- optional release.config.json: titles to expect + lyric line default ----
$cfgTitles = @()
if ($Config) {
    if (-not (Test-Path -LiteralPath $Config)) { throw "config not found: $Config" }
    try {
        $cfgRaw = [System.IO.File]::ReadAllText($Config, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    } catch {
        throw "config is not valid JSON: $Config"
    }
    $cfgTitles = @(@($cfgRaw.tracks) | ForEach-Object { [string]$_.title } | Where-Object { $_ })
    if ($ExpectedLyricLines -le 0 -and $cfgRaw.defaults -and $cfgRaw.defaults.expected_lyric_lines) {
        $ExpectedLyricLines = [int]$cfgRaw.defaults.expected_lyric_lines
    }
}

# --- collect track units ---------------------------------------------------
$units = New-Object System.Collections.Generic.List[object]

foreach ($dir in (Get-ChildItem -LiteralPath $Root -Directory | Sort-Object Name)) {
    $txts = @(Get-ChildItem -LiteralPath $dir.FullName -Filter '*.txt' -File -ErrorAction SilentlyContinue)
    $wavs = @(Get-ChildItem -LiteralPath $dir.FullName -Filter '*.wav' -File -ErrorAction SilentlyContinue)
    if ($txts.Count -eq 0 -and $wavs.Count -eq 0) { continue }

    $name = $dir.Name
    $txt  = $txts | Where-Object { $_.BaseName -eq $name } | Select-Object -First 1
    if (-not $txt) { $txt = $txts | Select-Object -First 1 }
    $wav  = $wavs | Where-Object { $_.BaseName -eq $name } | Select-Object -First 1
    if (-not $wav) { $wav = $wavs | Select-Object -First 1 }

    $units.Add([pscustomobject]@{
        Name = $name
        Wav  = if ($wav) { $wav.FullName } else { '' }
        Txt  = if ($txt) { $txt.FullName } else { '' }
    })
}

foreach ($f in (Get-ChildItem -LiteralPath $Root -File | Where-Object { $_.Extension -in '.wav', '.txt' })) {
    $name = $f.BaseName
    $existing = $units | Where-Object { $_.Name -eq $name } | Select-Object -First 1
    if ($existing) {
        if ($f.Extension -eq '.wav' -and -not $existing.Wav) { $existing.Wav = $f.FullName }
        if ($f.Extension -eq '.txt' -and -not $existing.Txt) { $existing.Txt = $f.FullName }
        continue
    }
    $units.Add([pscustomobject]@{
        Name = $name
        Wav  = if ($f.Extension -eq '.wav') { $f.FullName } else { '' }
        Txt  = if ($f.Extension -eq '.txt') { $f.FullName } else { '' }
    })
}

if ($units.Count -eq 0) {
    $hint = "no tracks found under: $Root"
    $tracksSub = Join-Path $Root 'tracks'
    if ((Split-Path -Path $Root -Leaf) -ne 'tracks' -and (Test-Path -LiteralPath $tracksSub)) {
        $hint += " -- this looks like a release folder; -Root must point at its tracks subfolder: $tracksSub"
    } else {
        $hint += " -- expected <Release>\tracks\<TITLE>\<TITLE>.wav (or a flat folder of wav+txt)"
    }
    throw $hint
}

# --- parse each track ------------------------------------------------------
$rows    = New-Object System.Collections.Generic.List[object]
$errors  = New-Object System.Collections.Generic.List[string]
$warns   = New-Object System.Collections.Generic.List[string]

foreach ($u in $units) {
    if (-not $u.Wav -and $PendingDir) {
        $cand = Join-Path $PendingDir ($u.Name + '.wav')
        if (Test-Path -LiteralPath $cand) { $u.Wav = $cand }
        else {
            $any = Get-ChildItem -LiteralPath $PendingDir -Filter '*.wav' -File -ErrorAction SilentlyContinue |
                   Where-Object { $_.BaseName -eq $u.Name } | Select-Object -First 1
            if ($any) { $u.Wav = $any.FullName }
        }
    }
    if (-not $u.Wav) { $errors.Add("$($u.Name): no wav") }
    if (-not $u.Txt) { $warns.Add("$($u.Name): no lyrics txt") ; continue }

    $lines = Read-TextLines $u.Txt
    $firstBlank = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim().Length -eq 0) { $firstBlank = $i; break }
    }
    if ($firstBlank -lt 0) { $warns.Add("$($u.Name): no blank separator line in txt"); $firstBlank = $lines.Count }

    $title = $u.Name; $bpm = ''; $instrument = ''; $mood = ''
    for ($i = 0; $i -lt $firstBlank; $i++) {
        $kv = Split-KeyValue $lines[$i]
        if (-not $kv) { continue }
        if     ($kv.Key -eq $kTitle.ToLowerInvariant() -or $kv.Key -eq 'title')      { $title = $kv.Value }
        elseif ($kv.Key -eq $kInstrument.ToLowerInvariant() -or $kv.Key -eq 'instrument') { $instrument = $kv.Value }
        elseif ($kv.Key -eq $kMood.ToLowerInvariant() -or $kv.Key -eq 'mood')       { $mood = $kv.Value }
        elseif ($kv.Key -eq 'bpm')                                                  { $bpm = $kv.Value }
    }

    $lyrics = New-Object System.Collections.Generic.List[string]
    for ($i = $firstBlank + 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim().Length -gt 0) { $lyrics.Add($lines[$i].Trim()) }
    }
    if ($lyrics.Count -eq 0) { $warns.Add("$($u.Name): lyrics body is empty") }
    if ($ExpectedLyricLines -gt 0 -and $lyrics.Count -ne $ExpectedLyricLines) {
        $warns.Add("$($u.Name): lyric lines = $($lyrics.Count) (expected $ExpectedLyricLines)")
    }

    $rows.Add([pscustomobject]@{
        Title        = $title
        FileName     = $u.Name
        BPM          = $bpm
        Instrument   = $instrument
        Mood         = $mood
        LyricLines   = $lyrics.Count
        LyricPreview = (($lyrics | Select-Object -First 2) -join ' / ')
        HasWav       = [bool]$u.Wav
        WavPath      = $u.Wav
        TxtPath      = $u.Txt
    })
}

# --- optional cross-check against release.config.json ----------------------
if ($Config) {
    $rowTitles = @($rows | ForEach-Object { $_.Title })
    foreach ($t in $cfgTitles) {
        if ($rowTitles -notcontains $t) { $errors.Add("$t`: in config, missing on disk") }
    }
    foreach ($t in $rowTitles) {
        if ($cfgTitles -notcontains $t) { $warns.Add("$t`: on disk, not in config") }
    }
}

# --- outputs ---------------------------------------------------------------
$jsonPath = Join-Path $OutDir 'manifest.json'
$csvPath  = Join-Path $OutDir 'manifest.csv'
$data = @($rows | Sort-Object Title)
[System.IO.File]::WriteAllText($jsonPath, (ConvertTo-Json -InputObject $data -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText($csvPath, (($data | ConvertTo-Csv -NoTypeInformation) -join "`r`n"), (New-Object System.Text.UTF8Encoding($true)))

if (-not $Quiet) {
    Write-Output ("tracks   : {0}" -f $rows.Count)
    Write-Output ("with wav : {0}" -f @($rows | Where-Object { $_.HasWav }).Count)
    Write-Output ("with txt : {0}" -f @($rows | Where-Object { $_.TxtPath }).Count)
    foreach ($r in $data) {
        Write-Output ("  {0,-28} lines={1,-3} {2}" -f $r.Title, $r.LyricLines, ($r.Mood))
    }
    Write-Output ("manifest : {0}" -f $csvPath)
    if ($warns.Count -gt 0) {
        Write-Output '--- warnings ---'
        $warns | ForEach-Object { Write-Output ("  ! " + $_) }
    }
    if ($errors.Count -gt 0) {
        Write-Output '--- errors ---'
        $errors | ForEach-Object { Write-Output ("  x " + $_) }
    }
}

if ($errors.Count -gt 0) { exit 2 }
exit 0
