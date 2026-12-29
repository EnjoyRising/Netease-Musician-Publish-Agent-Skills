<#
.SYNOPSIS
  Batch-check wav files against the delivery spec (pcm_s16le / 44.1 kHz / stereo / duration).

.EXAMPLE
  ./verify-audio.ps1 -Root 'D:\music\<MONTH>-pending'
.EXAMPLE
  ./verify-audio.ps1 -Root 'D:\music\<MONTH>-pending' -MinSeconds 90 -SampleRate 44100
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Root,
    [int]$MinSeconds = 60,
    [int]$SampleRate = 44100,
    [int]$Channels = 2,
    [string]$Codec = 'pcm_s16le'
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Root)) { throw "root not found: $Root" }
$probe = (Get-Command ffprobe -ErrorAction SilentlyContinue)
if (-not $probe) {
    throw 'ffprobe not found in PATH. Install ffmpeg and re-run (winget install Gyan.FFmpeg).'
}

$files = Get-ChildItem -LiteralPath $Root -Filter '*.wav' -File -Recurse | Sort-Object Name
if ($files.Count -eq 0) { throw "no .wav found under: $Root" }

$results = New-Object System.Collections.Generic.List[object]

foreach ($f in $files) {
    $raw = & ffprobe -v error -select_streams a:0 `
        -show_entries 'stream=codec_name,sample_rate,channels' `
        -show_entries 'format=duration' -of json -- $f.FullName 2>$null
    $info = $null
    try { $info = ($raw -join "`n") | ConvertFrom-Json } catch { }

    $codecName = ''; $rate = 0; $ch = 0; $dur = 0.0
    if ($info) {
        if ($info.streams -and $info.streams.Count -gt 0) {
            $codecName = [string]$info.streams[0].codec_name
            $rate      = [int]$info.streams[0].sample_rate
            $ch        = [int]$info.streams[0].channels
        }
        if ($info.format -and $info.format.duration) { $dur = [double]$info.format.duration }
    }

    $problems = New-Object System.Collections.Generic.List[string]
    if ($codecName -ne $Codec)          { $problems.Add("codec=$codecName") }
    if ($rate -ne $SampleRate)          { $problems.Add("rate=$rate") }
    if ($ch -ne $Channels)              { $problems.Add("channels=$ch") }
    if ($dur -lt $MinSeconds)           { $problems.Add(("duration={0:N1}s" -f $dur)) }
    if ($dur -le 0)                     { $problems.Add('unreadable') }

    $results.Add([pscustomobject]@{
        Name     = $f.Name
        Codec    = $codecName
        Rate     = $rate
        Channels = $ch
        Seconds  = [math]::Round($dur, 1)
        Ok       = ($problems.Count -eq 0)
        Problems = ($problems -join '; ')
    })
}

$bad = @($results | Where-Object { -not $_.Ok })

$results | ForEach-Object {
    $flag = if ($_.Ok) { 'OK  ' } else { 'FAIL' }
    Write-Output ("{0} {1}  {2}/{3}ch  {4}s  {5}" -f $flag, $_.Name, $_.Codec, $_.Channels, $_.Seconds, $_.Problems)
}

Write-Output '---'
Write-Output ("total  : {0}" -f $results.Count)
Write-Output ("passed : {0}" -f ($results.Count - $bad.Count))
Write-Output ("failed : {0}" -f $bad.Count)

if ($bad.Count -gt 0) { exit 1 }
exit 0
