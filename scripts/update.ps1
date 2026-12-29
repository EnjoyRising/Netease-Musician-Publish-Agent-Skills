<#
.SYNOPSIS
    Report whether this installed copy is behind its upstream, and optionally bring it up to date.

.DESCRIPTION
    An installed copy of this skill is a folder somebody dropped on disk; upstream is a
    GitHub repository plus (sometimes) a release page. Keeping the two in step by hand
    means re-downloading a zip and re-extracting it, which also throws away logins and
    local edits. This script does the comparison first and writes nothing unless asked.

      -Check  (default) report only. Reads the local SKILL.md version, the upstream
              SKILL.md version on the raw branch, the upstream install manifest, and the
              latest release; prints which files differ. Writes nothing.
      -Apply  fetch and write the difference, per file, with a backup and a rollback.

    Three sources, one rule: NEVER DOWNGRADE. A local copy that is already ahead of
    upstream (the normal case while the maintainer has not pushed yet) is reported as
    "local ahead" and left alone, and -Apply exits 0 without touching a file. That is not
    a detail: upstream lags for days between a local fix and a push, and a blind sync
    would silently roll the machine back.

    The release page matters even when the repository is quiet: a zip asset is a full
    snapshot, so it can also carry deletions and renames, which a per-file diff cannot
    see. Both are consulted and the higher version wins; the same version with different
    content is reported, and -Apply refuses it unless -Force is given.

    -Apply writes file by file from the raw branch, not from the zip. The manifest
    already carries a sha256 per file, so the exact set of changed files is known: only
    those are downloaded, each one is checked against the manifest hash before and after
    it lands, and nothing else on disk is touched. A zip would have to be unpacked to a
    staging tree and then reconciled with the same manifest anyway.

    What -Apply never does: touch cache\ or cdp-profile\ (the browser login state, a
    credential), delete files the user did not ask to delete (upstream deletions are
    listed as ONLY-HERE and removed only with -Prune), run git, or write anything
    outside the target.

    Every completed check leaves a verdict in cache\update\state.json. That file exists
    for one reason: a skill that runs several times a day must not hit the network on
    every start, and must not nag about the same release twice. -MaxAgeHours N reuses
    the stored verdict when the check is younger than N hours (no request is made);
    -MarkPrompted / -MarkSkipped record that the user was told about a version, and
    whether they asked to skip it. The file is never part of the manifest, so it can
    neither be diffed nor shipped; a failed check (exit 3) is not stored, because
    "unreachable" is not a verdict and should not suppress the next attempt.

    Target guardrails (a copy is only ever updated in place, never a repository):
      1. the target must look like <anything>\.skills\<name>
      2. a target containing .git (a directory, or a worktree's .git file) is refused
      3. a target matching a -DenyPath fragment is refused

    Exit codes:
      0  nothing to do (in step, or local is ahead), or -Apply finished cleanly
      2  refused: not an installed copy, bad arguments, or a failed -Apply that was rolled back
      3  could not reach upstream (network / 404 / rate limit)
      4  update available (from -Check; -Apply would have written)

.PARAMETER Check
    Report only. This is the default when neither switch is given.

.PARAMETER Apply
    Write the update. Backs up every file it overwrites under cache\update\backup-<utc>\
    and rolls the whole batch back if any step fails.

.PARAMETER Force
    Allow -Apply when the versions match but the files differ (upstream was edited
    without a version bump). Never allows a downgrade.

.PARAMETER Prune
    Also delete files that exist here but not upstream. They are backed up first.

.PARAMETER Target
    Installed copy root. Default: the parent of this script's folder.

.PARAMETER Owner
    Repository owner. Default: EnjoyRising.

.PARAMETER Repo
    Repository name. Default: Netease-Musician-Publish-Agent-Skills.

.PARAMETER Ref
    Branch or tag to compare against. Default: main.

.PARAMETER DenyPath
    Extra path fragments that must never be treated as a target (repeatable).

.PARAMETER Token
    Token for a private repository. Defaults to $env:GH_TOKEN. Never written to disk.

.PARAMETER Json
    Emit one JSON object instead of the human report.

.PARAMETER MaxAgeHours
    Reuse the stored verdict when the last check is younger than this many hours: no
    request, same exit code, and the file list is replaced by a note. 0 forces a real
    check. Ignored by -Apply, which always needs the current file list.

.PARAMETER MarkPrompted
    Record that the user was told about this upstream version. Only bookkeeping: no
    network, exit 0. Call it after the prompt, so the same version is not announced
    again on the next run.

.PARAMETER MarkSkipped
    Record that the user chose to stay on the current version for this release. The
    skill layer is expected to stop offering that version, and to offer the next one.

.EXAMPLE
    pwsh ./scripts/update.ps1 -Check
.EXAMPLE
    pwsh ./scripts/update.ps1 -Check -MaxAgeHours 24
.EXAMPLE
    pwsh ./scripts/update.ps1 -MarkPrompted 1.19.0
.EXAMPLE
    pwsh ./scripts/update.ps1 -Apply
.EXAMPLE
    pwsh ./scripts/update.ps1 -Apply -Prune -Json
#>
[CmdletBinding()]
param(
    [switch]$Check,
    [switch]$Apply,
    [switch]$Force,
    [switch]$Prune,
    [string]$Target = '',
    [string]$Owner = 'EnjoyRising',
    [string]$Repo = 'Netease-Musician-Publish-Agent-Skills',
    [string]$Ref = 'main',
    [string[]]$DenyPath = @(),
    [string]$Token = '',
    [int]$MaxAgeHours = -1,
    [string]$MarkPrompted = '',
    [string]$MarkSkipped = '',
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ($Check -and $Apply) {
    Write-Output 'ERROR: -Check and -Apply are different promises; pick one'
    exit 2
}
if (($MarkPrompted -or $MarkSkipped) -and ($Check -or $Apply)) {
    Write-Output 'ERROR: -MarkPrompted / -MarkSkipped are bookkeeping only; run them without -Check or -Apply'
    exit 2
}
$mode = if ($Apply) { 'apply' } else { 'check' }

function Get-LongPath([string]$p) {
    try {
        if (-not ('NcmUpdate.PathNative' -as [type])) {
            Add-Type -Namespace NcmUpdate -Name PathNative -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern uint GetLongPathNameW(string shortPath, System.Text.StringBuilder longPath, uint bufferLength);
'@ -ErrorAction Stop
        }
        $sb = New-Object System.Text.StringBuilder 4096
        $n = [NcmUpdate.PathNative]::GetLongPathNameW($p, $sb, [uint32]4096)
        if ($n -gt 0) { return $sb.ToString().TrimEnd('\', '/') }
    } catch { }
    return $p.TrimEnd('\', '/')
}

function ConvertTo-VersionParts([string]$text) {
    # Only the numbers matter: upstream may write v1.17.7 in a tag and 1.17.7 in
    # SKILL.md, and neither is authoritative -- the file inside the package is.
    if (-not $text) { return @() }
    $m = [regex]::Match($text, '(\d+)(?:\.(\d+))?(?:\.(\d+))?')
    if (-not $m.Success) { return @() }
    $b = if ($m.Groups[2].Success) { [int]$m.Groups[2].Value } else { 0 }
    $c = if ($m.Groups[3].Success) { [int]$m.Groups[3].Value } else { 0 }
    return @([int]$m.Groups[1].Value, $b, $c)
}

function Compare-VersionParts($a, $b) {
    # 1 = a newer, 0 = equal, -1 = b newer. A missing version counts as 0.0.0.
    if (-not $a -or $a.Count -eq 0) { $a = @(0, 0, 0) }
    if (-not $b -or $b.Count -eq 0) { $b = @(0, 0, 0) }
    for ($i = 0; $i -lt 3; $i++) {
        $x = if ($i -lt $a.Count) { $a[$i] } else { 0 }
        $y = if ($i -lt $b.Count) { $b[$i] } else { 0 }
        if ($x -gt $y) { return 1 }
        if ($x -lt $y) { return -1 }
    }
    return 0
}

function Read-LocalVersion([string]$root) {
    $p = Join-Path $root 'SKILL.md'
    if (-not (Test-Path -LiteralPath $p)) { return '' }
    foreach ($line in [System.IO.File]::ReadAllLines($p, [System.Text.Encoding]::UTF8)) {
        if ($line -match '^version:\s*(.+)$') { return $Matches[1].Trim() }
    }
    return ''
}

function Get-RequestHeaders {
    $h = @{ 'User-Agent' = 'netease-musician-publish-update' }
    if ($Token) { $h['Authorization'] = 'Bearer ' + $Token }
    return $h
}

function Test-TransientFailure($err) {
    # Decides whether a failed request is worth repeating. The distinction is the whole
    # point: a timeout is a maybe, a 404 is an answer, and a wrong token will stay wrong.
    # "No release page yet" arrives as 404, so retrying it would only delay the answer by
    # two sleeps and still end in the same place.
    $code = 0
    try { $code = [int]$err.Exception.Response.StatusCode } catch { $code = 0 }
    if ($code -ge 400 -and $code -lt 500) { return $false }
    return $true
}

function Get-RemoteText([string]$url) {
    # Same reason as Get-RemoteFile: raw.githubusercontent.com drops connections under
    # load, and this is the request every start makes. A cold DNS/TLS handshake once
    # blew the 25s budget and turned a perfectly good copy into "unreachable" for the
    # rest of that run -- one attempt was never enough.
    $attempt = 0
    while ($true) {
        $attempt++
        try {
            $resp = Invoke-WebRequest -Uri $url -Headers (Get-RequestHeaders) -UseBasicParsing -TimeoutSec 25
            return $resp.Content
        } catch {
            if ((Test-TransientFailure $_) -and ($attempt -lt 3)) {
                Start-Sleep -Milliseconds (500 * $attempt)
                continue
            }
            throw
        }
    }
}

function Get-RemoteFile([string]$url, [string]$dest) {
    # GitHub's raw endpoint drops connections under load. One dropped request used to
    # abort a whole 40-file batch, so retry a couple of times before giving up; the
    # retry is bounded and the error is reported per file.
    $attempt = 0
    while ($true) {
        $attempt++
        try {
            Invoke-WebRequest -Uri $url -Headers (Get-RequestHeaders) -OutFile $dest -UseBasicParsing -TimeoutSec 60 | Out-Null
            if (-not (Test-Path -LiteralPath $dest)) { throw ('download produced no file: ' + $url) }
            $len = (Get-Item -LiteralPath $dest).Length
            if ($len -eq 0) { throw ('download produced an empty file: ' + $url) }
            return $len
        } catch {
            if ($attempt -ge 3) { throw }
            Start-Sleep -Milliseconds (500 * $attempt)
        }
    }
}

function Get-Sha256([string]$p) {
    return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-Inside([string]$root, [string]$path) {
    # Every write goes through here: a manifest entry is data from the network, and a
    # '..' in it must never land outside the copy being updated.
    $full = [System.IO.Path]::GetFullPath($path)
    $rootFull = [System.IO.Path]::GetFullPath($root).TrimEnd('\') + '\'
    if (-not $full.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw ('refusing to write outside the target: ' + $full)
    }
    return $full
}

# ---- the remembered verdict -------------------------------------------------------
function Get-StatePath([string]$root) {
    # cache\ is the one place a copy is allowed to evolve at runtime: it is excluded
    # from the manifest, so nothing here can be shipped or diffed by accident.
    return (Join-Path $root 'cache\update\state.json')
}

function New-UpdateState {
    return [ordered]@{
        last_check_utc    = ''
        last_check_epoch  = [int64]0
        local_version     = ''
        remote_version    = ''
        release_tag       = ''
        release_state     = ''
        verdict           = ''
        exit_code         = 0
        changed           = 0
        prompted_versions = @()
        skipped_versions  = @()
        last_prompt_utc   = ''
    }
}

function Merge-UpdateState($st) {
    $s = New-UpdateState
    if ($st) {
        foreach ($k in @($s.Keys)) {
            if ($null -ne $st.$k) { $s[$k] = $st.$k }
        }
    }
    $s.prompted_versions = @(@($s.prompted_versions) | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $s.skipped_versions = @(@($s.skipped_versions) | Where-Object { $_ } | ForEach-Object { [string]$_ })
    return $s
}

function Read-UpdateState([string]$root) {
    $p = Get-StatePath $root
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    try { return ([System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { return $null }
}

function Write-UpdateState([string]$root, $state) {
    $p = Assert-Inside $root (Get-StatePath $root)
    $dir = Split-Path -Parent $p
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllText($p, ($state | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding $false))
    return $p
}

function Format-UtcText($v) {
    # ConvertFrom-Json turns an ISO string back into a DateTime, and printing that
    # yields the machine's local format. Normalise on the way out and on the way in,
    # or the state file drifts into "12/29/2026 12:40:41" the first time it round-trips.
    if (-not $v) { return '' }
    try { return ([datetime]$v).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') } catch { return [string]$v }
}

function Format-ReleaseLine($r) {
    # One place decides how the release page is described. A cached verdict and a fresh
    # one therefore read identically, and "no release" can never again be printed with
    # the same word as "could not read the release".
    if ($r.release_tag) { return ('RELEASE  {0} {1}' -f $r.release_tag, $r.release_asset).TrimEnd() }
    switch ([string]$r.release_state) {
        'absent' {
            return 'RELEASE  [no release page: this repo has published none]'
        }
        'unreadable' {
            $why = if ($r.release_error) { [string]$r.release_error } else { 'reason not recorded' }
            return ('RELEASE  [unreadable: {0}]' -f $why)
        }
        default {
            return 'RELEASE  [not read: the repository answer decided this run]'
        }
    }
}

# ---- guardrails: an installed copy is never a repository -------------------------
if (-not $Target) { $Target = Split-Path -Parent $PSScriptRoot }
if (-not (Test-Path -LiteralPath $Target)) {
    Write-Output ('REFUSED: target does not exist: ' + $Target)
    exit 2
}
$full = Get-LongPath ((Resolve-Path -LiteralPath $Target).Path)
$parentLeaf = Split-Path -Leaf (Split-Path -Parent $full)
$shapeOk = ($parentLeaf -eq '.skills')
$gitInside = Test-Path -LiteralPath (Join-Path $full '.git')
$hasSkill = Test-Path -LiteralPath (Join-Path $full 'SKILL.md')
$hasManifest = Test-Path -LiteralPath (Join-Path $full 'assets\install-manifest.json')
$denied = @($DenyPath | Where-Object { $_ -and $full -like ('*' + $_ + '*') })
if (-not $shapeOk -or $gitInside -or $denied.Count -gt 0 -or -not $hasSkill -or -not $hasManifest) {
    Write-Output ('REFUSED: not an installed copy, so nothing will be touched: ' + $full)
    if (-not $shapeOk) { Write-Output '  reason: the path does not look like <folder>\.skills\<name>' }
    if ($gitInside) { Write-Output '  reason: it contains .git -- that is a working repository, not an install' }
    if (-not $hasSkill -or -not $hasManifest) { Write-Output '  reason: SKILL.md or assets/install-manifest.json is missing, so this is not a complete copy' }
    if ($denied.Count -gt 0) { Write-Output ('  reason: path matches a denied fragment: ' + ($denied -join ', ')) }
    Write-Output 'HINT: this script updates an installed copy only. Update the repository with git, by hand, or with the publish flow.'
    exit 2
}

# ---- local side -------------------------------------------------------------------
$localVersion = Read-LocalVersion $full
if (-not $localVersion) {
    Write-Output ('REFUSED: no SKILL.md version in ' + $full)
    exit 2
}

# ---- bookkeeping: who has already been told about what ----------------------------
# Kept out of the network path on purpose. The skill layer says the version out loud,
# then calls this, so the next run in the same day stays quiet about the same release.
if ($MarkPrompted -or $MarkSkipped) {
    $prev = Merge-UpdateState (Read-UpdateState $full)
    $sv = New-UpdateState
    foreach ($k in @($prev.Keys)) { $sv[$k] = $prev[$k] }
    $nowText = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    $sv.last_check_utc = (Format-UtcText $sv.last_check_utc)
    $sv.last_prompt_utc = (Format-UtcText $sv.last_prompt_utc)
    if ($MarkPrompted) {
        $v = $MarkPrompted.Trim().TrimStart('vV')
        if ($sv.prompted_versions -notcontains $v) { $sv.prompted_versions = @(@($sv.prompted_versions) + $v) }
        $sv.last_prompt_utc = $nowText
    }
    if ($MarkSkipped) {
        $v = $MarkSkipped.Trim().TrimStart('vV')
        if ($sv.skipped_versions -notcontains $v) { $sv.skipped_versions = @(@($sv.skipped_versions) + $v) }
    }
    try {
        $statePath = Write-UpdateState $full $sv
    } catch {
        Write-Output ('ERROR: could not write the state file: ' + $_.Exception.Message)
        exit 2
    }
    Write-Output ('STATE    ' + $statePath)
    Write-Output ('PROMPTED ' + (@($sv.prompted_versions) -join ', '))
    Write-Output ('SKIPPED  ' + (@($sv.skipped_versions) -join ', '))
    exit 0
}

# ---- upstream: repository files ---------------------------------------------------
$rawBase = ('https://raw.githubusercontent.com/{0}/{1}/{2}/' -f $Owner, $Repo, $Ref)
$report = [ordered]@{
    mode            = $mode
    target          = $full
    local_version   = $localVersion
    repo            = ('{0}/{1}@{2}' -f $Owner, $Repo, $Ref)
    repo_version    = ''
    repo_error      = ''
    release_tag     = ''
    release_asset   = ''
    release_state   = ''
    release_error   = ''
    target_version  = ''
    verdict         = ''
    changed         = @()
    missing_local   = @()
    extra_local     = @()
    notes           = @()
}

# ---- a fresh enough verdict needs no network --------------------------------------
# The point of this branch is silence, not speed: a skill that starts four times a day
# would otherwise ask GitHub four times and could announce the same release four times.
if ($MaxAgeHours -ge 0 -and -not $Apply) {
    $cs = Read-UpdateState $full
    if ($cs -and $cs.last_check_epoch) {
        $ageH = ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [int64]$cs.last_check_epoch) / 3600.0
        if ($ageH -ge 0 -and $ageH -le [double]$MaxAgeHours) {
            $report.repo_version = [string]$cs.remote_version
            $report.release_tag = [string]$cs.release_tag
            $report.release_state = [string]$cs.release_state
            $report.target_version = [string]$cs.remote_version
            $report.verdict = [string]$cs.verdict
            $report['cached'] = $true
            $report['cached_age_hours'] = [math]::Round($ageH, 1)
            if ([int]$cs.changed -gt 0) {
                $report.notes += ('cached verdict: {0} file(s) differed when the check ran; -MaxAgeHours 0 fetches the list' -f [int]$cs.changed)
            }
            $report.notes += ('from cache: checked {0} ({1}h ago), no request was made' -f (Format-UtcText $cs.last_check_utc), [math]::Round($ageH, 1))
            if ($Json) {
                $report | ConvertTo-Json -Depth 6
            } else {
                Write-Output ('TARGET   ' + $report.target)
                Write-Output ('LOCAL    ' + $report.local_version)
                Write-Output ('REPO     {0}  version {1}  [cached]' -f $report.repo, $report.repo_version)
                Write-Output ((Format-ReleaseLine $report) + '  [cached]')
                Write-Output '---'
                foreach ($n in $report.notes) { Write-Output ('NOTE     ' + $n) }
                Write-Output '---'
                Write-Output ('SUMMARY: ' + $report.verdict)
            }
            exit ([int]$cs.exit_code)
        }
    }
}

$remoteManifest = $null
$remoteMap = @{}
$localMap = @{}
try {
    $skillText = Get-RemoteText ($rawBase + 'SKILL.md')
    foreach ($line in ($skillText -split "`n")) {
        if ($line -match '^version:\s*(.+)$') { $report.repo_version = $Matches[1].Trim(); break }
    }
    $manifestText = Get-RemoteText ($rawBase + 'assets/install-manifest.json')
    $remoteManifest = ($manifestText | ConvertFrom-Json)
    foreach ($e in @($remoteManifest.files)) { $remoteMap[[string]$e.path] = $e }
} catch {
    $report.repo_error = $_.Exception.Message
}

# ---- upstream: release page -------------------------------------------------------
try {
    $api = ('https://api.github.com/repos/{0}/{1}/releases/latest' -f $Owner, $Repo)
    $rel = (Get-RemoteText $api) | ConvertFrom-Json
    $report.release_tag = [string]$rel.tag_name
    $report.release_state = 'found'
    $asset = @($rel.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1)
    if ($asset.Count -gt 0) { $report.release_asset = ('{0} ({1} KB)' -f $asset[0].name, [int]([math]::Round($asset[0].size / 1KB))) }
} catch {
    # Three outcomes used to be printed as one word, [none]: "this repo never published
    # a release" (404), "GitHub's API answered 504" and "no network at all". The first
    # needs no action, the other two need a retry later, and the maintainer cannot tell
    # which one he is looking at. They are named separately now, and only the 404 is a
    # verdict worth remembering.
    $code = 0
    try { $code = [int]$_.Exception.Response.StatusCode } catch { $code = 0 }
    if ($code -eq 404) {
        $report.release_state = 'absent'
    } else {
        $report.release_state = 'unreadable'
        $msg = [string]$_.Exception.Message
        if ($msg -match 'status code does not indicate success:\s*(\d{3})\s*\(([^)]*)\)') {
            $report.release_error = ('HTTP {0} {1}' -f $Matches[1], $Matches[2])
        } elseif ($msg.Length -gt 60) {
            $report.release_error = $msg.Substring(0, 60).Trim() + '...'
        } else {
            $report.release_error = $msg
        }
    }
}

# ---- per-file diff ----------------------------------------------------------------
if ($remoteManifest) {
    $lp = Join-Path $full 'assets\install-manifest.json'
    try { $localManifest = ([System.IO.File]::ReadAllText($lp, [System.Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { $localManifest = $null }
    if ($localManifest) { foreach ($e in @($localManifest.files)) { $localMap[[string]$e.path] = $e } }

    $changed = New-Object System.Collections.Generic.List[string]
    $missing = New-Object System.Collections.Generic.List[string]
    foreach ($p in $remoteMap.Keys) {
        $re = $remoteMap[$p]
        $filePath = Join-Path $full ($p -replace '/', '\')
        if (-not (Test-Path -LiteralPath $filePath)) { $missing.Add($p); continue }
        $remoteSha = [string]$re.sha256
        if ($remoteSha) {
            $localSha = ''
            try { $localSha = Get-Sha256 $filePath } catch { }
            if ($localSha -ne $remoteSha) { $changed.Add($p) }
        } elseif ($localMap.ContainsKey($p) -and [int64]$localMap[$p].bytes -ne [int64]$re.bytes) {
            # Old upstream manifest without sha256: size is the only signal left.
            $changed.Add($p)
        }
    }
    $extra = New-Object System.Collections.Generic.List[string]
    foreach ($p in $localMap.Keys) { if (-not $remoteMap.ContainsKey($p)) { $extra.Add($p) } }
    $report.changed = @($changed | Sort-Object)
    $report.missing_local = @($missing | Sort-Object)
    $report.extra_local = @($extra | Sort-Object)
    if (-not (($remoteMap['SKILL.md']) -and ([string]$remoteMap['SKILL.md'].sha256))) {
        $report.notes += 'upstream manifest has no sha256 for SKILL.md: size comparison was used where hashes were missing'
    }

    $localParts = ConvertTo-VersionParts $localVersion
    $repoParts = ConvertTo-VersionParts $report.repo_version
    $relParts = ConvertTo-VersionParts $report.release_tag
    $bestParts = $repoParts
    if ((Compare-VersionParts $relParts $bestParts) -gt 0) { $bestParts = $relParts }
    $report.target_version = ($bestParts -join '.')

    $vsLocal = Compare-VersionParts $bestParts $localParts
    $vsRepo = Compare-VersionParts $relParts $repoParts
    if ($vsLocal -lt 0) {
        $report.verdict = 'local ahead: upstream is older, nothing to update (a downgrade is never applied)'
    } elseif ($vsLocal -gt 0) {
        $report.verdict = ('update available: {0} -> {1}' -f $localVersion, $report.target_version)
    } elseif ($report.changed.Count -gt 0 -or $report.missing_local.Count -gt 0) {
        $report.verdict = 'same version upstream but files differ: either upstream was edited without a version bump (then -Force applies it), or this copy is newer than what was actually uploaded (then upload the missing files instead)'
    } else {
        $report.verdict = 'in step: same version, same files'
    }
    if ($vsRepo -ne 0 -and $report.release_tag) {
        $report.notes += ('release page and repository disagree ({0} vs {1}): the higher one was used' -f $report.release_tag, $report.repo_version)
    }
    if ($vsLocal -lt 0) {
        # Listing 18 "changed" files here would read like an update waiting to happen.
        # Upstream is simply older; the diff says nothing about the local copy.
        $report.changed = @()
        $report.missing_local = @()
        $report.extra_local = @()
    }
} else {
    $report.verdict = 'cannot compare files: upstream manifest unreadable'
    $report.notes += ('repo error: ' + $report.repo_error)
}

# ---- apply ------------------------------------------------------------------------
$applyResult = $null
if ($Apply) {
    $allowSame = $Force -and ($report.verdict -like 'same version upstream*')
    $shouldApply = ($report.verdict -like 'update available*') -or $allowSame
    if (-not $shouldApply) {
        $applyResult = [ordered]@{
            applied      = $false
            reason       = $report.verdict
            written      = @()
            backed_up    = ''
            skipped      = 0
            rolled_back  = $false
            next         = @()
        }
    } else {
        $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
        $cacheRoot = Join-Path $full 'cache\update'
        $stageRoot = Join-Path $cacheRoot ('stage-' + $stamp)
        $backupRoot = Join-Path $cacheRoot ('backup-' + $stamp)
        $todo = @(@($report.changed) + @($report.missing_local) | Sort-Object -Unique)
        $toPrune = if ($Prune) { @($report.extra_local) } else { @() }
        $written = New-Object System.Collections.Generic.List[string]
        $staged = New-Object System.Collections.Generic.List[object]
        $restore = New-Object System.Collections.Generic.List[object]
        $skipped = 0
        $ok = $false
        try {
            Assert-Inside $full $stageRoot | Out-Null
            Assert-Inside $full $backupRoot | Out-Null
            New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null
            New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null

            # 1. fetch everything first: a half-downloaded batch must not start writing.
            foreach ($p in $todo) {
                $rel = $p -replace '/', '\'
                $stagePath = Assert-Inside $full (Join-Path $stageRoot $rel)
                $dir = Split-Path -Parent $stagePath
                if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
                try {
                    Get-RemoteFile ($rawBase + $p) $stagePath | Out-Null
                } catch {
                    throw ('download failed for ' + $p + ': ' + $_.Exception.Message + ' (nothing was written)')
                }
                $want = ''
                if ($remoteMap.ContainsKey($p)) { $want = [string]$remoteMap[$p].sha256 }
                if ($want) {
                    $got = Get-Sha256 $stagePath
                    if ($got -ne $want) {
                        # Seen in practice: the publisher uploads the manifest from a newer
                        # working tree than the files themselves, so the branch disagrees
                        # with its own manifest. Nothing is written at this point.
                        throw ('upstream is inconsistent: assets/install-manifest.json and the file it describes disagree (' + $p + '); nothing was written. That is a partial or out-of-order upload -- re-upload the file, then run again.')
                    }
                }
                $staged.Add([pscustomobject]@{ path = $p; stage = $stagePath; dest = (Assert-Inside $full (Join-Path $full $rel)); existed = (Test-Path -LiteralPath (Assert-Inside $full (Join-Path $full $rel))) })
            }

            # 2. back up, then replace, one file at a time.
            foreach ($s in $staged) {
                $rel = $s.path -replace '/', '\'
                $bpath = ''
                if ($s.existed) {
                    $bpath = Assert-Inside $full (Join-Path $backupRoot $rel)
                    $bdir = Split-Path -Parent $bpath
                    if (-not (Test-Path -LiteralPath $bdir)) { New-Item -ItemType Directory -Path $bdir -Force | Out-Null }
                    Copy-Item -LiteralPath $s.dest -Destination $bpath -Force
                }
                $restore.Add([pscustomobject]@{ dest = $s.dest; backup = $bpath; existed = $s.existed })
                $ddir = Split-Path -Parent $s.dest
                if (-not (Test-Path -LiteralPath $ddir)) { New-Item -ItemType Directory -Path $ddir -Force | Out-Null }
                Copy-Item -LiteralPath $s.stage -Destination $s.dest -Force
                $written.Add($s.path)
            }

            # 3. optional prune: same backup first, delete second.
            foreach ($p in $toPrune) {
                $dest = Assert-Inside $full (Join-Path $full ($p -replace '/', '\'))
                if (-not (Test-Path -LiteralPath $dest)) { continue }
                $bpath = Assert-Inside $full (Join-Path $backupRoot (($p -replace '/', '\')))
                $bdir = Split-Path -Parent $bpath
                if (-not (Test-Path -LiteralPath $bdir)) { New-Item -ItemType Directory -Path $bdir -Force | Out-Null }
                Copy-Item -LiteralPath $dest -Destination $bpath -Force
                $restore.Add([pscustomobject]@{ dest = $dest; backup = $bpath; existed = $true })
                Remove-Item -LiteralPath $dest -Force
                $written.Add('(-) ' + $p)
            }

            # 4. prove the write: a copy that did not land is worse than no copy.
            foreach ($s in $staged) {
                $want = ''
                if ($remoteMap.ContainsKey($s.path)) { $want = [string]$remoteMap[$s.path].sha256 }
                if ($want -and (Get-Sha256 $s.dest) -ne $want) { throw ('file did not land as expected: ' + $s.path) }
            }
            $ok = $true
        } catch {
            # Roll back the whole batch: a tree where half the files are new is the one
            # state nobody can reason about afterwards.
            $rolled = $false
            for ($i = $restore.Count - 1; $i -ge 0; $i--) {
                $r = $restore[$i]
                try {
                    if ($r.existed -and (Test-Path -LiteralPath $r.backup)) {
                        Copy-Item -LiteralPath $r.backup -Destination $r.dest -Force
                    } elseif (-not $r.existed -and (Test-Path -LiteralPath $r.dest)) {
                        Remove-Item -LiteralPath $r.dest -Force
                    }
                    $rolled = $true
                } catch {
                    Write-Output ('ROLLBACK FAILED for ' + $r.dest + ' (backup: ' + $r.backup + ')')
                }
            }
            $applyResult = [ordered]@{
                applied     = $false
                reason      = ('failed and rolled back: ' + $_.Exception.Message)
                written     = @($written)
                backed_up   = $backupRoot
                skipped     = 0
                rolled_back = $rolled
                next        = @('nothing was changed; the copy is as it was', ('staging and backups kept in ' + $cacheRoot))
            }
            $report['apply'] = $applyResult
            if ($Json) { $report | ConvertTo-Json -Depth 6 } else { Write-Output ('SUMMARY: ' + $applyResult.reason) }
            exit 2
        } finally {
            if ($ok) {
                try { Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue } catch { }
            }
        }
        $skipped = [math]::Max(0, $remoteMap.Count - $written.Count)
        $applyResult = [ordered]@{
            applied     = $true
            reason      = ('applied {0} -> {1}' -f $localVersion, $report.target_version)
            written     = @($written)
            backed_up   = $backupRoot
            skipped     = $skipped
            rolled_back = $false
            next        = @('pwsh ./scripts/install-manifest.ps1', 'pwsh ./scripts/doctor.ps1')
        }
    }
    $report['apply'] = $applyResult
}

# ---- remember the verdict ---------------------------------------------------------
# Only a real answer is worth remembering. A network failure (exit 3) is not: storing
# it would silence the next attempt for a whole day over a dropped connection.
$appliedNow = ($applyResult -and $applyResult.applied)
$exitNow = 0
if ($report.verdict -like 'update available*' -or $report.verdict -like 'same version upstream*') { $exitNow = 4 }
elseif ($report.verdict -like 'cannot compare*' -or ($report.repo_error -and -not $remoteManifest)) { $exitNow = 3 }
try {
    if ($exitNow -ne 3) {
        $prev = Merge-UpdateState (Read-UpdateState $full)
        $sv = New-UpdateState
        $sv.last_check_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        $sv.last_check_epoch = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $sv.local_version = $(if ($appliedNow) { [string]$report.target_version } else { $localVersion })
        $sv.remote_version = [string]$report.target_version
        $sv.release_tag = [string]$report.release_tag
        $sv.release_state = [string]$report.release_state
        $sv.changed = $(if ($appliedNow) { 0 } else { @($report.changed).Count + @($report.missing_local).Count })
        $sv.prompted_versions = @($prev.prompted_versions)
        $sv.skipped_versions = @($prev.skipped_versions)
        $sv.last_prompt_utc = (Format-UtcText $prev.last_prompt_utc)
        if ($appliedNow) { $sv.verdict = ('in step: just updated to ' + [string]$report.target_version); $sv.exit_code = 0 }
        else { $sv.verdict = [string]$report.verdict; $sv.exit_code = $exitNow }
        $statePath = Write-UpdateState $full $sv
    }
} catch { }

# ---- output -----------------------------------------------------------------------
if ($Json) {
    $report | ConvertTo-Json -Depth 6
} else {
    Write-Output ('TARGET   ' + $report.target)
    Write-Output ('LOCAL    ' + $report.local_version)
    Write-Output ('REPO     {0}  version {1}{2}' -f $report.repo, $report.repo_version, $(if ($report.repo_error) { '  [unreachable]' } else { '' }))
    Write-Output (Format-ReleaseLine $report)
    Write-Output '---'
    if ($report.changed.Count -gt 0) { Write-Output ('CHANGED  {0}' -f $report.changed.Count); foreach ($p in $report.changed) { Write-Output ('  ' + $p) } }
    if ($report.missing_local.Count -gt 0) { Write-Output ('MISSING  {0}' -f $report.missing_local.Count); foreach ($p in $report.missing_local) { Write-Output ('  ' + $p) } }
    if ($report.extra_local.Count -gt 0) { Write-Output ('ONLY-HERE {0} (upstream dropped these; only -Prune removes them)' -f $report.extra_local.Count); foreach ($p in $report.extra_local) { Write-Output ('  ' + $p) } }
    foreach ($n in $report.notes) { Write-Output ('NOTE     ' + $n) }
    Write-Output '---'
    if ($applyResult) {
        Write-Output ('APPLY    ' + $applyResult.reason)
        if ($applyResult.written.Count -gt 0) { foreach ($p in $applyResult.written) { Write-Output ('  wrote ' + $p) } }
        if ($applyResult.applied) {
            Write-Output ('BACKUP   ' + $applyResult.backed_up)
            Write-Output 'NEXT     run install-manifest.ps1, then doctor.ps1 -- "installed" is only proven by doctor'
        }
        foreach ($n in $applyResult.next) { if (-not $applyResult.applied) { Write-Output ('NOTE     ' + $n) } }
    } else {
        Write-Output ('SUMMARY: ' + $report.verdict)
    }
}

if ($Apply) {
    if ($applyResult -and $applyResult.applied) { exit 0 }
    if ($report.verdict -like 'update available*') { exit 0 }
    exit 0
}
if ($report.verdict -like 'update available*' -or $report.verdict -like 'same version upstream*') { exit 4 }
if ($report.verdict -like 'cannot compare*') { exit 3 }
if ($report.repo_error -and -not $remoteManifest) { exit 3 }
exit 0
