<#
.SYNOPSIS
    Start the browser this skill drives: own profile, debug port, and a window size that
    fits the screen it is running on.

.DESCRIPTION
    The launch used to be copy-pasted from the docs, which is how a 1500x1100 window
    ends up requested on a 1366x768 laptop, gets clipped by the OS, and hides the QR
    code behind a scrollbar. This script asks the screen how much room there is and
    never asks for more:

        requested 1500x1100   -> actual min(1500, workarea.w - 80) x min(1100, workarea.h - 80)

    It also fixes the flags in one place, so a run cannot forget --disable-sync or
    --disable-extensions (the popups those two prevent are described in
    references/cdp-channel.md sections 2.4 and 2.5).

    Idempotent: if the debug port already answers, it reports "already_running" and
    starts nothing. That makes it safe to call at the top of every run.

    Window position is pinned to the top-left corner of the work area. Position does
    not affect CDP coordinates (they are viewport-relative), but it does affect the
    window screenshot, and a deterministic rect is what makes that screenshot
    comparable between runs.

.PARAMETER Bootstrap
    Run profile-bootstrap.ps1 -Apply first (marks the profile as already introduced).
    Requires the browser to be closed; harmless when it already is.

.PARAMETER NoStart
    Print the plan (exe path, window size, arguments) and exit without launching.

.EXAMPLE
    pwsh ./scripts/cdp/launch.ps1 -Bootstrap
    pwsh ./scripts/cdp/launch.ps1 -NoStart
    pwsh ./scripts/cdp/launch.ps1 -Width 1280 -Height 900

.NOTES
    Exit codes: 0 port answering (started or already running), 2 could not launch.
#>
[CmdletBinding()]
param(
    [string]$ProfileDir = '',
    [int]$Port = 9222,
    [int]$Width = 1500,
    [int]$Height = 1100,
    [string]$Url = 'about:blank',
    [ValidateSet('edge', 'chrome')][string]$Browser = 'edge',
    [switch]$Bootstrap,
    [switch]$NoStart,
    [int]$ReadyTimeoutSec = 25
)

$ErrorActionPreference = 'Stop'

$skillRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $ProfileDir) { $ProfileDir = Join-Path $skillRoot 'cdp-profile' }

function Test-DebugPort {
    param([int]$Port)
    try {
        $r = Invoke-WebRequest -Uri ("http://127.0.0.1:{0}/json/version" -f $Port) -UseBasicParsing -TimeoutSec 2
        return ($r.StatusCode -eq 200)
    } catch { return $false }
}

function Find-BrowserExe {
    param([string]$Kind)
    $candidates = @()
    if ($Kind -eq 'edge') {
        $candidates = @(
            (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
            (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
            (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\Application\msedge.exe')
        )
    } else {
        $candidates = @(
            (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
            (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
            (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
        )
    }
    foreach ($c in $candidates) { if ($c -and (Test-Path -LiteralPath $c)) { return $c } }
    return $null
}

function Get-WorkArea {
    # The usable desktop, not the screen: the taskbar is not ours to overlap.
    Add-Type -AssemblyName System.Windows.Forms
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    return [pscustomobject]@{ x = $wa.X; y = $wa.Y; w = $wa.Width; h = $wa.Height }
}

$plan = [ordered]@{
    requested = ('{0}x{1}' -f $Width, $Height)
    profile   = $ProfileDir
    port      = $Port
}

$exe = Find-BrowserExe -Kind $Browser
if (-not $exe) { Write-Output ('LAUNCH FAILED: no {0} executable found' -f $Browser); exit 2 }
$plan.exe = $exe

$wa = Get-WorkArea
$plan.work_area = ('{0}x{1}' -f $wa.w, $wa.h)
$margin = 80
$w = [Math]::Min($Width, [Math]::Max(900, $wa.w - $margin))
$h = [Math]::Min($Height, [Math]::Max(600, $wa.h - $margin))
$plan.window_size = ('{0}x{1}' -f $w, $h)
if ($w -lt $Width -or $h -lt $Height) { $plan.shrunk = $true }

$launchArgs = @(
    ("--user-data-dir={0}" -f $ProfileDir),
    ("--remote-debugging-port={0}" -f $Port),
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-sync',
    '--disable-extensions',
    ("--window-size={0},{1}" -f $w, $h),
    ("--window-position={0},{1}" -f $wa.x, $wa.y),
    $Url
)
$plan.arguments = $launchArgs

if ($NoStart) { ($plan | ConvertTo-Json -Depth 6); exit 0 }

if (Test-DebugPort -Port $Port) {
    $plan.already_running = $true
    $plan.ready = $true
    ($plan | ConvertTo-Json -Depth 6)
    exit 0
}

if ($Bootstrap) {
    $bs = Join-Path $PSScriptRoot 'profile-bootstrap.ps1'
    if (Test-Path -LiteralPath $bs) {
        $bso = & $bs -ProfileDir $ProfileDir -Apply 2>&1
        $plan.bootstrap = (@($bso) | Select-Object -Last 1)
        if ($LASTEXITCODE -eq 2) { Write-Output ('LAUNCH FAILED: profile-bootstrap refused: ' + $plan.bootstrap); exit 2 }
    }
}

if (-not (Test-Path -LiteralPath $ProfileDir)) { New-Item -ItemType Directory -Force -Path $ProfileDir | Out-Null }
$proc = Start-Process -FilePath $exe -ArgumentList $launchArgs -PassThru
$plan.pid = $proc.Id

$deadline = [DateTime]::UtcNow.AddSeconds($ReadyTimeoutSec)
$ready = $false
while ([DateTime]::UtcNow -lt $deadline) {
    if (Test-DebugPort -Port $Port) { $ready = $true; break }
    Start-Sleep -Milliseconds 500
}
$plan.ready = $ready
if (-not $ready) {
    Write-Output ($plan | ConvertTo-Json -Depth 6)
    Write-Output ('LAUNCH FAILED: port {0} did not answer within {1}s' -f $Port, $ReadyTimeoutSec)
    exit 2
}
$plan | ConvertTo-Json -Depth 6
exit 0
