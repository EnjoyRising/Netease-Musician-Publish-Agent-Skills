#requires -Version 7.0
<#
.SYNOPSIS
    Build a disposable fixture tree for the smoke test. No real audio is used.

.DESCRIPTION
    Creates:
      <Root>\<Release>\tracks\<Title>\<Title>.wav     fake bytes, never decoded
      <Root>\<Release>\tracks\<Title>\<Title>.txt     meta lines + 4 lyric lines
      <Root>\<Release>\cover.jpg
      <Root>\<Release>\_raw\...                       process dir, must stay out of the archive
      <Root>\<Release>\_batch-01\...                 process dir, must stay out of the archive

    Everything written here is ASCII, so the script runs under any console code page.
    Nothing outside <Root> is touched.

.PARAMETER Root
    Parent directory. Default: %TEMP%\ncm-smoke. Removed and recreated on every run.

.PARAMETER Release
    Release folder name. Default: SmokeEP.

.PARAMETER Tracks
    Number of fake tracks. Default: 3.

.EXAMPLE
    ./tests/make-fixture.ps1 -Root D:\tmp\fx -Tracks 5
#>
param(
    [string]$Root = (Join-Path ([System.IO.Path]::GetTempPath()) 'ncm-smoke'),
    [string]$Release = 'SmokeEP',
    [int]$Tracks = 3,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)

if (Test-Path -LiteralPath $Root) { Remove-Item -LiteralPath $Root -Recurse -Force }
$relDir = Join-Path $Root $Release
$tracksDir = Join-Path $relDir 'tracks'
New-Item -ItemType Directory -Path $tracksDir -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $relDir '_raw') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $relDir '_batch-01') -Force | Out-Null

$wavBytes = New-Object byte[] 2048
for ($i = 0; $i -lt 44; $i++) { $wavBytes[$i] = 0 }
# Minimal RIFF/WAVE header so file viewers do not choke on it.
$riff = [System.Text.Encoding]::ASCII.GetBytes('RIFF')
[Array]::Copy($riff, 0, $wavBytes, 0, 4)
$wave = [System.Text.Encoding]::ASCII.GetBytes('WAVEfmt ')
[Array]::Copy($wave, 0, $wavBytes, 8, 8)

for ($t = 1; $t -le $Tracks; $t++) {
    $title = 'Track{0:D2}' -f $t
    $dir = Join-Path $tracksDir $title
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    [System.IO.File]::WriteAllBytes((Join-Path $dir "$title.wav"), $wavBytes)

    $lyric = @(
        "Title: $title"
        'BPM: 88'
        'Instrument: piano'
        'Mood: calm'
        ''
        'first line of the chorus here'
        'second line keep it simple'
        'third line repeats the motif'
        'fourth line closes the phrase'
    ) -join "`n"
    [System.IO.File]::WriteAllText((Join-Path $dir "$title.txt"), $lyric, $utf8)
}

[System.IO.File]::WriteAllText((Join-Path $relDir 'cover.jpg'), 'fake-cover', $utf8)

# Process dirs must be excluded from the archive, so put something in them.
foreach ($d in @('_raw', '_batch-01')) {
    [System.IO.File]::WriteAllBytes((Join-Path (Join-Path $relDir $d) 'stale.bin'), [byte[]](1, 2, 3))
}

if (-not $Quiet) {
    Write-Output ("fixture   : {0}" -f $relDir)
    Write-Output ("tracks    : {0}" -f $Tracks)
}
Write-Output $relDir
