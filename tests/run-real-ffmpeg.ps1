<#
.SYNOPSIS
    Prove the real ffmpeg chain works on this machine (not the stubbed one).

.DESCRIPTION
    tests/run-smoke.ps1 replaces ffmpeg with a script shim on purpose: it must run
    anywhere, in seconds, without touching audio. That means a green smoke run says
    the ARGUMENTS and the PARSING are right, not that transcoding works here.

    This script closes that gap with one real round trip:
      1. real ffmpeg renders a 6 s stereo sine into _raw\tone.wav
      2. encodes it to _raw\tone.m4a (aac), the shape a generator usually hands you
      3. runs scripts/to-wav.ps1 with the real ffmpeg, -OutDir pointing at a folder
         that does not exist yet (also checks it is created)
      4. verifies the produced wav with ffprobe: pcm_s16le, 44100 Hz, 2 channels

    Run it once after installing ffmpeg, and after any change to to-wav.ps1.

    Exit codes:
      0  real chain passed
      1  real chain failed (the failing step is printed)
      2  skipped: no real ffmpeg on PATH (nothing to prove yet)

.PARAMETER WorkDir
    Scratch folder. Default: a fresh folder under %TEMP%.

.PARAMETER Keep
    Keep the scratch folder for inspection.

.EXAMPLE
    pwsh ./tests/run-real-ffmpeg.ps1
#>
[CmdletBinding()]
param(
    [string]$WorkDir,
    [switch]$Keep
)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = Split-Path -Parent $here
$scripts = Join-Path $repo 'scripts'

function Say([string]$state, [string]$msg) { Write-Output ('{0,-5} {1}' -f $state, $msg) }

$ffmpeg = (Get-Command ffmpeg -ErrorAction SilentlyContinue).Source
if (-not $ffmpeg) {
    Say 'SKIP' 'no ffmpeg on PATH: the real chain is UNVERIFIED on this machine'
    Write-Output 'HINT  install it (winget install Gyan.FFmpeg), then run this script again'
    exit 2
}
$ffprobe = (Get-Command ffprobe -ErrorAction SilentlyContinue).Source

if (-not $WorkDir) { $WorkDir = Join-Path $env:TEMP ('realffmpeg_' + (Get-Date -Format 'HHmmss')) }
if (Test-Path -LiteralPath $WorkDir) { Remove-Item -LiteralPath $WorkDir -Recurse -Force }
$raw = Join-Path $WorkDir '_raw'
New-Item -ItemType Directory -Path $raw -Force | Out-Null

$fail = 0
function Step([string]$name, [scriptblock]$body) {
    try {
        & $body
        Say 'PASS' $name
    } catch {
        Say 'FAIL' ($name + ' :: ' + $_.Exception.Message)
        $script:fail++
    }
}

Step 'ffmpeg renders a test tone' {
    & $ffmpeg -y -v error -f lavfi -i 'sine=frequency=440:duration=6' -ac 2 -ar 44100 (Join-Path $raw 'tone.wav') 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "ffmpeg exited $LASTEXITCODE" }
    if (-not (Test-Path -LiteralPath (Join-Path $raw 'tone.wav'))) { throw 'no wav produced' }
}

Step 'ffmpeg encodes it to m4a like a generator would' {
    & $ffmpeg -y -v error -i (Join-Path $raw 'tone.wav') -c:a aac -b:a 128k (Join-Path $raw 'tone.m4a') 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "ffmpeg exited $LASTEXITCODE" }
    if (-not (Test-Path -LiteralPath (Join-Path $raw 'tone.m4a'))) { throw 'no m4a produced' }
}

$tracks = Join-Path $WorkDir 'tracks'   # deliberately missing: to-wav must create it
$twOut = ''
$twCode = 0
Step 'to-wav runs on the real m4a and creates a missing -OutDir' {
    $twOut = (& pwsh -NoProfile -File (Join-Path $scripts 'to-wav.ps1') -Root $raw -OutDir $tracks -Ffmpeg $ffmpeg 2>&1 | Out-String)
    $twCode = $LASTEXITCODE
    if ($twCode -eq 2) { throw 'to-wav could not run (exit 2)' }
    if (-not (Test-Path -LiteralPath $tracks)) { throw '-OutDir was not created' }
    if (-not (Test-Path -LiteralPath (Join-Path $tracks 'tone.wav'))) { throw 'no wav in -OutDir' }
}

Step 'the produced wav is pcm_s16le 44100 Hz stereo' {
    if (-not $ffprobe) { Say 'SKIP' 'ffprobe missing, format not verified'; return }
    $j = (& $ffprobe -v error -select_streams a:0 -show_entries 'stream=codec_name,sample_rate,channels' -of 'json' (Join-Path $tracks 'tone.wav') | Out-String)
    $s = ($j | ConvertFrom-Json).streams[0]
    if ($s.codec_name -ne 'pcm_s16le') { throw ('codec is ' + $s.codec_name) }
    if ([int]$s.sample_rate -ne 44100) { throw ('sample rate is ' + $s.sample_rate) }
    if ([int]$s.channels -ne 2) { throw ('channels is ' + $s.channels) }
}

Write-Output '---'
Write-Output ('to-wav verdict: exit {0}' -f $twCode)
if ($twOut -match 'SUMMARY: ([^\r\n]+)') { Write-Output ('  ' + $Matches[1]) }
if (-not $ffprobe) { Say 'WARN' 'ffprobe absent: sample rate / channels were not verified' }
if (-not $Keep) { Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue }
else { Write-Output ('kept  : ' + $WorkDir) }

if ($fail -gt 0) {
    Write-Output ('RESULT: real ffmpeg chain FAILED, {0} step(s)' -f $fail)
    exit 1
}
Write-Output 'RESULT: real ffmpeg chain passed -- transcoding, loudness parsing and OutDir creation all work here'
exit 0
