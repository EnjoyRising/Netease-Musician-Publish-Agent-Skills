<#
.SYNOPSIS
    Open (or reuse) the pinned tab, go to a page, screenshot it, and report where it landed.

.DESCRIPTION
    One command for the two steps that used to be improvised: open the tab, and prove
    what it shows. It pins the tab id, so the next click/setfile call cannot end up in
    another window; and it always writes a screenshot, because the first screen of a
    run is either the workbench or a QR login page, and the person who has to scan
    that code needs the picture, not a description of it.

    The login code is exported, not photographed: the QR on the sign-in card is a
    <canvas> inside a same-origin iframe, so its native pixels come out with toDataURL
    and get written to qr_file (default cache\shots\qr.png). That makes "is the code
    inside the viewport" moot -- a code sitting below the fold is still scannable. Two
    numbers are still reported, and they answer different questions:

      viewport        how much room the page has (innerW x innerH, CSS pixels)
      qr_in_viewport  whether the code's box happens to fit inside that room

    The first is machine-specific, so it is reported but never required to equal any
    particular number. The second is now informational: false is normal on a small
    window and is no longer a reason to resize anything. If the export fails (an <img>
    QR, or a tainted canvas) the script falls back to a clipped screenshot of the box,
    which also ignores the viewport, and only then points at -OsShot.

    Candidates are ranked by AREA among near-square images/canvases >=120px, across the
    top page and same-origin iframes. Taking the first match instead picks up small
    square glyphs -- the "scan to log in" icon is 34x34 -- and reports a QR that is not
    one. dpr / zoom are reported because a screenshot pixel only equals a CSS pixel when
    zoom is 100% and DPR is 1.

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
      3  page reached, but it is a login screen: hand the user qr_file and wait for the scan
         Do not try to log in on their behalf.

.EXAMPLE
    pwsh ./scripts/cdp/open-page.ps1 -ReuseBlank -OsShot -Raise -Shot '.\cache\shots\login.png'
    pwsh ./scripts/cdp/open-page.ps1 -Url 'https://music.163.com/musician/artist/home'
    pwsh ./scripts/cdp/open-page.ps1 -NoShot -OsShot -Raise    # code only, no page picture
    pwsh ./scripts/cdp/open-page.ps1 -ReuseBlank -NoQr        # look at the pinned tab, do not move it

.NOTES
    -Url is empty by default, and that is deliberate: no -Url means NO navigation. This
    command used to default to the console home page, so every call -- including one made
    only to look at the current page or take a picture -- silently reloaded the pinned
    tab. An upload draft lives only in that page's session, so the reload threw it away
    without an error (the output still said pinned / login: false / a saved PNG).
    Opening a page and taking evidence are now separate jobs: pass -Url to go somewhere,
    use cdp.ps1 -Shot for a picture.

    A navigation that would destroy a draft is refused, not performed: if the pinned tab
    is on an upload route (songupload / uploadentry) or already holds typed values, chips
    or a chosen file, the call stops before Page.navigate and says what it found. -Force
    means "yes, discard it".

    -Shot takes a path. Omit it and the picture lands in cache\shots\cdp-page.png; a bare
    "-Shot" is a binding error, not a switch. -NoShot skips the page picture for runs that
    only need qr_file or the landing URL.
    -ReuseBlank is the first command of a run: the browser was launched with
    about:blank as its first page, so this takes that page over and pins its id. One tab
    instead of two, and the id is still pinned -- unlike a bare URL match, which can attach
    to a promo window. Use -NewTab only to recover when the pinned tab is gone (closed by
    hand, or the browser restarted).
#>
[CmdletBinding()]
param(
    [string]$Url = '',
    [switch]$Force,
    [string]$Shot = '',
    [switch]$NoShot,
    [string]$QrOut = '',
    [switch]$NoQr,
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
# -Shot takes a PATH, not a bare switch: a [string] parameter always needs a value, so
# "open-page -Shot" fails at binding time. Leave it out entirely and the default below
# applies; pass a path only when you want the picture somewhere else. -NoShot skips the
# page picture altogether -- for runs that only need the code or the landing URL.
if ($NoShot -and $PSBoundParameters.ContainsKey('Shot')) {
    throw '-NoShot and -Shot contradict each other: take the page picture (optionally with a path) or skip it'
}
if (-not $Shot) { $Shot = Join-Path $root 'cache\shots\cdp-page.png' }
if (-not $QrOut) { $QrOut = Join-Path $root 'cache\shots\qr.png' }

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
  const NEAR = (w, h) => { if (w < 120 || h < 120) return false; const r = w / h; return r > 0.85 && r < 1.18; };
  const cands = [];
  const scan = (doc, ox, oy, where) => {
    [...doc.querySelectorAll('img,canvas')].forEach(el => {
      const px = el.tagName === 'CANVAS' ? [el.width || 0, el.height || 0]
                                         : [el.naturalWidth || 0, el.naturalHeight || 0];
      if (!NEAR(px[0], px[1])) return;
      const r = el.getBoundingClientRect();
      if (r.width < 60 || r.height < 60) return;
      cands.push({ tag: el.tagName, px: px, area: r.width * r.height, where: where,
                   rect: [Math.round(r.left + ox), Math.round(r.top + oy), Math.round(r.width), Math.round(r.height)] });
    });
  };
  // Only a login route can show a login code. A signed-in console page also carries
  // near-square images (album art, a 800x800 promo QR for the app), and scanning those
  // reported "qr_rendered: true" on a perfectly logged-in home page -- which would have
  // sent the person a code that cannot be scanned. So the scan is gated on the route.
  const onLogin = /\/login/i.test(location.href) || /\/login/i.test(location.hash);
  if (onLogin) {
    scan(document, 0, 0, 'top');
    [...document.querySelectorAll('iframe')].forEach((f, i) => {
      try {
        const d = f.contentDocument; if (!d) return;
        const fr = f.getBoundingClientRect();
        scan(d, fr.left, fr.top, 'frame' + i);
      } catch (e) {}
    });
  }  // Largest near-square wins: a page carries small square icons (the "scan to log in"
  // glyph is 34x34) and taking the first match reports a QR that is not one.
  cands.sort((a, b) => b.area - a.area);
  const best = cands[0] || null;
  const inVp = !!best && best.rect[0] >= -1 && best.rect[1] >= -1 &&
               best.rect[0] + best.rect[2] <= innerWidth + 1 && best.rect[1] + best.rect[3] <= innerHeight + 1;
  return {
    u: location.href, t: document.title, w: innerWidth, h: innerHeight,
    ow: outerWidth, oh: outerHeight, sx: screenX, sy: screenY,
    scrollX: Math.round(scrollX), scrollY: Math.round(scrollY),
    qr: !!best, qrInVp: inVp, qrTag: best ? best.tag : null, qrWhere: best ? best.where : null,
    qrPx: best ? best.px : null,
    qrRect: best ? best.rect : null,
    qrSkip: onLogin ? null : 'not a login route: no login code can be on this page',
    dpr: devicePixelRatio, zoom: Math.round((outerWidth / innerWidth) * 100) / 100,
    rs: document.readyState, ua: navigator.userAgent
  };
})()
'@

# Exporting the code beats photographing it. The QR here is a <canvas> drawn inside a
# same-origin iframe, so toDataURL hands over its native pixels -- no viewport, no DPR,
# no window size involved. A QR that sits below the fold (or behind a narrow window) is
# then still scannable, which is why "maximize the window first" is no longer a step.
$exportJs = @'
(() => {
  const NEAR = (w, h) => { if (w < 120 || h < 120) return false; const r = w / h; return r > 0.85 && r < 1.18; };
  const cands = [];
  const scan = (doc, ox, oy) => {
    [...doc.querySelectorAll('img,canvas')].forEach(el => {
      const px = el.tagName === 'CANVAS' ? [el.width || 0, el.height || 0]
                                         : [el.naturalWidth || 0, el.naturalHeight || 0];
      if (!NEAR(px[0], px[1])) return;
      const r = el.getBoundingClientRect();
      if (r.width < 60 || r.height < 60) return;
      cands.push({ el: el, px: px, area: r.width * r.height,
                   rect: [Math.round(r.left + ox), Math.round(r.top + oy), Math.round(r.width), Math.round(r.height)] });
    });
  };
  scan(document, 0, 0);
  [...document.querySelectorAll('iframe')].forEach(f => {
    try {
      const d = f.contentDocument; if (!d) return;
      const fr = f.getBoundingClientRect();
      scan(d, fr.left, fr.top);
    } catch (e) {}
  });
  cands.sort((a, b) => b.area - a.area);
  const best = cands[0];
  if (!best) return { err: 'no near-square image or canvas at least 120px' };
  const base = { tag: best.el.tagName, px: best.px, rect: best.rect };
  if (best.el.tagName === 'CANVAS') {
    try { return Object.assign({ dataUrl: best.el.toDataURL('image/png') }, base); }
    catch (e) { return Object.assign({ err: 'toDataURL failed: ' + e.message }, base); }
  }
  return Object.assign({ err: 'not a canvas (fall back to a clipped screenshot)' }, base);
})()
'@

$session = Open-CdpSession -Port $Port -UrlFilter 'music.163.com' -TimeoutMs $TimeoutMs -TargetId $TargetId -StateFile $StateFile -NewTab:$NewTab -ReuseBlank:$ReuseBlank -NewTabUrl $(if ($Url) { $Url } else { 'about:blank' })
try {
    # No -Url, no navigation. See .NOTES: the old default (console home) reloaded the
    # pinned tab on every call, which is how a half-filled upload page disappears while
    # every field in the output still says success.
    $navigated = $false
    $draftSeen = $null
    if ($Url -and $session.Source -ne 'newtab') {
        if (-not $Force) {
            # Refuse to reload a page that still holds work. The route check is the cheap
            # half; the field check catches a draft on a route we do not know yet.
            $draftJs = @'
(() => {
  const val = (sel) => { const e = document.querySelector(sel); return e ? String(e.value || '').trim() : ''; };
  const parts = [];
  if (val('.albumform input[placeholder*="专辑名称"]')) parts.push('an album name');
  if (val('input[placeholder*="输入歌曲名"]')) parts.push('a song name');
  const chips = document.querySelectorAll('.ant-select-selection__choice__').length;
  if (chips) parts.push(chips + ' selected tag(s)');
  const picked = [...document.querySelectorAll('input[type=file]')].some(f => f.files && f.files.length);
  if (picked) parts.push('a chosen file');
  return { u: location.href, onUploadRoute: /songupload|uploadentry/i.test(location.href), parts: parts };
})()
'@
            $draftSeen = Invoke-CdpEvalRetry -Session $session -Expression $draftJs
            $why = @()
            if ($draftSeen.onUploadRoute) { $why += 'this tab is on an upload route (' + $draftSeen.u + ')' }
            if ($draftSeen.parts -and @($draftSeen.parts).Count) { $why += 'it already holds ' + ((@($draftSeen.parts)) -join ', ') }
            if ($why.Count) {
                throw ("refusing to navigate away: " + ($why -join '; ') + ". An unsent draft lives only in this page session, so the reload would erase it. Take the picture with cdp.ps1 -Shot (it never navigates), or pass -Force to discard the draft on purpose.")
            }
        }
        Invoke-Cdp -Session $session -Method 'Page.navigate' -Params @{ url = $Url } | Out-Null
        $navigated = $true
    }
    # Only a real navigation needs a settle delay; a look-at-the-tab call should return now.
    if ($navigated) { Start-Sleep -Milliseconds $WaitMs }
    $deadline = [DateTime]::UtcNow.AddMilliseconds($ReadyTimeoutMs)
    $started = [DateTime]::UtcNow
    while ($true) {
        $state = Invoke-CdpEvalRetry -Session $session -Expression $probeJs
        $onLogin = [bool]($state.u -like '*/login*')
        $settled = ($state.rs -eq 'complete') -and ((-not $onLogin) -or $state.qr)
        if ($settled -or [DateTime]::UtcNow -ge $deadline) { break }
        Start-Sleep -Milliseconds 500
    }
    $waited = [int]([DateTime]::UtcNow - $started).TotalMilliseconds

    # Hand the person a picture of the CODE, not of the window it happens to sit in.
    $qr = [ordered]@{ saved = $false }
    if (-not $NoQr -and $state.qr) {
        $ex = $null
        try { $ex = Invoke-CdpEvalRetry -Session $session -Expression $exportJs } catch { $ex = $null }
        $bytes = $null
        if ($ex -and $ex.dataUrl) {
            $comma = $ex.dataUrl.IndexOf(',')
            if ($comma -gt 0) {
                try { $bytes = [Convert]::FromBase64String($ex.dataUrl.Substring($comma + 1)) } catch { $bytes = $null }
            }
        }
        if ($bytes) {
            $qr.saved = $true; $qr.source = 'canvas'; $qr.px = ('{0}x{1}' -f $ex.px[0], $ex.px[1]); $qr.bytes = $bytes.Length
        } else {
            # Fallback for a QR that is an <img> rather than a canvas, or a canvas that
            # refuses toDataURL (tainted). A clipped screenshot ignores the viewport, so
            # an off-screen box still comes back whole.
            $rect = if ($ex -and $ex.rect) { $ex.rect } else { $state.qrRect }
            if ($rect -and $rect[2] -gt 0 -and $rect[3] -gt 0) {
                try {
                    $cap = Invoke-Cdp -Session $session -Method 'Page.captureScreenshot' -Params @{
                        format = 'png'; captureBeyondViewport = $true
                        clip = @{ x = ($rect[0] + $state.scrollX); y = ($rect[1] + $state.scrollY); width = $rect[2]; height = $rect[3]; scale = 1 }
                    }
                    $bytes = [Convert]::FromBase64String($cap.data)
                    $qr.saved = $true; $qr.source = 'clip'; $qr.px = ('{0}x{1}' -f $rect[2], $rect[3]); $qr.bytes = $bytes.Length
                } catch { }
            }
            if (-not $bytes -and $ex -and $ex.err) { $qr.error = $ex.err }
        }
        if ($bytes) {
            $dir = Split-Path -Parent $QrOut
            if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
            [System.IO.File]::WriteAllBytes($QrOut, $bytes)
            $qr.file = $QrOut
        }
    }
    if (-not $NoShot) { Save-CdpScreenshot -Session $session -Path $Shot | Out-Null }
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
if ($login) { $hint += 'login screen: send qr_file to the user -- it is already exported, no window resizing needed. Then re-run this command to confirm the workbench' }
if ($narrow) { $hint += ('viewport is {0}x{1}, narrower than {2}: the page will need scrolling and some controls get clipped, so relaunch with scripts/cdp/launch.ps1 (it sizes itself to the screen)' -f $state.w, $state.h, $MinWidth) }
if ($login -and -not $state.qr) { $hint += 'the login card is still empty: no near-square image or canvas >=120px yet (slow network, or the card is blocked). Do not send a picture; re-run in a few seconds' }
if ($login -and $state.qr -and -not $qr.saved) { $hint += ('the code was found ({0}, {1}px, in {2}) but could not be exported{3}: use -OsShot and read it off the window shot' -f $state.qrTag, (($state.qrPx | ForEach-Object { $_ }) -join 'x'), $state.qrWhere, $(if ($qr.error) { ' -- ' + $qr.error } else { '' })) }

$devicePath = $null
if (-not $NoDeviceFile) {
    try { $devicePath = Save-DeviceProfile -Path $DeviceFile -State $state } catch { $devicePath = $null }
}

$out = [ordered]@{
    url            = $state.u
    title          = $state.t
    navigated      = $navigated
    viewport       = ('{0}x{1}' -f $state.w, $state.h)
    dpr            = $state.dpr
    zoom           = $state.zoom
    login          = $login
    qr_rendered    = [bool]$state.qr
    qr_in_viewport = $qrInVp
    qr_rect        = $state.qrRect
    qr_tag         = $state.qrTag
    qr_where       = $state.qrWhere
    qr_px          = if ($state.qrPx) { ('{0}x{1}' -f $state.qrPx[0], $state.qrPx[1]) } else { $null }
    qr_file        = if ($qr.saved) { $qr.file } else { $null }
    qr_source      = if ($qr.saved) { $qr.source } else { $null }
    qr_skip        = $state.qrSkip
    waited_ms      = $waited
    shot           = if ($NoShot) { $null } else { $Shot }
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
