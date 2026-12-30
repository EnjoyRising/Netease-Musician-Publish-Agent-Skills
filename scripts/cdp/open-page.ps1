<#
.SYNOPSIS
    Open (or reuse) the pinned tab, go to a page, screenshot it, and report where it landed.

.DESCRIPTION
    One command for the two steps that used to be improvised: open the tab, and prove
    what it shows. It pins the tab id, so the next click/setfile call cannot end up in
    another window; and it always writes a screenshot, because the first screen of a
    run is either the workbench or a QR login page, and the person who has to scan
    that code needs the picture, not a description of it.

    The viewport size is part of the output on purpose: a narrow window clips the
    login card and hides the QR code behind a horizontal scrollbar. Two separate
    judgements come out of it, and they are not the same question:

      viewport        how much room the page has (innerW x innerH, CSS pixels)
      qr_in_viewport  whether the QR image's box actually fits inside that room

    The first is machine-specific, so it is reported but never required to equal any
    particular number. The second is a relationship between element and viewport, so
    it holds on a 1366x768 laptop and a 2560x1440 monitor alike -- that is the one to
    act on before asking a person to scan. dpr / zoom are reported because a screenshot
    pixel only equals a CSS pixel when zoom is 100% and DPR is 1.

    Every run also drops cache\cdp\device.json (inner/outer/chrome/window_pos/dpr/
    zoom/work_area/QR rect). It costs nothing and turns "the click landed in the wrong
    place" into a comparison instead of an argument.

    Login state comes from the URL -- a /#/login hash means the session is gone --
    not from cookies: the musician console does not expose its login cookie to
    document.cookie, so a cookie check reports "logged out" on a perfectly good session.

    -OsShot adds a second picture taken from the browser window instead of from the
    page. The two answer different questions and only one of them answers the one that
    matters when a human has to look at the screen:

      page shot    (Page.captureScreenshot)  page content. NEVER contains browser UI.
      window shot  (screen grab of the rect) what the user actually sees in that window,
                                             browser chrome and any sign-in / sync /
                                             "extension added" bubble included.

    A browser-level dialog is browser UI, so a clean page shot proves nothing about
    whether the QR code is visible. Check the window shot before asking anyone to scan.
    The grab is of the window rect, not of the whole desktop: a desktop grab taken
    while another window is in front just photographs that other window.

    Raising is opt-in (-Raise) and its result is verified with GetForegroundWindow, so
    "raised: false" means the window is not in front -- not that the raise was merely
    attempted. Runs without -Raise never move the window: CDP actions do not need OS
    focus, so a routine checkpoint must not steal it. They still report
    os_shot_in_front so the picture's trustworthiness is stated, not assumed. Pass
    -Raise whenever the picture is for a human (scan pages) or is evidence.

    Exit codes:
      0  page reached, logged in
      3  page reached, but it is a login screen: the user has to scan the QR code
         in that window. Do not try to log in on their behalf.

.EXAMPLE
    pwsh ./scripts/cdp/open-page.ps1 -ReuseBlank -OsShot -Raise -Shot '.\cache\shots\login.png'
    pwsh ./scripts/cdp/open-page.ps1 -Url 'https://music.163.com/musician/artist/home'

.NOTES
    -ReuseBlank is the first command of a run: the browser was launched with
    about:blank as its first page, so this takes that page over, navigates it, and pins
    its id. One tab instead of two, and the id is still pinned -- unlike a bare URL
    match, which can attach to a promo window. Use -NewTab only to recover when the
    pinned tab is gone (closed by hand, or the browser restarted).
#>
[CmdletBinding()]
param(
    [string]$Url = 'https://music.163.com/musician/artist/home',
    [string]$Shot = '',
    [switch]$OsShot,
    [switch]$Raise,
    [switch]$NewTab,
    [switch]$ReuseBlank,
    [string]$TargetId = '',
    [string]$StateFile = '',
    [int]$Port = 9222,
    [int]$WaitMs = 6000,
    [int]$ReadyTimeoutMs = 20000,
    [int]$MinWidth = 1100,
    [string]$DeviceFile = '',
    [switch]$NoDeviceFile,
    [int]$TimeoutMs = 60000
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'CdpSession.ps1')

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $Shot) { $Shot = Join-Path $root 'cache\shots\cdp-page.png' }

function Get-BrowserProcess {
    # Match the window by page title first: several browser windows can be open (the
    # user's own Edge among them), and shooting the wrong one is worse than shooting
    # none. Falls back to any browser window only when no title matches.
    param([string]$Title, [string]$ProcessName = 'msedge,chrome')
    $procs = @(Get-Process -Name ($ProcessName -split ',') -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })
    if ($Title) {
        $hit = $procs | Where-Object { $_.MainWindowTitle -eq $Title } | Select-Object -First 1
        if (-not $hit) { $hit = $procs | Where-Object { $_.MainWindowTitle -like "*$Title*" } | Select-Object -First 1 }
        if ($hit) { return $hit }
    }
    return ($procs | Select-Object -First 1)
}

function Initialize-Win32Win {
    # Loaded once. Both the raise and the read-only focus check need it, and the check
    # must work on runs that never raise -- so it cannot live inside Wait-Foreground.
    if ('Win32Win' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class Win32Win {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool f);
}
'@
}

function Test-Foreground {
    # Read-only: is this window the one in front? Never moves anything, so it is safe to
    # call on runs that must not steal the user's focus.
    param([IntPtr]$Hwnd)
    if ($Hwnd -eq [IntPtr]::Zero) { return $false }
    try {
        Initialize-Win32Win
        return ([Win32Win]::GetForegroundWindow() -eq $Hwnd)
    } catch { return $false }
}

function Wait-Foreground {
    # SetForegroundWindow alone fails whenever the caller is not already the foreground
    # process -- Windows just refuses, and the "raised" claim becomes a lie while the
    # shot quietly contains whatever window was on top. Attach our input queue to the
    # foreground thread, then read GetForegroundWindow back and report that.
    param([IntPtr]$Hwnd)
    if ($Hwnd -eq [IntPtr]::Zero) { return $false }
    try {
        Initialize-Win32Win
        if ([Win32Win]::IsIconic($Hwnd)) { [void][Win32Win]::ShowWindow($Hwnd, 9) }
        [void][Win32Win]::ShowWindow($Hwnd, 5)
        if ([Win32Win]::GetForegroundWindow() -ne $Hwnd) {
            $fg = [Win32Win]::GetForegroundWindow()
            $otherPid = 0
            $fgTid = [Win32Win]::GetWindowThreadProcessId($fg, [ref]$otherPid)
            $myTid = [Win32Win]::GetCurrentThreadId()
            [void][Win32Win]::AttachThreadInput($myTid, $fgTid, $true)
            [void][Win32Win]::BringWindowToTop($Hwnd)
            [void][Win32Win]::SetForegroundWindow($Hwnd)
            [void][Win32Win]::AttachThreadInput($myTid, $fgTid, $false)
        }
        Start-Sleep -Milliseconds 700
        return ([Win32Win]::GetForegroundWindow() -eq $Hwnd)
    } catch { return $false }
}

function Save-WindowShot {
    # The window, not the desktop: a full-screen grab proves nothing about the browser
    # when any other window happens to be in front (it just shows that window). The
    # rect is clipped to the screen and reported, because a window larger than the
    # display cannot be photographed whole.
    param([IntPtr]$Hwnd, [string]$Path)
    Add-Type -AssemblyName System.Drawing
    Add-Type -AssemblyName System.Windows.Forms
    $r = New-Object Win32Win+RECT
    [void][Win32Win]::GetWindowRect($Hwnd, [ref]$r)
    $screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $x = [Math]::Max($r.Left, $screen.Left)
    $y = [Math]::Max($r.Top, $screen.Top)
    $right = [Math]::Min($r.Right, $screen.Right)
    $bottom = [Math]::Min($r.Bottom, $screen.Bottom)
    $w = $right - $x
    $h = $bottom - $y
    $clipped = ($x -ne $r.Left) -or ($y -ne $r.Top) -or ($right -ne $r.Right) -or ($bottom -ne $r.Bottom)
    if ($w -le 0 -or $h -le 0) { return $null }
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose()
    $bmp.Dispose()
    return [pscustomobject]@{ Path = $Path; Width = $w; Height = $h; Clipped = $clipped }
}

function Save-DeviceProfile {
    # The numbers that make a coordinate bug reproducible on another machine: DPR,
    # zoom, chrome thickness, working area, where the window sits. Written every run,
    # read only when something goes wrong -- this file plus one screenshot explains
    # most "the click went to the wrong place" reports.
    param([string]$Path, $State)
    if (-not $Path) { $Path = Join-Path $root 'cache\cdp\device.json' }
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $wa = $null
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $r = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $wa = ('{0}x{1}' -f $r.Width, $r.Height)
    }
    catch { }
    $o = [ordered]@{
        at         = (Get-Date).ToString('s')
        url        = $State.u
        inner      = ('{0}x{1}' -f $State.w, $State.h)
        outer      = ('{0}x{1}' -f $State.ow, $State.oh)
        chrome     = ('{0}x{1}' -f ($State.ow - $State.w), ($State.oh - $State.h))
        window_pos = ('{0},{1}' -f $State.sx, $State.sy)
        dpr        = $State.dpr
        zoom       = $State.zoom
        work_area  = $wa
        qr_rect    = $State.qrRect
        ua         = $State.ua
    }
    [System.IO.File]::WriteAllText($Path, ($o | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    return $Path
}

$raised = $false
$winShot = $null
$waited = 0
# A fixed sleep is a coin toss on a cold profile: the login card renders its frame at
# once and the QR image only after its own request comes back, so "waited 6 seconds"
# can still photograph an empty white card. Poll for the thing that has to be there --
# a rendered QR image on the login route -- and say how long that took.
#
# "Rendered" is not the same as "scannable": the card can be fully drawn and still sit
# half outside a narrow viewport. qr_in_rect measures the image box against the
# viewport, which is a relationship, so it holds on any screen size -- unlike a
# hardcoded minimum width, which only describes the machine it was measured on.
$probeJs = @'
(() => {
  const big = [...document.images].filter(i => i.naturalWidth >= 120 && i.naturalHeight >= 120);
  const el = big[0];
  const r = el ? el.getBoundingClientRect() : null;
  const inVp = !!r && r.width >= 100 && r.height >= 100 && r.left >= -1 && r.top >= -1 &&
               r.right <= innerWidth + 1 && r.bottom <= innerHeight + 1;
  return {
    u: location.href, t: document.title, w: innerWidth, h: innerHeight,
    ow: outerWidth, oh: outerHeight, sx: screenX, sy: screenY,
    qr: big.length > 0, qrInVp: inVp,
    qrRect: r ? [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)] : null,
    dpr: devicePixelRatio, zoom: Math.round((outerWidth / innerWidth) * 100) / 100,
    rs: document.readyState, ua: navigator.userAgent
  };
})()
'@

$session = Open-CdpSession -Port $Port -UrlFilter 'music.163.com' -TimeoutMs $TimeoutMs -TargetId $TargetId -StateFile $StateFile -NewTab:$NewTab -ReuseBlank:$ReuseBlank -NewTabUrl $Url
try {
    if ($session.Source -ne 'newtab') {
        Invoke-Cdp -Session $session -Method 'Page.navigate' -Params @{ url = $Url } | Out-Null
    }
    Start-Sleep -Milliseconds $WaitMs
    $deadline = [DateTime]::UtcNow.AddMilliseconds($ReadyTimeoutMs)
    $started = [DateTime]::UtcNow
    while ($true) {
        $state = Invoke-CdpEval -Session $session -Expression $probeJs
        $onLogin = [bool]($state.u -like '*/login*')
        $settled = ($state.rs -eq 'complete') -and ((-not $onLogin) -or $state.qr)
        if ($settled -or [DateTime]::UtcNow -ge $deadline) { break }
        Start-Sleep -Milliseconds 500
    }
    $waited = [int]([DateTime]::UtcNow - $started).TotalMilliseconds
    Save-CdpScreenshot -Session $session -Path $Shot | Out-Null
    $proc = Get-BrowserProcess -Title $state.t
    if ($proc) {
        # Raising is a separate, explicit request: CDP actions (evaluate, dispatched
        # clicks, file inputs) do not need focus, so a routine page-shot checkpoint must
        # not yank the browser in front of whatever the user is doing. Without -Raise we
        # only READ the focus state and mark the window shot unreliable when it is not
        # in front -- the picture is still written, its trustworthiness is not assumed.
        if ($Raise) { $raised = Wait-Foreground -Hwnd $proc.MainWindowHandle }
        else { $raised = Test-Foreground -Hwnd $proc.MainWindowHandle }
    }
    if ($OsShot -and $proc) {
        $osPath = [System.IO.Path]::Combine((Split-Path -Parent $Shot), ([System.IO.Path]::GetFileNameWithoutExtension($Shot) + '.os.png'))
        $winShot = Save-WindowShot -Hwnd $proc.MainWindowHandle -Path $osPath
    }
}
finally {
    Close-CdpSession $session
}

$login = [bool]($state.u -like '*/login*')
$narrow = [bool]($state.w -lt $MinWidth)
$qrInVp = [bool]$state.qrInVp

$hint = @()
if ($login) { $hint += 'login screen: ask the user to scan the QR code in that window, then re-run with -Shot to confirm the workbench' }
if ($narrow) { $hint += ('viewport is {0}x{1}, narrower than {2}: the login card gets clipped, relaunch with scripts/cdp/launch.ps1 (sizes itself to the screen) or widen this window' -f $state.w, $state.h, $MinWidth) }
if ($login -and -not $state.qr) { $hint += 'the login card is still empty: the QR image has not rendered yet (network slow or the card is blocked). Do not send this picture; re-run in a few seconds' }
if ($login -and $state.qr -and -not $qrInVp) { $hint += ('the QR image is drawn but sits outside the viewport (rect={0} viewport={1}x{2}): the code is clipped or scrolled off. Maximize the window, then re-run before asking anyone to scan' -f (($state.qrRect | ForEach-Object { $_ }) -join ','), $state.w, $state.h) }

$devicePath = $null
if (-not $NoDeviceFile) {
    try { $devicePath = Save-DeviceProfile -Path $DeviceFile -State $state } catch { $devicePath = $null }
}

$out = [ordered]@{
    url            = $state.u
    title          = $state.t
    viewport       = ('{0}x{1}' -f $state.w, $state.h)
    dpr            = $state.dpr
    zoom           = $state.zoom
    login          = $login
    qr_rendered    = [bool]$state.qr
    qr_in_viewport = $qrInVp
    qr_rect        = $state.qrRect
    waited_ms      = $waited
    shot           = $Shot
    target         = $session.Target.id
    target_source  = $session.Source
}
if ($devicePath) { $out.device_file = $devicePath }
if ($session.Note) { $out.warning = $session.Note }
if ($Raise -or $OsShot) { $out.raised = $raised }
if ($OsShot) {
    if ($winShot) {
        $out.os_shot = $winShot.Path
        $out.os_shot_size = ('{0}x{1}' -f $winShot.Width, $winShot.Height)
        $out.os_shot_in_front = $raised
        if ($winShot.Clipped) { $out.os_shot_clipped = $true }
    } else {
        $out.os_shot = $null
        $out.os_shot_error = 'no browser window handle: the window may be minimized to the tray, or it is not msedge/chrome'
    }
    if (-not $raised) { $hint += 'the browser window is NOT in front: this window shot may show another window. Pass -Raise when the picture has to show this window (scan pages, evidence for the user)' }
}
if ($hint.Count -gt 0) { $out.hint = $hint }
$out | ConvertTo-Json -Depth 10

if ($login) { exit 3 }
exit 0
