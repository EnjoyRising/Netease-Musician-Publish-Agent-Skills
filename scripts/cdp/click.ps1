<#
.SYNOPSIS
    Click something on the page with real mouse events.

.DESCRIPTION
    el.click() is a synthetic event and several controls here ignore it (the publish
    popover, antd radio cards). These helpers send Input.dispatchMouseEvent instead, so
    the page sees the same thing a person would.

    Three ways to say what to click, in order of preference:
      -Selector '.albumform input[type=file]'   CSS, first match, click its centre
      -Text 'Single' [-Scope '.ant-select-dropdown']   leaf element whose text matches
      -AtX 1076 -AtY 707                        raw viewport coordinates

    -Text matches exact text first, then "contains", so a dropdown option that carries
    a description still matches. -Index picks the n-th match when several rows share a
    label. Always re-read the control afterwards: a click that landed on an overlay
    looks exactly like a click that worked.

.EXAMPLE
    pwsh ./scripts/cdp/click.ps1 -Text 'Single' -Scope '.ant-select-dropdown'
    pwsh ./scripts/cdp/click.ps1 -AtX 1076 -AtY 707
    pwsh ./scripts/cdp/click.ps1 -Selector '.ant-checkbox-wrapper'
#>
[CmdletBinding()]
param(
    [string]$Selector,
    [string]$Text,
    [string]$Scope,
    [int]$Index = 0,
    [int]$AtX = -1,
    [int]$AtY = -1,
    [int]$Port = 9222,
    [string]$UrlFilter = 'music.163.com',
    [string]$TargetId = '',
    [string]$StateFile = '',
    [int]$TimeoutMs = 60000
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'CdpSession.ps1')

# Coordinate lookup happens in the page: one round trip, and no DPI guessing on the
# PowerShell side. A screenshot pixel and a CSS pixel only agree when the page zoom is
# 100%, so prefer selector/text over -AtX/-AtY whenever the element has an identity.
$finder = @'
(() => {
  const SEL = __SEL__, TXT = __TXT__, SCOPE = __SCOPE__, IDX = __IDX__;
  const t = (s) => (s || '').replace(/\s+/g, ' ').trim();
  const root = SCOPE ? document.querySelector(SCOPE) : document;
  if (!root) return { error: 'scope not found: ' + SCOPE };

  if (SEL) {
    const el = document.querySelector(SEL);
    if (!el) return { error: 'selector not found: ' + SEL };
    el.scrollIntoView({ block: 'center', inline: 'center' });
    const r = el.getBoundingClientRect();
    return { x: Math.round(r.left + r.width / 2), y: Math.round(r.top + r.height / 2) };
  }

  if (TXT) {
    const leaves = [...root.querySelectorAll('*')].filter(e => e.children.length === 0 && e.offsetParent !== null);
    let hits = leaves.filter(e => t(e.textContent) === TXT);
    if (!hits.length) hits = leaves.filter(e => t(e.textContent).includes(TXT));
    if (!hits.length) return { error: 'text not found: ' + TXT };
    const el = hits[Math.min(IDX, hits.length - 1)];
    el.scrollIntoView({ block: 'center', inline: 'center' });
    const r = el.getBoundingClientRect();
    return { x: Math.round(r.left + r.width / 2), y: Math.round(r.top + r.height / 2), hits: hits.length };
  }

  if (IDX >= 0 && !SEL && !TXT) return { error: 'give -Selector, -Text or -AtX/-AtY' };
  return { error: 'nothing to click' };
})()
'@

function JsBool($v) { if ($v) { 'true' } else { 'false' } }
$finder = $finder.Replace('__SEL__', ($(if ($Selector) { "'" + ($Selector -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__TXT__', ($(if ($Text) { "'" + ($Text -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__SCOPE__', ($(if ($Scope) { "'" + ($Scope -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__IDX__', [string]$Index)

$session = Open-CdpSession -Port $Port -UrlFilter $UrlFilter -TimeoutMs $TimeoutMs -TargetId $TargetId -StateFile $StateFile
try {
    if ($AtX -ge 0 -and $AtY -ge 0) {
        $pos = [pscustomobject]@{ x = $AtX; y = $AtY }
    } else {
        $pos = Invoke-CdpEval -Session $session -Expression $finder
        if ($pos.error) { throw $pos.error }
    }

    # move -> press -> release: the move matters because antd tooltips/popovers use
    # hover state, and a bare press on an element that never received a move can land
    # on the previous overlay.
    Invoke-Cdp -Session $session -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $pos.x; y = $pos.y; button = 'none' } | Out-Null
    Invoke-Cdp -Session $session -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mousePressed'; x = $pos.x; y = $pos.y; button = 'left'; clickCount = 1 } | Out-Null
    Invoke-Cdp -Session $session -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseReleased'; x = $pos.x; y = $pos.y; button = 'left'; clickCount = 1 } | Out-Null

    $res = [ordered]@{ clicked = $true; x = $pos.x; y = $pos.y; hits = $pos.hits; target = $session.Target.id; target_source = $session.Source }
    if ($session.Note) { $res.warning = $session.Note }
    $res | ConvertTo-Json -Compress
}
finally {
    Close-CdpSession $session
}
