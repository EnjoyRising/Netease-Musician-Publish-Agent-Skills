#requires -Version 7.0
<#
.SYNOPSIS
    Environment check for this skill: what is installed, what is missing, what breaks.

.DESCRIPTION
    Prints one line per dependency with OK / WARN / FAIL / INFO, then a summary line an
    agent can branch on. Missing optional dependency (ffmpeg) only downgrades a
    capability; packaging is zip-only, so no archiver has to be installed; a PowerShell
    older than 7 blocks everything.

    Exit codes:
      0  usable (warnings allowed)
      1  blocked: PowerShell older than 7
      2  repository layout looks wrong

.PARAMETER Json
    Emit a single JSON object instead of text.

.EXAMPLE
    pwsh ./scripts/doctor.ps1
#>
param(
    [switch]$Json
)

$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = Split-Path -Parent $here

$rows = New-Object System.Collections.ArrayList
function Add-Row([string]$name, [string]$state, [string]$detail, [string]$hint) {
    [void]$rows.Add([pscustomobject]@{ name = $name; state = $state; detail = $detail; hint = $hint })
}

# --- PowerShell -------------------------------------------------------------
$ps = $PSVersionTable.PSVersion
Add-Row 'powershell' $(if ($ps.Major -ge 7) { 'OK' } else { 'FAIL' }) ("{0}" -f $ps) $(if ($ps.Major -lt 7) { 'install PowerShell 7+, 5.1 corrupts non-ASCII literals' } else { '' })

# --- cache folder (scratch space the scripts are allowed to throw away) -----
$cacheDir = Join-Path $repo 'cache'
$cacheState = 'INFO'
$cacheDetail = $cacheDir + '  (will be created on first use)'
try {
    if (-not (Test-Path -LiteralPath $cacheDir)) { New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null }
    $probe = Join-Path $cacheDir ('.probe-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    [System.IO.File]::WriteAllText($probe, 'x')
    Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
    $cacheState = 'OK'
    $cacheDetail = $cacheDir
} catch {
    $cacheState = 'WARN'
    $cacheDetail = $cacheDir + '  (not writable)'
}
Add-Row 'cache' $cacheState $cacheDetail $(if ($cacheState -eq 'OK') { 'staging and verify extracts live here; safe to delete whenever nothing is running' } else { 'packaging needs a writable cache: pass -CacheDir with another absolute path' })

# --- ffmpeg / ffprobe (optional: transcode + spec check) --------------------
$ffprobe = (Get-Command ffprobe -ErrorAction SilentlyContinue).Source
$ffmpeg = (Get-Command ffmpeg -ErrorAction SilentlyContinue).Source
Add-Row 'ffmpeg' $(if ($ffmpeg) { 'OK' } else { 'WARN' }) $(if ($ffmpeg) { $ffmpeg } else { 'not found' }) $(if ($ffmpeg) { '' } else { 'transcode path off (mp3/m4a -> wav, loudness + clipping check). Not needed when every source is a native wav: to-wav -PassThrough copies the bytes and reads the RIFF header itself' })
Add-Row 'ffprobe' $(if ($ffprobe) { 'OK' } else { 'WARN' }) $(if ($ffprobe) { $ffprobe } else { 'not found' }) $(if ($ffprobe) { '' } else { 'verify-audio.ps1 off; for a native wav, -PassThrough already reports rate / channels / bits / duration, other formats stay unverified' })

# --- git (informational only: not a runtime dependency) ---------------------
$git = (Get-Command git -ErrorAction SilentlyContinue).Source
Add-Row 'git' 'INFO' $(if ($git) { $git } else { 'not found' }) 'only needed to maintain or publish the repo, not to use the skill'

# --- repository layout ------------------------------------------------------
$needFiles = @('SKILL.md', 'README.md', 'AGENTS.md', 'QUICKSTART-single.md', 'LICENSE', '.gitignore')
$missingFiles = $needFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $repo $_)) }
Add-Row 'layout:files' $(if ($missingFiles.Count -eq 0) { 'OK' } else { 'FAIL' }) $(if ($missingFiles.Count -eq 0) { 'all present' } else { 'missing: ' + ($missingFiles -join ', ') }) ''

$refDir = Join-Path $repo 'references'
$refCount = @(Get-ChildItem -LiteralPath $refDir -File -Filter *.md -ErrorAction SilentlyContinue).Count
$needRefs = @('qc-checklist.md', 'pitfalls.md', 'field-spec.md', 'upload-playbook.md', 'profile.md', 'host-control.md')
$missingRefs = $needRefs | Where-Object { -not (Test-Path -LiteralPath (Join-Path $refDir $_)) }
Add-Row 'layout:references' $(if ($refCount -ge 14 -and $missingRefs.Count -eq 0) { 'OK' } else { 'FAIL' }) ("{0} files" -f $refCount) $(if ($missingRefs.Count -eq 0) { '' } else { 'missing: ' + ($missingRefs -join ', ') })

$scriptDir = Join-Path $repo 'scripts'
$needScripts = @('build-manifest.ps1', 'package-release.ps1', 'verify-audio.ps1', 'doctor.ps1', 'check-config.ps1', 'diff-form.ps1', 'to-wav.ps1', 'install-manifest.ps1', 'prune-workdir.ps1', 'update.ps1')
$missingScripts = $needScripts | Where-Object { -not (Test-Path -LiteralPath (Join-Path $scriptDir $_)) }
Add-Row 'layout:scripts' $(if ($missingScripts.Count -eq 0) { 'OK' } else { 'WARN' }) $(if ($missingScripts.Count -eq 0) { '{0} files' -f $needScripts.Count } else { 'missing: ' + ($missingScripts -join ', ') }) ''

$tokensPath = Join-Path $repo 'assets\tokens.json'
Add-Row 'layout:tokens' $(if (Test-Path -LiteralPath $tokensPath) { 'OK' } else { 'WARN' }) $(if (Test-Path -LiteralPath $tokensPath) { 'assets/tokens.json' } else { 'missing' }) $(if (Test-Path -LiteralPath $tokensPath) { '' } else { 'manifest script falls back to code points; lyric headers may go unparsed' })

$enumsPath = Join-Path $repo 'assets\platform-enums.json'
$enumsOk = $false
if (Test-Path -LiteralPath $enumsPath) {
    try {
        $e = [System.IO.File]::ReadAllText($enumsPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $enumsOk = [bool]$e.fields
    } catch { $enumsOk = $false }
}
Add-Row 'layout:platform-enums' $(if ($enumsOk) { 'OK' } else { 'WARN' }) $(if ($enumsOk) { 'assets/platform-enums.json' } else { 'missing or unparsable' }) $(if ($enumsOk) { '' } else { 'check-config will skip platform wording checks; wording errors will surface only on the live form' })

# --- install completeness (an interrupted extract looks installed) ----------
$installScript = Join-Path $scriptDir 'install-manifest.ps1'
if (Test-Path -LiteralPath $installScript) {
    . $installScript
}
if (Get-Command Test-InstallManifest -ErrorAction SilentlyContinue) {
    $inst = Test-InstallManifest $repo
    if (-not $inst.has_manifest) {
        Add-Row 'layout:install' 'WARN' 'no assets/install-manifest.json' 'cannot prove this copy is complete; regenerate with scripts/install-manifest.ps1 -Write'
    } elseif ($inst.notes.Count -gt 0) {
        Add-Row 'layout:install' 'WARN' ('manifest unusable: ' + $inst.notes[0]) 'regenerate with scripts/install-manifest.ps1 -Write'
    } elseif ($inst.missing.Count -gt 0) {
        $sample = ($inst.missing | Select-Object -First 3) -join ', '
        Add-Row 'layout:install' 'FAIL' ("{0} of {1} files missing, e.g. {2}" -f $inst.missing.Count, $inst.expected, $sample) 'this copy is incomplete (interrupted extract?). Re-extract the whole package; do not patch missing files by hand'
    } else {
        $extraNote = if ($inst.extra.Count -gt 0) { ", {0} extra" -f $inst.extra.Count } else { '' }
        Add-Row 'layout:install' 'OK' ("{0} of {0} files present{1}" -f $inst.present, $extraNote) ''
    }
} else {
    Add-Row 'layout:install' 'WARN' 'install-manifest.ps1 missing' 'completeness cannot be checked on this copy'
}

# --- summary ----------------------------------------------------------------
$coreFail = @($rows | Where-Object { $_.state -eq 'FAIL' -and $_.name -eq 'powershell' }).Count
$layoutFail = @($rows | Where-Object { $_.state -eq 'FAIL' -and $_.name -like 'layout:*' }).Count
$warn = @($rows | Where-Object { $_.state -eq 'WARN' }).Count

$exit = 0
if ($coreFail -gt 0) { $exit = 1 }
elseif ($layoutFail -gt 0) { $exit = 2 }

if ($Json) {
    [pscustomobject]@{
        ok      = ($exit -eq 0)
        exit    = $exit
        warnings = $warn
        checks  = $rows
    } | ConvertTo-Json -Depth 4
} else {
    foreach ($r in $rows) {
        $line = '{0,-5} {1,-20} {2}' -f $r.state, $r.name, $r.detail
        Write-Output $line
        if ($r.hint) { Write-Output ('      -> {0}' -f $r.hint) }
    }
    Write-Output '---'
    if ($exit -eq 0) {
        Write-Output ("SUMMARY: core ready, {0} warning(s)" -f $warn)
    } else {
        Write-Output ("SUMMARY: blocked, exit={0} -- report the failing line to the user before promising any work" -f $exit)
    }
}

exit $exit
