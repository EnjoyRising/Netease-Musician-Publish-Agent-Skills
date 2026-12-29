<#
.SYNOPSIS
    Put a local file into an <input type="file"> without touching the OS dialog.

.DESCRIPTION
    Skips the system "open file" dialog entirely: DOM.setFileInputFiles writes the path
    straight into the input, which is the only reliable way to upload from an agent.

    The one trap worth a whole script: nodeId is scoped to a CDP session, so the
    querySelector that finds the input and the setFileInputFiles that fills it MUST run
    on the same WebSocket. Split across two invocations it fails with
    "Could not find node with given id" no matter how correct the selector is. This
    script does both inside one session, which is why it exists as its own file.

    After the call the page usually shows a crop/confirm modal (the cover upload does);
    saving that modal is a separate click -- setting the file is not "uploaded".

.EXAMPLE
    pwsh ./scripts/cdp/setfile.ps1 -Selector '.albumform input[type=file]' -FilePath '.\cover.jpg'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Selector,
    [Parameter(Mandatory = $true)][string]$FilePath,
    [int]$Port = 9222,
    [string]$UrlFilter = 'music.163.com',
    [string]$TargetId = '',
    [string]$StateFile = '',
    [int]$TimeoutMs = 60000
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $FilePath)) { throw "file not found: $FilePath" }

. (Join-Path $PSScriptRoot 'CdpSession.ps1')

$full = (Resolve-Path -LiteralPath $FilePath).Path
$session = Open-CdpSession -Port $Port -UrlFilter $UrlFilter -TimeoutMs $TimeoutMs -TargetId $TargetId -StateFile $StateFile
try {
    Invoke-Cdp -Session $session -Method 'DOM.enable' | Out-Null
    Invoke-Cdp -Session $session -Method 'DOM.getDocument' -Params @{ depth = 1 } | Out-Null
    $q = Invoke-Cdp -Session $session -Method 'DOM.querySelector' -Params @{ nodeId = 1; selector = $Selector }
    if (-not $q.nodeId -or $q.nodeId -eq 0) { throw "selector not found: $Selector" }
    Invoke-Cdp -Session $session -Method 'DOM.setFileInputFiles' -Params @{ nodeId = $q.nodeId; files = @($full) } | Out-Null

    $res = [ordered]@{ ok = $true; nodeId = $q.nodeId; file = $full; target = $session.Target.id; target_source = $session.Source }
    if ($session.Note) { $res.warning = $session.Note }
    $res | ConvertTo-Json -Compress
}
finally {
    Close-CdpSession $session
}
