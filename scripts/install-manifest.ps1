<#
.SYNOPSIS
    Verify that a copy of this skill is complete, or regenerate the file list.

.DESCRIPTION
    An interrupted extract leaves a folder that looks installed: the top level is
    there, some references are there, and the missing parts only show up much later
    as a script that suddenly cannot be found. A plain "did the folder exist" check
    cannot see that, so this script compares the tree against a shipped list.

    Verify (default): read assets/install-manifest.json, report present / missing /
    extra, exit 2 when anything listed is absent.
    -Write: rebuild assets/install-manifest.json from the current tree. Run it after
    adding or removing any file, and before packaging a release.

    Ignored on purpose: .git, .claude, __pycache__, releases (the user's own release
    trees), cache (scratch), cdp-profile (the browser login state the CDP channel
    needs -- a credential, never part of the skill), archives (*.zip), logs, and the
    manifest itself. Each entry records bytes and a sha256; verification compares paths
    only (so a checkout with different line endings still verifies), while
    scripts/update.ps1 uses sha256 to decide which files actually changed.

    Exit codes:
      0  complete (extra files do not fail it, they are reported)
      2  incomplete: listed file(s) missing, or no manifest at all

.PARAMETER Repo
    Repository root. Default: the parent folder of this script.

.PARAMETER Write
    Regenerate the manifest instead of verifying.

.PARAMETER Quiet
    Print one summary line only.

.EXAMPLE
    pwsh ./scripts/install-manifest.ps1
.EXAMPLE
    pwsh ./scripts/install-manifest.ps1 -Write
#>
[CmdletBinding()]
param(
    [string]$RepoRoot,
    [switch]$Write,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

function Get-InstallManifestPath([string]$root) {
    return (Join-Path $root 'assets\install-manifest.json')
}

function Get-LongPath([string]$p) {
    # A folder reached through an 8.3 short name (C:\Users\FIREBA~1\...) is fine to
    # enter, but Get-ChildItem hands back long-name FullNames. Cutting the short root
    # off those strings then eats a few characters of the relative path, and every
    # file looks "extra" with a mangled prefix. Expand the root first so both sides
    # of the comparison use the same spelling.
    try {
        if (-not ('Ncm.PathNative' -as [type])) {
            Add-Type -Namespace Ncm -Name PathNative -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern uint GetLongPathNameW(string shortPath, System.Text.StringBuilder longPath, uint bufferLength);
'@ -ErrorAction Stop
        }
        $sb = New-Object System.Text.StringBuilder 4096
        $n = [Ncm.PathNative]::GetLongPathNameW($p, $sb, [uint32]4096)
        if ($n -gt 0) { return $sb.ToString().TrimEnd('\', '/') }
    } catch {
        # no P/Invoke available: fall through to the string as given
    }
    return $p.TrimEnd('\', '/')
}

function Get-RepoFileList([string]$root) {
    # 'releases' is where users keep their own release trees when they choose to
    # put them inside the skill folder; 'cache' is disposable scratch space.
    # 'cdp-profile' is the browser login state the CDP channel needs: a credential
    # that sits next to 'cache' but must never be cleaned with it. None of the
    # three is part of the skill, so none is ever counted.
    $skipDirs = @('.git', '.claude', '__pycache__', '.vscode', '.idea', 'releases', 'cache', 'cdp-profile')
    $skipExt = @('.zip', '.log', '.tmp')
    $manifest = Get-InstallManifestPath $root
    $out = New-Object System.Collections.Generic.List[object]
    $all = Get-ChildItem -LiteralPath $root -File -Recurse -ErrorAction SilentlyContinue
    foreach ($f in $all) {
        if (-not $f.FullName.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw ("cannot relativize '{0}' against '{1}' -- pass -RepoRoot in its long form" -f $f.FullName, $root)
        }
        $rel = $f.FullName.Substring($root.Length).TrimStart('\', '/')
        $parts = $rel -split '[\\/]'
        $skip = $false
        foreach ($p in $parts[0..($parts.Count - 2)]) {
            if ($skipDirs -contains $p) { $skip = $true; break }
        }
        if ($skip) { continue }
        if ($skipExt -contains $f.Extension.ToLowerInvariant()) { continue }
        if ($f.FullName -eq $manifest) { continue }
        $sha = ''
        try {
            $sha = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        } catch {
            # Unreadable file: record the size and let the verifier treat the hash as
            # unknown instead of failing the whole manifest.
            $sha = ''
        }
        $out.Add([pscustomobject]@{ path = ($rel -replace '\\', '/'); bytes = $f.Length; sha256 = $sha })
    }
    $sorted = @($out | Sort-Object path)
    return $sorted
}

function New-InstallManifest([string]$root) {
    $files = Get-RepoFileList $root
    $obj = [ordered]@{
        _comment = 'File list of this skill, generated by scripts/install-manifest.ps1 -Write. Verify with scripts/install-manifest.ps1 or scripts/doctor.ps1. bytes and sha256 describe the file; sha256 is what scripts/update.ps1 compares to decide which files changed.'
        generated_utc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        count = $files.Count
        files = $files
    }
    return $obj
}

function Test-InstallManifest([string]$root) {
    $manifest = Get-InstallManifestPath $root
    $result = [pscustomobject]@{
        has_manifest = (Test-Path -LiteralPath $manifest)
        expected     = 0
        present      = 0
        missing      = @()
        extra        = @()
        notes        = @()
    }
    if (-not $result.has_manifest) {
        $result.notes += 'no manifest: this copy cannot prove it is complete'
        return $result
    }
    $m = $null
    try { $m = [System.IO.File]::ReadAllText($manifest, [System.Text.Encoding]::UTF8) | ConvertFrom-Json } catch {
        $result.notes += 'manifest is not valid JSON'
        return $result
    }
    $listed = @($m.files | ForEach-Object { [string]$_.path })
    $result.expected = $listed.Count
    $actual = Get-RepoFileList $root
    $actualPaths = @($actual | ForEach-Object { $_.path })
    $missing = New-Object System.Collections.Generic.List[string]
    foreach ($p in $listed) {
        if ($actualPaths -notcontains $p) { $missing.Add($p) }
    }
    $extra = New-Object System.Collections.Generic.List[string]
    foreach ($p in $actualPaths) {
        if ($listed -notcontains $p) { $extra.Add($p) }
    }
    $result.missing = @($missing)
    $result.extra = @($extra)
    $result.present = $listed.Count - $missing.Count
    return $result
}

# dot-sourced: expose the functions, run nothing
if ($MyInvocation.InvocationName -eq '.') { return }

if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent $PSScriptRoot }
$RepoRoot = Get-LongPath ((Resolve-Path -LiteralPath $RepoRoot).Path)
$manifestPath = Get-InstallManifestPath $RepoRoot

if ($Write) {
    if (-not (Test-Path -LiteralPath (Split-Path -Parent $manifestPath))) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $manifestPath) -Force | Out-Null
    }
    $obj = New-InstallManifest $RepoRoot
    $json = $obj | ConvertTo-Json -Depth 4
    [System.IO.File]::WriteAllText($manifestPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    Write-Output ("wrote  : {0}" -f $manifestPath)
    Write-Output ("files  : {0}" -f $obj.count)
    exit 0
}

$r = Test-InstallManifest $RepoRoot
if (-not $Quiet) {
    Write-Output ("manifest: {0}" -f $manifestPath)
    if (-not $r.has_manifest) {
        Write-Output 'ERROR   no manifest in this copy'
        Write-Output 'HINT    regenerate it with: pwsh ./scripts/install-manifest.ps1 -Write'
        Write-Output 'SUMMARY: cannot verify, treat the install as incomplete'
        exit 2
    }
    Write-Output ("expected: {0}   present: {1}   missing: {2}   extra: {3}" -f $r.expected, $r.present, $r.missing.Count, $r.extra.Count)
    foreach ($p in $r.missing) { Write-Output ("MISSING {0}" -f $p) }
    foreach ($p in $r.extra) { Write-Output ("EXTRA   {0}" -f $p) }
    foreach ($n in $r.notes) { Write-Output ("NOTE    {0}" -f $n) }
    Write-Output '---'
    $realExtra = @($r.extra | Where-Object { $_ -ne 'scripts/install-manifest.ps1' })
    if ($r.missing.Count -gt 0) {
        Write-Output ("SUMMARY: incomplete, {0} file(s) missing -- re-extract the whole package instead of patching files one by one" -f $r.missing.Count)
    } elseif ($r.notes.Count -gt 0) {
        Write-Output 'SUMMARY: manifest unusable'
    } elseif ($realExtra.Count -gt 0) {
        # An interrupted extract that was retried on top of the old folder leaves
        # strays behind; a clean unpack leaves exactly one known file (this script).
        Write-Output ("SUMMARY: complete, {0} files, but {1} unexpected file(s) above -- delete the directory and re-extract" -f $r.present, $realExtra.Count)
    } else {
        Write-Output ("SUMMARY: complete, {0} files" -f $r.present)
    }
} else {
    if ($r.notes.Count -gt 0) { Write-Output ('install: ' + $r.notes[0]) }
}

if (-not $r.has_manifest -or $r.missing.Count -gt 0 -or $r.notes.Count -gt 0) { exit 2 }
exit 0
