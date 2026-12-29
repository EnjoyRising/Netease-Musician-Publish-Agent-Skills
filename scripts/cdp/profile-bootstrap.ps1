<#
.SYNOPSIS
    Mark a dedicated CDP profile as "already introduced", so Edge stops showing the
    sign-in / sync / recommendation UI on it.

.DESCRIPTION
    Edge and Chrome decide whether to run their first-run experience by reading flags
    inside the user-data-dir. A fresh --remote-debugging-port profile has none of them
    set, so it greets the agent with browser-level dialogs: sign in to Microsoft here,
    sync your data everywhere, try the recommended settings. Those dialogs are browser
    UI, not page content: CDP cannot click them and Page.captureScreenshot cannot see
    them, so they sit on top of the QR code while every script reports success.

    This script writes those flags BEFORE the browser's first launch on that profile:

      <profile>\\Default\\Preferences   browser.has_seen_welcome_page, signin.allowed=false,
                                       sync.requested=false, profile.exit_type=Normal, ...
      <profile>\\Local State           signin.allowed=false, fre.has_first_visible_browser_session_completed

    The Preferences file that Chromium actually reads is the one inside the profile
    directory (Default), not <user-data-dir>\\Preferences -- a file at the root of
    user-data-dir is inert, no matter how plausible it looks. Local State does sit at
    the root, which is why the two files have different parents here.

    Two hard rules, both enforced here:

      1. Only the profile you name is touched. The browser default profile
         (%%LOCALAPPDATA%%\\Microsoft\\Edge\\User Data) is refused by name, because the
         whole point is to leave the user's own browser alone.
      2. No registry, no policy, no service, no scheduled task. Nothing outside that
         folder changes, so no "managed by your organization" banner appears and
         nothing is installed on the machine.

    A running browser keeps these files open: close it (the profile's own processes)
    before applying.

    Default is a dry run: prints the keys it would set, writes nothing.

    Exit codes: 0 done or nothing to do, 2 refused (wrong folder / browser running).

.PARAMETER ProfileDir
    The dedicated user-data-dir, normally <skill>\\cdp-profile.

.PARAMETER Apply
    Actually write. Without it the script only reports.

.EXAMPLE
    pwsh ./scripts/cdp/profile-bootstrap.ps1
    pwsh ./scripts/cdp/profile-bootstrap.ps1 -Apply
#>
[CmdletBinding()]
param(
    [string]$ProfileDir = '',
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'

if (-not $ProfileDir) {
    $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $ProfileDir = Join-Path $root 'cdp-profile'
}

$full = [System.IO.Path]::GetFullPath($ProfileDir)

# Guard 1: never touch the browser's own profile.
$defaultEdge = [System.IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data'))
if ($full.TrimEnd('\') -eq $defaultEdge.TrimEnd('\') -or $full -match '(?i)\\Microsoft\\Edge\\User Data') {
    Write-Output 'REFUSED: that is the browser''s own profile. This script only ever touches a dedicated --user-data-dir.'
    exit 2
}
if ($full -match '(?i)\\Google\\Chrome\\User Data') {
    Write-Output 'REFUSED: that is the browser''s own profile. Point -ProfileDir at a dedicated --user-data-dir.'
    exit 2
}

# Guard 2: a running browser holds Preferences open and flushes it on exit.
$busy = @(Get-CimInstance Win32_Process -Filter "Name='msedge.exe' OR Name='chrome.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -and $_.CommandLine -like "*$full*" })
if ($busy.Count -gt 0) {
    Write-Output ('REFUSED: {0} browser process(es) are using {1}. Close that window first, then re-run.' -f $busy.Count, $full)
    exit 2
}

$changes = New-Object System.Collections.ArrayList
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Set-KeyPath {
    param($Obj, [string[]]$Path, $Value)
    $cur = $Obj
    for ($i = 0; $i -lt ($Path.Count - 1); $i++) {
        $p = $Path[$i]
        $has = $cur.PSObject.Properties.Name -contains $p
        if (-not $has -or $null -eq $cur.$p -or $cur.$p -isnot [pscustomobject]) {
            $cur | Add-Member -NotePropertyName $p -NotePropertyValue ([pscustomobject]@{}) -Force
        }
        $cur = $cur.$p
    }
    $leaf = $Path[$Path.Count - 1]
    $old = $null
    if ($cur.PSObject.Properties.Name -contains $leaf) { $old = $cur.$leaf }
    $cur | Add-Member -NotePropertyName $leaf -NotePropertyValue $Value -Force
    return $old
}

function Read-JsonFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return [pscustomobject]@{} }
    try {
        $text = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
        if (-not $text.Trim()) { return [pscustomobject]@{} }
        return ($text | ConvertFrom-Json)
    } catch {
        $bak = $Path + '.unreadable-' + (Get-Date).ToString('yyyyMMddHHmmss')
        Copy-Item -LiteralPath $Path -Destination $bak -Force
        Write-Output ('NOTE: {0} was not valid JSON; kept a copy at {1} and started clean' -f (Split-Path -Leaf $Path), (Split-Path -Leaf $bak))
        return [pscustomobject]@{}
    }
}

# What a "quiet" profile looks like. Only keys that are actually registered for these
# files: distribution.* lives in the installer's master_preferences and is ignored here,
# so writing it would just look like it did something.
$prefSpec = [ordered]@{
    'browser.has_seen_welcome_page'  = $true
    'browser.check_default_browser'  = $false
    'signin.allowed'                 = $false
    'signin.allowed_on_next_startup' = $false
    'sync.requested'                 = $false
    'sync.has_setup_completed'       = $false
    'profile.exit_type'              = 'Normal'
    'profile.exited_cleanly'         = $true
}

$stateSpec = [ordered]@{
    'signin.allowed'                                   = $false
    'signin.allowed_on_next_startup'                   = $false
    'browser.last_redirect_origin'                     = ''
    'fre.has_first_visible_browser_session_completed'  = $true
}

Write-Output ('PROFILE  {0}' -f $full)
Write-Output ('MODE     {0}' -f $(if ($Apply) { 'apply' } else { 'dry-run (add -Apply to write)' }))

if (-not (Test-Path -LiteralPath $full)) {
    if ($Apply) { New-Item -ItemType Directory -Force -Path $full | Out-Null }
    Write-Output 'NOTE: the profile folder does not exist yet; it will be created on apply'
}

$targets = @(
    [pscustomobject]@{ File = (Join-Path $full 'Default\Preferences'); Spec = $prefSpec },
    [pscustomobject]@{ File = (Join-Path $full 'Local State'); Spec = $stateSpec }
)

foreach ($t in $targets) {
    $doc = Read-JsonFile -Path $t.File
    foreach ($k in $t.Spec.Keys) {
        $parts = $k.Split('.')
        $old = Set-KeyPath -Obj $doc -Path $parts -Value $t.Spec[$k]
        $from = '(unset)'
        if ($null -ne $old) { $from = [string]$old }
        $label = if ($t.File -like '*Default\Preferences') { 'Default\Prefs' } else { 'Local State' }
        [void]$changes.Add(('{0,-14} {1,-46} {2} -> {3}' -f $label, $k, $from, $t.Spec[$k]))
    }
    if ($Apply) {
        $dir = Split-Path -Parent $t.File
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
        [System.IO.File]::WriteAllText($t.File, ($doc | ConvertTo-Json -Depth 24), $utf8)
    }
}

foreach ($c in $changes) { Write-Output ('  ' + $c) }
Write-Output ('KEYS     {0}' -f $changes.Count)

if ($Apply) {
    Write-Output 'DONE     profile marked as introduced; the next launch of this profile should open straight to a blank window'
} else {
    Write-Output 'DRY-RUN  nothing written'
}
exit 0
