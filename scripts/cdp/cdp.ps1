<#
.SYNOPSIS
    Run page JS / navigate / screenshot over CDP, one call at a time.

.DESCRIPTION
    The read-only half of the CDP channel. Everything it prints is JSON so the next
    step can act on values instead of on screen text.

    -Eval       inline JS (keep it ASCII; put Chinese-page selectors in a .js file)
    -EvalFile   UTF-8 .js file with the expression
    -Navigate   Page.navigate then wait -WaitMs (default 3000)
    -Shot       save a PNG of the current viewport
    -NewTab     open a tab and pin its id (first call of a run; see references/cdp-channel.md)
    -TargetId   pin an existing tab by id instead
    -StateFile  where the pinned id is remembered (default: <skill>\cache\cdp\target.json)

    Every call prints the tab it attached to and its source (newtab / id / pinned /
    url). "url" means the id was lost and a URL match was used, which is exactly how
    a first-run or promo window gets picked -- the run should be restarted with -NewTab.

    The output also carries the viewport size, so a screenshot that came back as a
    cropped half-window is visible in the data and not only in the picture.

-Shot takes a PATH (a [string] parameter needs a value; a bare "-Shot" is a binding
    error, not a switch). Omit it when no picture is needed.

.EXAMPLE
    pwsh ./scripts/cdp/cdp.ps1 -NewTab -Navigate 'https://music.163.com/musician/artist/home' -WaitMs 6000 -Shot '.\cache\shots\login.png'
    pwsh ./scripts/cdp/cdp.ps1 -Eval "location.href"
    pwsh ./scripts/cdp/cdp.ps1 -EvalFile '.\scripts\cdp\extract-form.js'
    pwsh ./scripts/cdp/cdp.ps1 -Navigate 'https://music.163.com/musician/artist/home'
#>
[CmdletBinding()]
param(
    [string]$Eval,
    [string]$EvalFile,
    [string]$Navigate,
    [string]$Shot,
    [switch]$NewTab,
    [string]$TargetId = '',
    [string]$StateFile = '',
    [int]$Port = 9222,
    [string]$UrlFilter = 'music.163.com',
    [int]$WaitMs = 3000,
    [int]$TimeoutMs = 60000
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'CdpSession.ps1')

$newTabUrl = if ($Navigate) { $Navigate } else { 'about:blank' }
$session = Open-CdpSession -Port $Port -UrlFilter $UrlFilter -TimeoutMs $TimeoutMs -TargetId $TargetId -StateFile $StateFile -NewTab:$NewTab -NewTabUrl $newTabUrl
try {
    $out = [ordered]@{ url = $null; title = $null; result = $null }

    if ($Navigate -and -not $NewTab) {
        Invoke-Cdp -Session $session -Method 'Page.navigate' -Params @{ url = $Navigate } | Out-Null
    }
    if ($Navigate) { Start-Sleep -Milliseconds $WaitMs }

    if ($Eval -or $EvalFile) {
        if ($EvalFile) { $out.result = Invoke-CdpEval -Session $session -File $EvalFile -Await }
        else { $out.result = Invoke-CdpEval -Session $session -Expression $Eval -Await }
    }

    $state = Invoke-CdpEvalRetry -Session $session -Expression '({u: location.href, t: document.title, w: innerWidth, h: innerHeight})'
    $out.url = $state.u
    $out.title = $state.t
    $out.viewport = ('{0}x{1}' -f $state.w, $state.h)
    $out.target = $session.Target.id
    $out.target_source = $session.Source
    if ($session.Note) { $out.warning = $session.Note }

    if ($Shot) { Save-CdpScreenshot -Session $session -Path $Shot | Out-Null; $out.shot = $Shot }

    $out | ConvertTo-Json -Depth 30
}
catch {
    $msg = $_.Exception.Message
    # A renderer that never answers is usually not a script bug: a browser-level dialog
    # (sign-in / sync / recommendations) can hold the window. Say so instead of leaking
    # a raw WebSocket cancellation, and do not retry blindly.
    if ($msg -match '(?i)cancel|abort|timeout|timed out|disposed|operation') {
        throw ("no reply from the page within {0} ms. A browser-level dialog (sign-in / sync / recommendations) may be holding this window: take an OS-level screenshot to see what the user sees, dismiss it (or re-run profile-bootstrap + launch), then come back with -NewTab. Do not blind-retry. Original: {1}" -f $TimeoutMs, $msg)
    }
    throw
}
finally {
    Close-CdpSession $session
}
