<#
.SYNOPSIS
    Minimal Chrome DevTools Protocol session helper (ASCII only).

.DESCRIPTION
    Shared plumbing for the cdp/ scripts: find a page target, open one WebSocket,
    send JSON-RPC commands, read replies. Dot-source this file, then use:

      $s = Open-CdpSession -Port 9222 -NewTab    # own the tab, do not guess one
      $v = Invoke-Cdp -Session $s -Method 'Runtime.evaluate' -Params @{ expression = '1+1'; returnByValue = $true }
      Close-CdpSession $s

    Target selection, in order: -ReuseBlank (take over the browser's first empty
    screen), -NewTab (open one and pin its id), -TargetId (pin an existing one), the
    id pinned by the last call (cache\\cdp\\target.json), and only then a -UrlFilter
    match.

    -ReuseBlank exists because the browser is always launched with about:blank as its
    first page (see references/cdp-channel.md section 2.1): that page is a placeholder
    that keeps the first-run / sign-in promo off the work page. Navigating it into the
    real URL means one tab per run instead of two, while still pinning by id. A browser window that is not a normal tab -- the Edge
    first-run "sign in to Microsoft" flow, a promo window, an extension page -- is
    also a page target, so the URL match can attach to it and every later command
    then talks to the wrong window. Pinning by id is what makes that impossible.

    Discipline that keeps this small: one command in flight at a time, replies matched
    by id, every call bounded by one timeout. No event subscription, no streaming.

    ASCII-only on purpose (see references/ui-automation-notes.md section 7): a Chinese
    literal inside a .ps1 turns into '?' on some hosts and breaks regex/paths. Page-side
    text lives in .js files (UTF-8), never in here.
#>

function Get-CdpPageTarget {
    param(
        [int]$Port = 9222,
        [string]$UrlFilter = '',
        [int]$TimeoutSec = 10
    )
    $ProgressPreference = 'SilentlyContinue'
    $list = (Invoke-WebRequest -Uri ("http://127.0.0.1:{0}/json/list" -f $Port) -UseBasicParsing -TimeoutSec $TimeoutSec).Content | ConvertFrom-Json
    $pages = @($list | Where-Object { $_.type -eq 'page' })
    if ($UrlFilter) {
        $hit = $pages | Where-Object { $_.url -like "*$UrlFilter*" } | Select-Object -First 1
        if ($hit) { return $hit }
    }
    $first = $pages | Select-Object -First 1
    if (-not $first) { throw ("no page target on port {0}: is the browser started with --remote-debugging-port?" -f $Port) }
    return $first
}

function Get-CdpVersion {
    param([int]$Port = 9222, [int]$TimeoutSec = 10)
    $ProgressPreference = 'SilentlyContinue'
    return ((Invoke-WebRequest -Uri ("http://127.0.0.1:{0}/json/version" -f $Port) -UseBasicParsing -TimeoutSec $TimeoutSec).Content | ConvertFrom-Json)
}

function Get-CdpTargets {
    param([int]$Port = 9222, [int]$TimeoutSec = 10)
    $ProgressPreference = 'SilentlyContinue'
    return @(((Invoke-WebRequest -Uri ("http://127.0.0.1:{0}/json/list" -f $Port) -UseBasicParsing -TimeoutSec $TimeoutSec).Content | ConvertFrom-Json))
}

function New-CdpTab {
    <#
        Open a tab we own. /json/new is a PUT on the HTTP endpoint and needs no
        WebSocket, which is why the tab exists before any session is opened.
    #>
    param([int]$Port = 9222, [string]$Url = 'about:blank', [int]$TimeoutSec = 15)
    $ProgressPreference = 'SilentlyContinue'
    $uri = "http://127.0.0.1:{0}/json/new?{1}" -f $Port, [uri]::EscapeDataString($Url)
    $resp = Invoke-WebRequest -Uri $uri -Method Put -UseBasicParsing -TimeoutSec $TimeoutSec
    $t = $resp.Content | ConvertFrom-Json
    if (-not $t.id) { throw ('could not open a tab: ' + $resp.Content) }
    Start-Sleep -Milliseconds 500
    return $t
}

function Get-CdpStatePath {
    <#
        cache\\cdp\\target.json next to the skill, so every script invocation in the
        same run reattaches to the same tab without being told again.
    #>
    param([string]$StateFile)
    if ($StateFile) { return $StateFile }
    $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    return (Join-Path $root 'cache\cdp\target.json')
}

function Save-CdpTargetState {
    param([string]$StateFile, $Target, [string]$Source, [int]$Port = 9222)
    $path = Get-CdpStatePath -StateFile $StateFile
    $dir = Split-Path -Parent $path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $o = [pscustomobject]@{
        id     = $Target.id
        url    = $Target.url
        port   = $Port
        source = $Source
        pinned = $true
        at     = (Get-Date).ToString('s')
    }
    [System.IO.File]::WriteAllText($path, ($o | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($false)))
    return $path
}

function Read-CdpTargetState {
    param([string]$StateFile)
    $path = Get-CdpStatePath -StateFile $StateFile
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { return ([System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json) }
    catch { return $null }
}

function Find-CdpBlankTarget {
    <#
        The browser's own first empty page. Only about:blank counts: the new-tab page
        (edge://newtab, chrome://newtab) is where the sign-in / sync promo lives, so
        taking it over would put the promo back on the work page.
    #>
    param([int]$Port = 9222)
    return (Get-CdpTargets -Port $Port | Where-Object { $_.type -eq 'page' -and $_.url -like 'about:blank*' } | Select-Object -First 1)
}

function Open-CdpSession {
    param(
        [int]$Port = 9222,
        [string]$UrlFilter = '',
        [int]$TimeoutMs = 120000,
        [string]$TargetId = '',
        [string]$StateFile = '',
        [switch]$NewTab,
        [switch]$ReuseBlank,
        [string]$NewTabUrl = 'about:blank'
    )
    $target = $null
    $source = ''
    $note = ''

    if ($ReuseBlank -and $NewTab) {
        throw '-ReuseBlank and -NewTab are mutually exclusive: reuse the first empty page, or open a fresh tab'
    }

    if ($ReuseBlank) {
        $target = Find-CdpBlankTarget -Port $Port
        if ($target) {
            $source = 'reuseblank'
            $null = Save-CdpTargetState -StateFile $StateFile -Target $target -Source $source -Port $Port
        } else {
            # No placeholder page to take over. Before opening a fresh tab, keep the tab
            # this run already owns: opening one would silently change the pinned id, and
            # a half-filled form left in the old tab is the most expensive thing to lose
            # (an upload draft only exists in its page session). "Reuse blank" means
            # "do not add a tab", not "always start a new one when the old one is dirty".
            $rec = Read-CdpTargetState -StateFile $StateFile
            if ($rec -and $rec.pinned -and [int]$rec.port -eq $Port) {
                $alive = Get-CdpTargets -Port $Port | Where-Object { $_.id -eq $rec.id } | Select-Object -First 1
                if ($alive) {
                    $target = $alive
                    $source = 'pinned'
                    $note = 'no about:blank page to reuse: kept the already pinned tab instead of opening a new one'
                    $null = Save-CdpTargetState -StateFile $StateFile -Target $target -Source $source -Port $Port
                }
            }
            if (-not $target) {
                $note = 'no about:blank page to reuse (closed, or already navigated): opened a fresh tab instead'
                $NewTab = $true
            }
        }
    }

    if ($NewTab) {
        $target = New-CdpTab -Port $Port -Url $NewTabUrl
        $source = 'newtab'
        $null = Save-CdpTargetState -StateFile $StateFile -Target $target -Source $source -Port $Port
    }

    if (-not $target -and $TargetId) {
        $target = Get-CdpTargets -Port $Port | Where-Object { $_.id -eq $TargetId } | Select-Object -First 1
        if (-not $target) { throw ("target {0} is gone (tab closed, or the browser restarted): relaunch with -NewTab" -f $TargetId) }
        $source = 'id'
        $null = Save-CdpTargetState -StateFile $StateFile -Target $target -Source $source -Port $Port
    }

    if (-not $target) {
        $rec = Read-CdpTargetState -StateFile $StateFile
        if ($rec -and $rec.pinned -and [int]$rec.port -eq $Port) {
            $target = Get-CdpTargets -Port $Port | Where-Object { $_.id -eq $rec.id } | Select-Object -First 1
            if ($target) { $source = 'pinned' }
            else { $note = 'the pinned tab is gone (closed, or the browser restarted): fell back to a URL match. Run cdp.ps1 -NewTab to pin a fresh tab' }
        }
    }

    if (-not $target) {
        $pages = @(Get-CdpTargets -Port $Port | Where-Object { $_.type -eq 'page' })
        if ($UrlFilter) { $target = $pages | Where-Object { $_.url -like "*$UrlFilter*" } | Select-Object -First 1 }
        if (-not $target) { $target = $pages | Select-Object -First 1 }
        if (-not $target) { throw ("no page target on port {0}: start the browser with --remote-debugging-port, then use -NewTab" -f $Port) }
        $source = 'url'
        if (-not $note) { $note = 'attached by URL match, not by id: a first-run or promo window matches the same filter. Use -NewTab so the tab is pinned' }
    }

    $ws = New-Object System.Net.WebSockets.ClientWebSocket
    $cts = New-Object System.Threading.CancellationTokenSource
    $cts.CancelAfter($TimeoutMs)
    $ws.ConnectAsync([Uri]$target.webSocketDebuggerUrl, $cts.Token).Wait()
    return [pscustomobject]@{
        Socket  = $ws
        Cts     = $cts
        Id      = 0
        Target  = $target
        Timeout = $TimeoutMs
        Source  = $source
        Note    = $note
    }
}

function Send-CdpRaw {
    param($Session, $Payload)
    $bytes = [System.Text.Encoding]::UTF8.GetBytes(($Payload | ConvertTo-Json -Depth 30 -Compress))
    $seg = New-Object System.ArraySegment[byte] -ArgumentList @(, $bytes)
    $Session.Socket.SendAsync($seg, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $Session.Cts.Token).Wait()
}

function Receive-CdpRaw {
    param($Session)
    $buf = New-Object byte[] 8388608
    $seg = New-Object System.ArraySegment[byte] -ArgumentList @(, $buf)
    $sb = New-Object System.Text.StringBuilder
    while ($true) {
        $r = $Session.Socket.ReceiveAsync($seg, $Session.Cts.Token).Result
        [void]$sb.Append([System.Text.Encoding]::UTF8.GetString($buf, 0, $r.Count))
        if ($r.EndOfMessage) { break }
    }
    return ($sb.ToString() | ConvertFrom-Json)
}

function Invoke-Cdp {
    <#
        One command, one reply. Throws on a CDP-level error so a bad selector cannot
        quietly look like an empty result.
    #>
    param(
        $Session,
        [Parameter(Mandatory = $true)][string]$Method,
        $Params = $null,
        [int]$SleepMs = 0
    )
    $Session.Id++
    $id = $Session.Id
    $payload = @{ id = $id; method = $Method }
    if ($Params) { $payload.params = $Params }
    Send-CdpRaw -Session $Session -Payload $payload
    while ($true) {
        $msg = Receive-CdpRaw -Session $Session
        if ($null -ne $msg.id -and [int]$msg.id -eq $id) {
            if ($msg.error) {
                throw ("CDP {0} failed: {1}" -f $Method, ($msg.error | ConvertTo-Json -Compress))
            }
            if ($SleepMs -gt 0) { Start-Sleep -Milliseconds $SleepMs }
            return $msg.result
        }
    }
}

function Invoke-CdpEval {
    <#
        Evaluate JS in the page and return the value. -File reads a UTF-8 .js file so
        page-side strings (Chinese labels, selectors) never enter a .ps1.
    #>
    param(
        $Session,
        [string]$Expression,
        [string]$File,
        [switch]$Await
    )
    if ($File) {
        $Expression = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $File).Path, [System.Text.Encoding]::UTF8)
    }
    $params = @{
        expression           = $Expression
        returnByValue        = $true
        allowUnsafeEvalBlockedByCSP = $true
    }
    if ($Await) { $params.awaitPromise = $true }
    $res = Invoke-Cdp -Session $Session -Method 'Runtime.evaluate' -Params $params
    if ($res.exceptionDetails) {
        throw ("page JS threw: " + ($res.exceptionDetails.text))
    }
    return $res.result.value
}

function Save-CdpScreenshot {
    param($Session, [Parameter(Mandatory = $true)][string]$Path)
    $res = Invoke-Cdp -Session $Session -Method 'Page.captureScreenshot' -Params @{ format = 'png' }
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [System.IO.File]::WriteAllBytes($Path, [Convert]::FromBase64String($res.data))
    return $Path
}

function Invoke-CdpEvalRetry {
    <#
        Evaluate, but survive the one failure that is not a bug: a redirect.

        While a page is navigating, the renderer tears down the execution context and
        Runtime.evaluate answers "Inspected target navigated or closed" / "Cannot find
        context". The tab is fine, the expression is fine, the moment is wrong. Treating
        that as a hard error sends the caller off to re-open tabs and re-pin ids for no
        reason -- so retry a few times, briefly, and only then give up.

        Genuine errors (a bad selector, a JS exception) are NOT retried: they are thrown
        on the first attempt so a real bug stays visible.
    #>
    param(
        $Session,
        [string]$Expression,
        [string]$File,
        [switch]$Await,
        [int]$Attempts = 4,
        [int]$DelayMs = 400
    )
    $transient = '(?i)Inspected target navigated or closed|Cannot find context|Execution context was destroyed|Target closed'
    for ($i = 1; $i -le $Attempts; $i++) {
        try {
            return (Invoke-CdpEval -Session $Session -Expression $Expression -File $File -Await:$Await)
        }
        catch {
            $msg = $_.Exception.Message
            if ($msg -notmatch $transient -or $i -eq $Attempts) { throw }
            Start-Sleep -Milliseconds $DelayMs
        }
    }
}

function Close-CdpSession {
    param($Session)
    try {
        $Session.Socket.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, 'done', [Threading.CancellationToken]::None).Wait()
    } catch {
        # A dead socket is already closed -- nothing to undo.
    }
}
