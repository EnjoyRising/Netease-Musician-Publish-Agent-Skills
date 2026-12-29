<#
.SYNOPSIS
  Package one release: merge pending wavs into per-track folders, pack as zip, then
  run the three-step verification.

.DESCRIPTION
  Target shape: <Release>.zip -> <Release>\tracks\<TITLE>\<TITLE>.wav + .txt, plus a
  cover at the top. The tracks\ level is not decoration: every other script and
  the docs use <Release>\tracks as the list root, so a package without it cannot be
  diffed or re-verified after unpacking.

  Zip is the only format. It needs nothing installed, every OS opens it, and the
  integrity check is a full decompress -- weaker than a repair-capable test, but
  there is no external tool to lose.

  Scratch space lives in the skill's own cache folder (<skill>\cache by default),
  not in %TEMP%: re-runs are easier to inspect and the whole cache can be thrown
  away from one known place. -CacheDir overrides the location.

  Source folders are only removed when -DeleteSource is passed AND all checks pass.
  ASCII-only on purpose (see build-manifest.ps1 for why).

.EXAMPLE
  ./package-release.ps1 -SourceDir 'D:\music\my-ep' -PendingDir 'D:\music\my-ep-pending'
.EXAMPLE
  ./package-release.ps1 -SourceDir 'D:\music\my-single' -DeleteSource
.EXAMPLE
  ./package-release.ps1 -SourceDir 'D:\music\my-ep' -Out 'D:\music\my-ep.zip'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$SourceDir,
    [string]$Out,
    [string]$PendingDir,
    [string]$SampleEntry,
    [string]$CacheDir,
    [switch]$SkipPack,
    [switch]$DeleteSource,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $SourceDir)) { throw "source dir not found: $SourceDir" }
$SourceDir = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')
$releaseName = Split-Path -Path $SourceDir -Leaf
$parentDir = Split-Path -Path $SourceDir -Parent

function Format-Size([long]$bytes) {
    if ($bytes -ge 1GB) { return ('{0:N2} GiB' -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N1} MiB' -f ($bytes / 1MB)) }
    if ($bytes -ge 1KB) { return ('{0:N0} KiB' -f ($bytes / 1KB)) }
    return ('{0} B' -f $bytes)
}

function Get-DirSize([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return 0 }
    $sum = (Get-ChildItem -LiteralPath $path -Recurse -File -ErrorAction SilentlyContinue |
            Measure-Object Length -Sum).Sum
    if ($null -eq $sum) { return 0 }
    return [long]$sum
}

# --- cache folder (skill\cache by default) ---------------------------------
if (-not $CacheDir) { $CacheDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'cache' }
try {
    if (-not (Test-Path -LiteralPath $CacheDir)) { New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null }
    $CacheDir = (Resolve-Path -LiteralPath $CacheDir).Path
} catch {
    Write-Output ("error     : cannot use cache folder: {0}" -f $CacheDir)
    Write-Output '            pass -CacheDir with a writable absolute path'
    exit 2
}
Write-Output ("cache     : {0}" -f $CacheDir)

if (-not $Out) { $Out = Join-Path $parentDir ($releaseName + '.zip') }

Write-Output 'mode      : zip (only format; integrity = full decompress, no repair)'
Write-Output ("release   : {0}" -f $releaseName)

# --- step 1: merge pending wavs -------------------------------------------
if ($PendingDir -and (Test-Path -LiteralPath $PendingDir)) {
    $wavs = Get-ChildItem -LiteralPath $PendingDir -Filter '*.wav' -File
    $merged = 0; $created = 0
    foreach ($w in $wavs) {
        $base = $w.BaseName
        $targetDir = Join-Path $SourceDir $base
        if (-not (Test-Path -LiteralPath $targetDir)) {
            New-Item -ItemType Directory -Path $targetDir | Out-Null
            $created++
        }
        $dst = Join-Path $targetDir ($base + '.wav')
        if ((Test-Path -LiteralPath $dst) -and ((Get-Item -LiteralPath $dst).Length -eq $w.Length)) { continue }
        Copy-Item -LiteralPath $w.FullName -Destination $dst -Force
        $merged++
    }
    Write-Output ("merged    : {0} wav copied, {1} folders created" -f $merged, $created)
} else {
    Write-Output 'merged    : skipped (no pending dir given or found)'
}

# --- step 2: pack ---------------------------------------------------------
if (-not $SkipPack) {
    if ((Test-Path -LiteralPath $Out) -and -not $Force) {
        throw "archive exists: $Out (pass -Force to overwrite, or -SkipPack to verify only)"
    }
    Write-Output ("packing   : {0}" -f $Out)

    $stage = Join-Path $CacheDir ('pack-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    $dst = Join-Path $stage $releaseName
    try {
        Copy-Item -LiteralPath $SourceDir -Destination $stage -Recurse -Force
        # Prune by name: process folders and manifests never belong in the archive
        # (see references/workflow.md 2).
        $junk = Get-ChildItem -LiteralPath $dst -Recurse -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -eq '_raw' -or $_.Name -like '_batch*' -or $_.Name -match '^manifest\.(csv|json)$' }
        foreach ($j in $junk) { Remove-Item -LiteralPath $j.FullName -Recurse -Force -ErrorAction SilentlyContinue }
        Compress-Archive -Path $dst -DestinationPath $Out -CompressionLevel Optimal -Force
    } catch {
        Write-Output ("pack FAIL : {0}" -f $_.Exception.Message)
        exit 1
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Output ("packed    : {0} ({1})" -f $Out, (Format-Size (Get-Item -LiteralPath $Out).Length))
} elseif (-not (Test-Path -LiteralPath $Out)) {
    throw "archive not found for -SkipPack: $Out"
}

# --- step 3: verification -------------------------------------------------
$failures = New-Object System.Collections.Generic.List[string]

$assetFiles = @(Get-ChildItem -LiteralPath $SourceDir -Recurse -File -ErrorAction SilentlyContinue |
                Where-Object { $_.FullName -notmatch '\\_raw\\' -and $_.FullName -notmatch '\\_batch' -and $_.Name -notmatch '^manifest\.(csv|json)$' })
$diskWav = @($assetFiles | Where-Object { $_.Extension -eq '.wav' }).Count
$diskTxt = @($assetFiles | Where-Object { $_.Extension -eq '.txt' }).Count

try { Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue } catch { }
$verifyTmp = Join-Path $CacheDir ('verify-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$integrityOk = $false
try {
    Expand-Archive -LiteralPath $Out -DestinationPath $verifyTmp -Force
    $integrityOk = $true
} catch {
    $integrityOk = $false
} finally {
    Remove-Item -LiteralPath $verifyTmp -Recurse -Force -ErrorAction SilentlyContinue
}
if (-not $integrityOk) { $failures.Add('integrity test (full decompress) failed') }
Write-Output ("check 1/3 : integrity {0}" -f $(if ($integrityOk) { 'OK (full decompress)' } else { 'FAILED (cannot decompress)' }))

$zipReader = [System.IO.Compression.ZipFile]::OpenRead($Out)
try {
    $entries  = $zipReader.Entries | ForEach-Object { $_.FullName }
    $entryWav = @($entries | Where-Object { $_ -like '*.wav' })
    $entryTxt = @($entries | Where-Object { $_ -like '*.txt' })
    $entryImg = @($entries | Where-Object { $_ -match '\.(jpg|jpeg|png)$' })

    if ($entryWav.Count -ne $diskWav -or $entryTxt.Count -ne $diskTxt) {
        $failures.Add("entry count mismatch: archive wav=$($entryWav.Count) txt=$($entryTxt.Count) vs disk wav=$diskWav txt=$diskTxt")
    }
    Write-Output ("check 2/3 : entries wav={0} txt={1} img={2} (disk {3}/{4})" -f $entryWav.Count, $entryTxt.Count, $entryImg.Count, $diskWav, $diskTxt)
    if ($entryImg.Count -eq 0) { Write-Output '            warning: no cover image in archive' }
    if ($entryWav.Count -ne $entryTxt.Count) { Write-Output '            warning: wav and txt counts differ (some tracks may lack lyrics)' }

    if (-not $SampleEntry) { $SampleEntry = $entryWav | Select-Object -First 1 }
    if ($SampleEntry) {
        $wanted = $SampleEntry.Replace('/', '\')
        $hit = $zipReader.Entries | Where-Object {
            $n = $_.FullName.Replace('/', '\')
            ($n -eq $wanted) -or $n.EndsWith($wanted)
        } | Select-Object -First 1
        $sourceFile = Join-Path $parentDir $wanted
        if (-not $hit) {
            $failures.Add("sample not found in archive: $SampleEntry")
            Write-Output 'check 3/3 : sample FAILED (entry missing)'
        } elseif (-not (Test-Path -LiteralPath $sourceFile)) {
            $failures.Add("sample source missing: $sourceFile")
            Write-Output 'check 3/3 : sample FAILED (source not found, hash skipped)'
        } else {
            $stream = $hit.Open()
            try {
                $sha = [System.Security.Cryptography.SHA256]::Create()
                $h2 = [System.BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
                $sha.Dispose()
            } finally { $stream.Dispose() }
            $h1 = (Get-FileHash -LiteralPath $sourceFile -Algorithm SHA256).Hash
            if ($h1 -eq $h2) {
                Write-Output ("check 3/3 : sample hash OK ({0})" -f $SampleEntry)
            } else {
                $failures.Add("sample hash mismatch: $SampleEntry")
                Write-Output ("check 3/3 : sample hash FAILED ({0})" -f $SampleEntry)
            }
        }
    } else {
        $failures.Add('no wav entry found for sample verification')
        Write-Output 'check 3/3 : sample FAILED (no wav in archive)'
    }
} finally {
    $zipReader.Dispose()
}

Write-Output '---'
if ($failures.Count -gt 0) {
    Write-Output 'VERIFY: FAILED -- do not delete the source folders.'
    $failures | ForEach-Object { Write-Output ('  - ' + $_) }
    exit 1
}
Write-Output 'VERIFY: PASSED (integrity + counts + sample hash)'

# --- step 4: optional cleanup --------------------------------------------
if (-not $DeleteSource) {
    Write-Output 'cleanup   : skipped (pass -DeleteSource after a passed verification)'
    exit 0
}

$targets = @($SourceDir)
if ($PendingDir) { $targets += $PendingDir }
foreach ($t in $targets) {
    if (Test-Path -LiteralPath $t) { Write-Output ("deleting  : {0} ({1})" -f $t, (Format-Size (Get-DirSize $t))) }
}
foreach ($t in $targets) {
    if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Recurse -Force }
}
Write-Output 'cleanup   : done'
exit 0
