<#
.SYNOPSIS
    Transcode audio to release-ready WAV and report loudness / true peak / clipping.

.DESCRIPTION
    AI generators hand you m4a; the platform wants pcm_s16le / 44.1 kHz / stereo.
    Doing that by hand every time invites two silent failures: a track that is too
    quiet to pass review, and a track that clips because the generator rendered it
    hot. This script does both jobs in one pass per file.

    -OutDir is created when missing (a first run should not die on a folder that
    does not exist yet); if it cannot be created the error says so explicitly.

    Per file it:
      1. measures integrated loudness and true peak (ffmpeg loudnorm analysis)
      2. measures sample peak to detect clipping (ffmpeg volumedetect)
      3. transcodes to <OutDir>\<name>\<name>.wav  (pcm_s16le, 44.1 kHz, 2 ch)
         one folder per track, because that is what build-manifest.ps1 and the
         upload hand-off expect; -Flat writes <OutDir>\<name>.wav instead for
         throwaway listening copies
         with -Apply it also normalises to -TargetLufs / -TruePeak in the same pass

    Verdict per file, exit code is about the batch:
      0  every file within tolerance (or normalised by -Apply)
      1  at least one file out of tolerance, clipped, or failed to transcode
      2  can not run: no ffmpeg, bad path, bad argument, -OutDir can not be created

    Thresholds: |LUFS - TargetLufs| > 1.5 dB is flagged; true peak above
    -TruePeak is flagged; sample peak >= 0 dBFS is reported as clipping.

.PARAMETER Root
    Folder to scan (recursive). Args: .m4a .mp3 .wav .flac .aac .ogg .opus .aiff

.PARAMETER OutDir
    Where the wav files land. Defaults to -Root. Each track gets its own
    sub-folder named after the source file: <OutDir>\<name>\<name>.wav.

.PARAMETER Flat
    Write <OutDir>\<name>.wav without the per-track sub-folder. Only for quick
    listening copies -- the release tree must keep the folder form.

.PARAMETER TargetLufs
    Integrated loudness target. Default -14 (streaming convention).

.PARAMETER TruePeak
    True peak ceiling in dBTP. Default -1.

.PARAMETER Apply
    Normalise while transcoding (one-pass loudnorm). Without it the script only
    measures and reports, which is what you want when the source is already right.

.PARAMETER DryRun
    Measure only, write nothing.

.PARAMETER PassThrough
    Source is already a compliant wav rendered natively by the generator: copy the
    bytes to the release tree without re-encoding or filtering, and do not touch
    ffmpeg at all (the spec check reads the RIFF header in pure PowerShell).
    Non-wav input is rejected with exit 2 -- sending an mp3 through this switch
    would silently keep it lossy. Loudness is NOT measured on this path; run the
    normal mode when you want a loudness verdict, or re-render.

.PARAMETER Ffmpeg
    Explicit ffmpeg path. A .ps1 path is invoked through pwsh (test shims).

.EXAMPLE
    pwsh ./scripts/to-wav.ps1 -Root 'D:\music\my-ep\_raw' -OutDir 'D:\music\my-ep\tracks'
.EXAMPLE
    pwsh ./scripts/to-wav.ps1 -Root 'D:\music\my-ep\_raw' -Apply -DryRun
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Root,
    [string]$OutDir,
    [switch]$Flat,
    [double]$TargetLufs = -14,
    [double]$TruePeak = -1,
    [switch]$Apply,
    [switch]$DryRun,
    [string]$Ffmpeg,
    [switch]$Quiet,
    [switch]$PassThrough,
    [int]$MinSeconds = 0
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Root)) { Write-Output ("ERROR root not found: {0}" -f $Root); exit 2 }
$Root = (Resolve-Path -LiteralPath $Root).Path
if (-not $OutDir) { $OutDir = $Root }
$madeOutDir = $false
if (-not (Test-Path -LiteralPath $OutDir)) {
    try {
        New-Item -ItemType Directory -Path $OutDir -Force -ErrorAction Stop | Out-Null
        $madeOutDir = $true
    } catch {
        Write-Output ("ERROR out dir missing and could not be created: {0}" -f $OutDir)
        Write-Output 'HINT  create it yourself first, or point -OutDir at a folder that exists:'
        Write-Output ('      New-Item -ItemType Directory -Force -Path "{0}"' -f $OutDir)
        exit 2
    }
}
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path

# --- pass-through mode -------------------------------------------------------
# Source is already a compliant wav (rendered natively by the generator): copy
# the bytes, never re-encode, never filter, and do not require ffmpeg at all.
# Spec check reads the RIFF header directly, so this path works on a bare box.
function Read-WavHeader([string]$path) {
    $fs = [System.IO.File]::OpenRead($path)
    try {
        $br = New-Object System.IO.BinaryReader($fs)
        if ($fs.Length -lt 44) { return $null }
        $riff = [System.Text.Encoding]::ASCII.GetString($br.ReadBytes(4))
        $null = $br.ReadInt32()
        $wave = [System.Text.Encoding]::ASCII.GetString($br.ReadBytes(4))
        if ($riff -ne 'RIFF' -or $wave -ne 'WAVE') { return $null }
        $fmt = $null
        $dataSize = -1
        while (($fs.Position + 8) -le $fs.Length) {
            $id = [System.Text.Encoding]::ASCII.GetString($br.ReadBytes(4))
            $sz = $br.ReadInt32()
            if ($id -eq 'fmt ') {
                $audioFormat = $br.ReadInt16()
                $channels = $br.ReadInt16()
                $rate = $br.ReadInt32()
                $null = $br.ReadInt32()
                $null = $br.ReadInt16()
                $bits = $br.ReadInt16()
                $rest = $sz - 16
                if ($rest -gt 0) { $null = $br.ReadBytes($rest) }
                $fmt = [pscustomobject]@{ Format = $audioFormat; Channels = $channels; Rate = $rate; Bits = $bits }
            } elseif ($id -eq 'data') {
                $dataSize = $sz
                if ($dataSize -le 0 -or ($fs.Position + $dataSize) -gt $fs.Length) {
                    $dataSize = $fs.Length - $fs.Position
                }
                break
            } else {
                $jump = $sz + ($sz % 2)
                if (($fs.Position + $jump) -gt $fs.Length) { break }
                $null = $fs.Seek($jump, 'Current')
            }
            if ($sz % 2 -eq 1) { $null = $br.ReadByte() }
        }
        if ($null -eq $fmt -or $dataSize -lt 0) { return $null }
        $blockAlign = $fmt.Channels * ($fmt.Bits / 8)
        if ($blockAlign -le 0) { return $null }
        return [pscustomobject]@{
            Format     = $fmt.Format
            Channels   = $fmt.Channels
            Rate       = $fmt.Rate
            Bits       = $fmt.Bits
            DataBytes  = $dataSize
            Seconds    = [math]::Round($dataSize / ($blockAlign * $fmt.Rate), 1)
        }
    } finally {
        $fs.Dispose()
    }
}

if ($PassThrough) {
    $extsPass = @('.m4a', '.mp3', '.wav', '.flac', '.aac', '.ogg', '.opus', '.aiff')
    $wavFiles = @(Get-ChildItem -LiteralPath $Root -File -Recurse |
        Where-Object { $_.Extension.ToLowerInvariant() -eq '.wav' } | Sort-Object Name)
    if ($wavFiles.Count -eq 0) {
        Write-Output ("ERROR no .wav under: {0}" -f $Root)
        Write-Output 'HINT  -PassThrough only copies native wav; other formats need a transcode without this switch.'
        exit 2
    }
    $others = @(Get-ChildItem -LiteralPath $Root -File -Recurse |
        Where-Object { $extsPass -contains $_.Extension.ToLowerInvariant() -and $_.Extension.ToLowerInvariant() -ne '.wav' })
    if ($others.Count -gt 0) {
        foreach ($o in $others) { Write-Output ("ERROR not wav, cannot pass through: {0}" -f $o.Name) }
        Write-Output 'HINT  drop -PassThrough for those files so they get transcoded, or re-render them as wav.'
        exit 2
    }
    $badSpec = 0
    $copyFail = 0
    $rowsPt = New-Object System.Collections.Generic.List[object]
    foreach ($f in $wavFiles) {
        $h = Read-WavHeader $f.FullName
        if ($null -eq $h) {
            $rowsPt.Add([pscustomobject]@{ Name = $f.Name; Rate = ''; Ch = ''; Bits = ''; Sec = ''; State = 'UNREADABLE'; Out = '' })
            $badSpec++
            continue
        }
        $state = 'COPY'
        if ($h.Format -ne 1) { $state = 'NOT_PCM16' }
        elseif ($h.Rate -ne 44100) { $state = 'RATE' }
        elseif ($h.Channels -ne 2) { $state = 'CHANNELS' }
        elseif ($h.Bits -ne 16) { $state = 'BITS' }
        if ($MinSeconds -gt 0 -and $h.Seconds -lt $MinSeconds) { $state = 'SHORT' }
        if ($Flat) {
            $outPath = Join-Path $OutDir (($f.BaseName) + '.wav')
        } else {
            $trackDir = Join-Path $OutDir $f.BaseName
            if (-not $DryRun -and -not (Test-Path -LiteralPath $trackDir)) {
                New-Item -ItemType Directory -Path $trackDir -Force -ErrorAction Stop | Out-Null
            }
            $outPath = Join-Path $trackDir (($f.BaseName) + '.wav')
        }
        if (-not $DryRun -and $state -eq 'COPY') {
            $same = $false
            if (Test-Path -LiteralPath $outPath) {
                $same = ((Get-Item -LiteralPath $outPath).Length -eq $f.Length) -and
                        ((Get-FileHash -LiteralPath $outPath).Hash -eq (Get-FileHash -LiteralPath $f.FullName).Hash)
            }
            if (-not $same) {
                try { Copy-Item -LiteralPath $f.FullName -Destination $outPath -Force -ErrorAction Stop }
                catch { $state = 'COPY_FAILED'; $copyFail++ }
            } else { $state = 'COPY_SAME' }
        }
        if ($state -in @('NOT_PCM16', 'RATE', 'CHANNELS', 'BITS', 'SHORT', 'UNREADABLE')) { $badSpec++ }
        $rowsPt.Add([pscustomobject]@{
            Name  = $f.Name
            Rate  = $h.Rate
            Ch    = $h.Channels
            Bits  = $h.Bits
            Sec   = $h.Seconds
            State = $state
            Out   = if ($DryRun) { '' } else { $outPath }
        })
    }
    if (-not $Quiet) {
        Write-Output 'mode    : pass-through (bytes copied, no transcode, no ffmpeg)'
        Write-Output ('files   : {0}' -f $wavFiles.Count)
        Write-Output ('outdir  : {0}{1}' -f $OutDir, $(if ($madeOutDir) { '  (created just now)' } else { '' }))
        Write-Output 'name                          rate  ch bits    sec   state'
        foreach ($r in $rowsPt) {
            Write-Output ('{0,-28} {1,5} {2,3} {3,4} {4,6}   {5}' -f $r.Name, $r.Rate, $r.Ch, $r.Bits, $r.Sec, $r.State)
        }
        Write-Output '---'
        if ($copyFail -gt 0) { Write-Output ("SUMMARY: {0} file(s) failed to copy, {1} spec problem(s)" -f $copyFail, $badSpec) }
        elseif ($badSpec -gt 0) { Write-Output ("SUMMARY: {0} file(s) off spec (need pcm 16-bit / 44100 / 2ch); loudness NOT measured" -f $badSpec) }
        else { Write-Output 'SUMMARY: all copied as-is (loudness NOT measured; re-render or use -Apply if it needs normalising)' }
    }
    if ($copyFail -gt 0) { exit 1 }
    if ($badSpec -gt 0) { exit 1 }
    exit 0
}

# --- locate ffmpeg ----------------------------------------------------------
function Find-Ffmpeg([string]$explicit) {
    if ($explicit) {
        if (Test-Path -LiteralPath $explicit) { return (Resolve-Path -LiteralPath $explicit).Path }
        return $null
    }
    $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $fixed = @(
        "$env:LOCALAPPDATA\Microsoft\WinGet\Links\ffmpeg.exe",
        'C:\ProgramData\chocolatey\bin\ffmpeg.exe',
        'C:\ffmpeg\bin\ffmpeg.exe',
        'C:\Program Files\ffmpeg\bin\ffmpeg.exe'
    )
    foreach ($c in $fixed) { if (Test-Path -LiteralPath $c) { return $c } }
    return $null
}

$ff = Find-Ffmpeg $Ffmpeg
if (-not $ff) {
    Write-Output 'ERROR ffmpeg not found. Install it (winget install Gyan.FFmpeg) or pass -Ffmpeg <path>.'
    Write-Output 'HINT  without ffmpeg you can still publish, but you must check duration and loudness by ear, and say so in the hand-off.'
    exit 2
}

# --- run ffmpeg, capture stderr (where it writes both logs and json) --------
function Invoke-Ffmpeg([string]$exe, [string[]]$ffArgs) {
    $out = ''
    $code = 0
    if ($exe -like '*.ps1') {
        $out = (& pwsh -NoProfile -File $exe @ffArgs 2>&1 | Out-String)
        $code = $LASTEXITCODE
    } else {
        $out = (& $exe @ffArgs 2>&1 | Out-String)
        $code = $LASTEXITCODE
    }
    return [pscustomobject]@{ Output = $out; Code = $code }
}

function Get-Loudness([string]$file) {
    $filter = 'loudnorm=I={0}:TP={1}:LRA=11:print_format=json' -f $TargetLufs, $TruePeak
    $r = Invoke-Ffmpeg $ff @('-hide_banner', '-nostats', '-i', $file, '-af', $filter, '-f', 'null', '-')
    $m = [regex]::Matches($r.Output, '(?s)\{[^{}]*"input_i"[^{}]*\}')
    if ($m.Count -eq 0) { return $null }
    try { $j = $m[$m.Count - 1].Value | ConvertFrom-Json } catch { return $null }
    return [pscustomobject]@{
        Lufs = [double]$j.input_i
        Tp   = [double]$j.input_tp
        Lra  = [double]$j.input_lra
        Raw  = $r.Output
    }
}

function Get-SamplePeak([string]$file) {
    $r = Invoke-Ffmpeg $ff @('-hide_banner', '-nostats', '-i', $file, '-af', 'volumedetect', '-f', 'null', '-')
    $m = [regex]::Match($r.Output, 'max_volume:\s*(-?[\d.]+)\s*dB')
    if (-not $m.Success) { return $null }
    return [double]$m.Groups[1].Value
}

# --- collect inputs ---------------------------------------------------------
$exts = @('.m4a', '.mp3', '.wav', '.flac', '.aac', '.ogg', '.opus', '.aiff')
$files = @(Get-ChildItem -LiteralPath $Root -File -Recurse | Where-Object { $exts -contains $_.Extension.ToLowerInvariant() } | Sort-Object Name)
if ($files.Count -eq 0) { Write-Output ("ERROR no audio files under: {0}" -f $Root); exit 2 }

$bad = 0
$failed = 0
$rows = New-Object System.Collections.Generic.List[object]

foreach ($f in $files) {
    $loud = Get-Loudness $f.FullName
    if ($null -eq $loud) {
        $rows.Add([pscustomobject]@{ Name = $f.Name; Lufs = ''; Tp = ''; Peak = ''; State = 'UNREADABLE'; Out = '' })
        $failed++
        continue
    }
    $peak = Get-SamplePeak $f.FullName

    $state = 'OK'
    if ([math]::Abs($loud.Lufs - $TargetLufs) -gt 1.5) { $state = 'LOUDNESS' }
    if ($loud.Tp -gt $TruePeak) { $state = 'HOT' }
    if ($null -ne $peak -and $peak -ge 0) { $state = 'CLIPPED' }

    if ($Flat) {
        $outPath = Join-Path $OutDir (($f.BaseName) + '.wav')
    } else {
        $trackDir = Join-Path $OutDir $f.BaseName
        if (-not $DryRun -and -not (Test-Path -LiteralPath $trackDir)) {
            New-Item -ItemType Directory -Path $trackDir -Force -ErrorAction Stop | Out-Null
        }
        $outPath = Join-Path $trackDir (($f.BaseName) + '.wav')
    }
    if (-not $DryRun -and $f.Extension.ToLowerInvariant() -ne '.wav') {
        $av = @('-y', '-v', 'error', '-i', $f.FullName, '-map', '0:a:0', '-c:a', 'pcm_s16le', '-ar', '44100', '-ac', '2')
        if ($Apply) { $av += @('-af', ('loudnorm=I={0}:TP={1}:LRA=11' -f $TargetLufs, $TruePeak)) }
        $av += $outPath
        $r = Invoke-Ffmpeg $ff $av
        if ($r.Code -ne 0) { $state = 'TRANSCODE_FAILED'; $failed++ }
        elseif ($Apply -and $state -ne 'CLIPPED') { $state = 'NORMALISED' }
    } elseif (-not $DryRun) {
        # already a wav: only rewrite when -Apply asked for normalisation
        if ($Apply) {
            $tmp = $outPath + '.tmp.wav'
            $av = @('-y', '-v', 'error', '-i', $f.FullName, '-map', '0:a:0', '-c:a', 'pcm_s16le', '-ar', '44100', '-ac', '2',
                    '-af', ('loudnorm=I={0}:TP={1}:LRA=11' -f $TargetLufs, $TruePeak), $tmp)
            $r = Invoke-Ffmpeg $ff $av
            if ($r.Code -ne 0) { $state = 'TRANSCODE_FAILED'; $failed++ }
            else { Move-Item -LiteralPath $tmp -Destination $outPath -Force; if ($state -ne 'CLIPPED') { $state = 'NORMALISED' } }
        }
    }

    if ($state -in @('LOUDNESS', 'HOT', 'CLIPPED')) { $bad++ }
    $rows.Add([pscustomobject]@{
        Name  = $f.Name
        Lufs  = ('{0:N1}' -f $loud.Lufs)
        Tp    = ('{0:N1}' -f $loud.Tp)
        Peak  = if ($null -ne $peak) { ('{0:N1}' -f $peak) } else { '' }
        State = $state
        Out   = if ($DryRun) { '' } else { $outPath }
    })
}

# --- report -----------------------------------------------------------------
if (-not $Quiet) {
    Write-Output ('ffmpeg  : {0}' -f $ff)
    Write-Output ('target  : {0} LUFS, true peak <= {1} dBTP{2}' -f $TargetLufs, $TruePeak, $(if ($Apply) { ', normalise on' } else { '' }))
    Write-Output ('files   : {0}' -f $files.Count)
    Write-Output ('outdir  : {0}{1}' -f $OutDir, $(if ($madeOutDir) { '  (created just now)' } else { '' }))
    Write-Output 'name                          lufs    tp   peak   state'
    foreach ($r in $rows) {
        Write-Output ('{0,-28} {1,6} {2,5} {3,6}   {4}' -f $r.Name, $r.Lufs, $r.Tp, $r.Peak, $r.State)
    }
    Write-Output '---'
    if ($failed -gt 0) { Write-Output ("SUMMARY: {0} file(s) failed, {1} out of tolerance" -f $failed, $bad) }
    elseif ($bad -gt 0) { Write-Output ("SUMMARY: {0} file(s) out of tolerance -- re-render or use -Apply" -f $bad) }
    else { Write-Output 'SUMMARY: all within tolerance' }
}

if ($failed -gt 0 -or $bad -gt 0) { exit 1 }
exit 0
