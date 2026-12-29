<#
.SYNOPSIS
    Write a form-dump.json from the live upload page (checkpoint before "next step").

.DESCRIPTION
    The checkpoint contract in references/upload-playbook.md section 8 asks for a dump of
    what the form actually holds. Asking a human (or an agent) to transcribe a page read
    back into JSON defeats that: the transcription is the thing most likely to be wrong,
    and diff-form.ps1 then compares two guesses. So the dump is produced by the page
    itself: scripts/cdp/extract-form.js runs through CDP and returns the exact shape
    diff-form.ps1 compares against.

    Requirements: the browser must already be running with --remote-debugging-port (see
    references/cdp-channel.md) and the upload page must be the active tab.

    What it refuses to do: invent values. A field the page does not show is left out, and
    the console NOTES say which ones were not verifiable, so "absent" never becomes "OK".

.EXAMPLE
    pwsh ./scripts/dump-form.ps1 -Out '.ncm\form-dump.json'
    pwsh ./scripts/dump-form.ps1 -Out '.ncm\form-dump.json' -Shot '.\shots\form.png'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Shot,
    [int]$Port = 9222,
    [string]$UrlFilter = 'music.163.com',
    [string]$TargetId = '',
    [string]$StateFile = '',
    [int]$TimeoutMs = 60000
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'cdp\CdpSession.ps1')

$extractor = Join-Path $PSScriptRoot 'cdp\extract-form.js'
if (-not (Test-Path -LiteralPath $extractor)) { throw "missing extractor: $extractor" }

$session = Open-CdpSession -Port $Port -UrlFilter $UrlFilter -TimeoutMs $TimeoutMs -TargetId $TargetId -StateFile $StateFile
try {
    $dump = Invoke-CdpEval -Session $session -File $extractor
    if ($Shot) { Save-CdpScreenshot -Session $session -Path $Shot | Out-Null }
}
finally {
    Close-CdpSession $session
}

if (-not $dump) { throw 'page returned no dump: is the upload page open?' }

$dir = Split-Path -Parent $Out
if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
$json = $dump | ConvertTo-Json -Depth 12
[System.IO.File]::WriteAllText((Join-Path (Resolve-Path -LiteralPath $dir).Path (Split-Path -Leaf $Out)), $json, (New-Object System.Text.UTF8Encoding($false)))

$notes = New-Object System.Collections.Generic.List[string]
if (-not $dump.container.name) {
    $notes.Add('album container: not readable -- open the album picker / create the container, or its fields are skipped by diff-form')
}
if (-not $dump.container.description_filled) {
    $notes.Add('album description: empty -- the form requires 10-2000 chars')
}
if (-not $dump.tracks[0].cover_saved) {
    $notes.Add('cover: no preview found in the album block -- verify visually before the next step (a crop modal that was never saved looks exactly like this)')
}
if (-not $dump.notes) {
    $notes.Add('post note: absent or empty -- re-type it every batch, an empty note blocks the next step')
}
if (-not $dump.fields.ai_work -and $dump.fields.ai_work -ne $false) {
    $notes.Add('AI labelling: radio not found -- the block only renders after the page is touched once (see ui-automation-notes.md 3.1)')
}

Write-Output ("WROTE    {0}" -f $Out)
Write-Output ("TAB      {0} ({1})" -f $session.Target.id, $session.Source)
if ($session.Note) { Write-Output ("WARN     {0}" -f $session.Note) }
Write-Output ("PAGE     {0}" -f $dump._page)
Write-Output ("CONTAINER {0} / {1} / {2} / desc={3}" -f $dump.container.type, $dump.container.name, $dump.container.release_date, $dump.container.description_filled)
Write-Output ("TRACK    {0} lines={1} mood={2} scene={3}" -f $dump.tracks[0].title, $dump.tracks[0].lyric_lines, (@($dump.tracks[0].mood) -join ','), (@($dump.tracks[0].scene) -join ','))
foreach ($n in $notes) { Write-Output ("NOTE     {0}" -f $n) }
