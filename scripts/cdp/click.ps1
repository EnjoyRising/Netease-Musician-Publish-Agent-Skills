<#
.SYNOPSIS
    Click something on the page with real mouse events.

.DESCRIPTION
    el.click() is a synthetic event and several controls here ignore it (the publish
    popover, antd radio cards). These helpers send Input.dispatchMouseEvent instead, so
    the page sees the same thing a person would.

    Coordinates are resolved in the page, in the same CDP session that dispatches the
    click, so "where" and "when" can never drift apart: window resize, page scroll and
    zoom happen between calls, not inside one.

    Three ways to say what to click, in order of preference:

      -Selector '.albumform input[type=file]'      CSS, first match, click its centre
      -Text 'Single' [-Scope '.ant-select-dropdown']   leaf element whose text matches
      -Anchor '.ant-modal' -Fx 0.62 -Fy 0.84       a point inside an element, as a
                                                   FRACTION of that element's box

    Why the fraction form exists: a control with no stable identity (a crop modal's
    save button, a canvas, an icon) still sits inside something that has one. Storing
    a fraction of the anchor's box survives every window size and every screen DPI,
    while a stored pixel pair survives only the one window it was measured in. Anchor
    the SMALLEST element that does not itself move with the viewport -- the modal, the
    crop canvas, the row -- never the window.

    Raw viewport coordinates (-AtX/-AtY) are still possible but must be opted into
    with -AllowViewport, because they are only valid for the viewport they were read
    in. Use them for "click empty space to close a dropdown" and nothing else.

    -Text matches exact text first, then "contains", so a dropdown option that carries
    a description still matches. -Index picks the n-th match when several rows share a
    label. Always re-read the control afterwards: a click that landed on an overlay
    looks exactly like a click that worked.

.EXAMPLE
    pwsh ./scripts/cdp/click.ps1 -Text 'Single' -Scope '.ant-select-dropdown'
    pwsh ./scripts/cdp/click.ps1 -Selector '.ant-checkbox-wrapper'
    pwsh ./scripts/cdp/click.ps1 -Anchor '.ant-modal' -Fx 0.62 -Fy 0.84
    pwsh ./scripts/cdp/click.ps1 -AtX 1250 -AtY 200 -AllowViewport   # close a popup

.NOTES
    Output carries mode / point / anchor_rect / viewport so a later failure can be
    replayed from the log instead of from memory.
#>
[CmdletBinding()]
param(
    [string]$Selector,
    [string]$Text,
    [string]$Scope,
    [int]$Index = 0,
    [string]$Anchor,
    [double]$Fx = -1,
    [double]$Fy = -1,
    [int]$AtX = -1,
    [int]$AtY = -1,
    [switch]$AllowViewport,
    [int]$Port = 9222,
    [string]$UrlFilter = 'music.163.com',
    [string]$TargetId = '',
    [string]$StateFile = '',
    [int]$TimeoutMs = 60000
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'CdpSession.ps1')

# --- guardrails: one way of saying "where", and never a stored pixel pair -----------
$hasXY = ($AtX -ge 0 -and $AtY -ge 0)
$hasFrac = ($Fx -ge 0 -or $Fy -ge 0)
if ($Anchor -and ($Selector -or $Text)) {
    throw '-Anchor is for elements WITHOUT an identity: do not combine it with -Selector/-Text'
}
if ($Anchor -and -not $hasFrac) {
    throw '-Anchor needs -Fx and -Fy (0..1 fractions of the anchor box), e.g. -Anchor ''.ant-modal'' -Fx 0.62 -Fy 0.84'
}
if ($hasFrac -and -not $Anchor) {
    throw '-Fx/-Fy are fractions of an -Anchor; without an anchor they mean nothing'
}
if ($hasXY -and ($Selector -or $Text -or $Anchor)) {
    throw 'give either a target (-Selector/-Text/-Anchor) or -AtX/-AtY, not both'
}
if ($hasXY -and -not $AllowViewport) {
    throw ('-AtX/-AtY are viewport coordinates: valid only for the window they were read in. ' +
        'Click by -Selector/-Text when the element has an identity, or -Anchor + -Fx/-Fy when it does not. ' +
        'Pass -AllowViewport only for "click empty space" style targets.')
}
if ($hasXY -and ($AtX -lt 0 -or $AtY -lt 0)) { throw '-AtX/-AtY must both be given' }
if (-not $Selector -and -not $Text -and -not $Anchor -and -not $hasXY) {
    throw 'nothing to click: give -Selector, -Text, -Anchor -Fx -Fy, or -AtX/-AtY -AllowViewport'
}

$finder = @'
(() => {
  const SEL = __SEL__, TXT = __TXT__, SCOPE = __SCOPE__, IDX = __IDX__;
  const ANC = __ANC__, FX = __FX__, FY = __FY__;
  const t = (s) => (s || '').replace(/\s+/g, ' ').trim();
  const vp = () => ({ w: innerWidth, h: innerHeight, dpr: devicePixelRatio, zoom: Math.round((outerWidth / innerWidth) * 100) / 100 });
  const root = SCOPE ? document.querySelector(SCOPE) : document;

  if (SEL || TXT) {
    if (!root) return { error: 'scope not found: ' + SCOPE };
    let el = null, hits = null;
    if (SEL) {
      el = document.querySelector(SEL);
      if (!el) return { error: 'selector not found: ' + SEL };
    } else {
      const leaves = [...root.querySelectorAll('*')].filter(e => e.children.length === 0 && e.offsetParent !== null);
      let found = leaves.filter(e => t(e.textContent) === TXT);
      if (!found.length) found = leaves.filter(e => t(e.textContent).includes(TXT));
      if (!found.length) return { error: 'text not found: ' + TXT };
      el = found[Math.min(IDX, found.length - 1)];
      hits = found.length;
    }
    el.scrollIntoView({ block: 'center', inline: 'center' });
    const r = el.getBoundingClientRect();
    return { mode: SEL ? 'selector' : 'text', x: Math.round(r.left + r.width / 2), y: Math.round(r.top + r.height / 2),
             hits: hits, rect: [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)], vp: vp() };
  }

  if (ANC) {
    const a = document.querySelector(ANC);
    if (!a) return { error: 'anchor not found: ' + ANC };
    const r = a.getBoundingClientRect();
    if (r.width < 4 || r.height < 4) return { error: 'anchor has no box (hidden or not laid out): ' + ANC };
    return { mode: 'anchor', anchor: ANC, point: [FX, FY],
             x: Math.round(r.left + r.width * FX), y: Math.round(r.top + r.height * FY),
             rect: [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)], vp: vp() };
  }

  return { error: 'nothing to click' };
})()
'@

$finder = $finder.Replace('__SEL__', ($(if ($Selector) { "'" + ($Selector -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__TXT__', ($(if ($Text) { "'" + ($Text -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__SCOPE__', ($(if ($Scope) { "'" + ($Scope -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__IDX__', [string]$Index)
$finder = $finder.Replace('__ANC__', ($(if ($Anchor) { "'" + ($Anchor -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__FX__', ($(if ($hasFrac) { [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0}', $Fx) } else { '0.5' })))
$finder = $finder.Replace('__FY__', ($(if ($hasFrac) { [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0}', $Fy) } else { '0.5' })))

$session = Open-CdpSession -Port $Port -UrlFilter $UrlFilter -TimeoutMs $TimeoutMs -TargetId $TargetId -StateFile $StateFile
try {
    if ($hasXY) {
        $pos = [pscustomobject]@{ x = $AtX; y = $AtY; mode = 'viewport' }
    } else {
        # one round trip: read the box and click it before anything can reflow
        $pos = Invoke-CdpEval -Session $session -Expression $finder
        if (-not $pos -or $pos.error) { throw $(if ($pos) { $pos.error } else { 'coordinate lookup returned nothing' }) }
    }

    # move -> press -> release: the move matters because antd tooltips/popovers use
    # hover state, and a bare press on an element that never received a move can land
    # on the previous overlay.
    Invoke-Cdp -Session $session -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $pos.x; y = $pos.y; button = 'none' } | Out-Null
    Invoke-Cdp -Session $session -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mousePressed'; x = $pos.x; y = $pos.y; button = 'left'; clickCount = 1 } | Out-Null
    Invoke-Cdp -Session $session -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseReleased'; x = $pos.x; y = $pos.y; button = 'left'; clickCount = 1 } | Out-Null

    $res = [ordered]@{ clicked = $true; mode = $pos.mode; x = $pos.x; y = $pos.y }
    if ($null -ne $pos.hits) { $res.hits = $pos.hits }
    if ($pos.anchor) { $res.anchor = $pos.anchor; $res.point = $pos.point }
    if ($pos.rect) { $res.rect = $pos.rect }
    if ($pos.vp) { $res.viewport = ('{0}x{1}' -f $pos.vp.w, $pos.vp.h); $res.dpr = $pos.vp.dpr; $res.zoom = $pos.vp.zoom }
    $res.target = $session.Target.id
    $res.target_source = $session.Source
    if ($session.Note) { $res.warning = $session.Note }
    $res | ConvertTo-Json -Compress
}
finally {
    Close-CdpSession $session
}
