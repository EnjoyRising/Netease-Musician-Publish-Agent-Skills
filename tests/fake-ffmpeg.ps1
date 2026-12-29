<#
.SYNOPSIS
    Test double for ffmpeg: emits loudness JSON, peak numbers, and fake wav files.

.DESCRIPTION
    The repo is often checked on machines without ffmpeg, but the parsing and
    verdict logic in scripts/to-wav.ps1 still deserves a real test. This shim
    imitates the two ffmpeg invocations that matter:

      ... -af loudnorm=...:print_format=json -f null -   -> JSON on stderr
      ... -af volumedetect -f null -                     -> max_volume on stderr
      ... -i <in> ... <out>.wav                          -> writes a silent wav

    Numbers are chosen from the input file name so a test can pick a pass case
    and a fail case without any audio tooling:
      *hot*    true peak +0.8 dBTP, -8.0 LUFS   (flagged HOT)
      *quiet*  -22.0 LUFS                       (flagged LOUDNESS)
      *clip*   max_volume 0.0 dB                (flagged CLIPPED)
      anything -14.2 LUFS, -1.6 dBTP, -1.2 dB   (OK)

    Never use this for real releases: it produces silence, not music.

    No param() block on purpose: ffmpeg flags like -hide_banner would otherwise be
    parsed as script parameters. Everything arrives in $args and is read by hand.
#>
$ErrorActionPreference = 'Stop'

$ArgList = @($args)

$input_path = ''
$out_path = ''
$af = ''
for ($i = 0; $i -lt $ArgList.Count; $i++) {
    $a = $ArgList[$i]
    if ($a -eq '-i' -and $i + 1 -lt $ArgList.Count) { $input_path = $ArgList[$i + 1]; continue }
    if ($a -eq '-af' -and $i + 1 -lt $ArgList.Count) { $af = $ArgList[$i + 1]; continue }
    if ($a -like '*.wav' -and $a -notlike '*.tmp.wav' -and $a -notlike '-*') { $out_path = $a }
}
if ($input_path -like '*.tmp.wav') { $input_path = $input_path }
if ($ArgList -contains 'null' -and $af -eq '') { $out_path = '' }

$name = [System.IO.Path]::GetFileNameWithoutExtension($input_path)

function Emit([string]$line) { [Console]::Error.WriteLine($line) }

if ($af -like '*print_format=json*') {
    $i = -14.2; $tp = -1.6; $lra = 6.4
    if ($name -like '*hot*')   { $i = -8.0;  $tp = 0.8 }
    if ($name -like '*quiet*') { $i = -22.0; $tp = -6.0 }
    Emit 'Input Integrated:    -14.2 LUFS'
    Emit '{'
    Emit ('  "input_i" : "{0}",' -f $i)
    Emit ('  "input_tp" : "{0}",' -f $tp)
    Emit ('  "input_lra" : "{0}",' -f $lra)
    Emit '  "input_thresh" : "-24.5",'
    Emit '  "output_i" : "-14.0"'
    Emit '}'
    exit 0
}

if ($af -like '*volumedetect*') {
    $peak = if ($name -like '*clip*') { '0.0' } else { '-1.2' }
    Emit ('max_volume: {0} dB' -f $peak)
    Emit 'mean_volume: -18.3 dB'
    exit 0
}

if ($out_path -and $out_path -notlike '*\null*') {
    # 1 second of silence: 44100 Hz, stereo, 16 bit
    $sampleRate = 44100
    $channels = 2
    $bits = 16
    $dataBytes = $sampleRate * $channels * [int]($bits / 8)
    $header = New-Object byte[] 44
    [Array]::Copy([System.Text.Encoding]::ASCII.GetBytes('RIFF'), 0, $header, 0, 4)
    [BitConverter]::GetBytes([int](36 + $dataBytes)).CopyTo($header, 4)
    [Array]::Copy([System.Text.Encoding]::ASCII.GetBytes('WAVEfmt '), 0, $header, 8, 8)
    [BitConverter]::GetBytes([int]16).CopyTo($header, 16)
    [BitConverter]::GetBytes([int16]1).CopyTo($header, 20)
    [BitConverter]::GetBytes([int16]$channels).CopyTo($header, 22)
    [BitConverter]::GetBytes([int]$sampleRate).CopyTo($header, 24)
    [BitConverter]::GetBytes([int]($sampleRate * $channels * 2)).CopyTo($header, 28)
    [BitConverter]::GetBytes([int16]($channels * 2)).CopyTo($header, 32)
    [BitConverter]::GetBytes([int16]$bits).CopyTo($header, 34)
    [Array]::Copy([System.Text.Encoding]::ASCII.GetBytes('data'), 0, $header, 36, 4)
    [BitConverter]::GetBytes([int]$dataBytes).CopyTo($header, 40)
    $all = New-Object byte[] (44 + $dataBytes)
    [Array]::Copy($header, 0, $all, 0, 44)
    [System.IO.File]::WriteAllBytes($out_path, $all)
    exit 0
}

Emit 'fake ffmpeg: nothing to do'
exit 0
