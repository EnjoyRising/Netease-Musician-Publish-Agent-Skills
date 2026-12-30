<#
.SYNOPSIS
    Pick values in a tag select (language / genre / mood / scene) and prove it landed.

.DESCRIPTION
    One command for a field that has become the most error-prone part of this form.
    Three things it does that a hand-written click cannot:

      finds the field by ROW LABEL, not by class
        The label column and the wrapper carry build hashes (labelSection--DBG4G,
        languageStyle--uefu2) that change when the platform ships. "情绪" also has
        to match a label that reads "情绪标签", so the match is prefix-based in both
        directions. A hash rename therefore costs nothing.

      opens, picks and re-reads inside ONE page turn
        The option list is a transient layer and any click closes it -- including a
        click from the person watching. Split across two calls, the second one lands
        on a closed list and reports "option not found" on a field that was fine.
        awaitPromise keeps the list alive exactly as long as it is used.

      handles both option structures
        genre / mood / scene are a hand-drawn panel (.panel-item.able > p.able);
        language is a normal antd dropdown (visible .ant-select-dropdown li). Panel
        first, dropdown second -- never both.

    It re-reads the chips afterwards and fails loudly if a value is not there, naming
    the field and listing what the panel actually offered: a closed-set mismatch is
    the usual cause, and guessing a second time makes it worse.

    Values already present are skipped, not toggled off -- clicking a chosen chip
    removes it, which is the one mistake that looks like success.

.PARAMETER Near
    Row label as the page shows it, or a prefix of it: '情绪', '场景', '语种', '曲风'.
    Ignored when -Selector is given.

.PARAMETER Value
    One or more option labels, exactly as the panel shows them (Chinese segment).
    Omit with -Read to only report what the field currently holds.

.PARAMETER Read
    Do not click anything; return the current chips. Useful for a checkpoint before
    submitting, and for checking a field that is supposed to stay empty.

.PARAMETER Selector
    Escape hatch: target the select box directly when no row label exists.

.PARAMETER RowSelector
    The label column selector. Defaults to any element whose class contains
    labelSection, which is the shape this console uses for every field label.

.EXAMPLE
    pwsh ./scripts/cdp/pick-select.ps1 -Near '情绪' -Value '放松'
    pwsh ./scripts/cdp/pick-select.ps1 -Near '曲风' -Value '电子','流行'
    pwsh ./scripts/cdp/pick-select.ps1 -Near '场景' -Read

.NOTES
    -Value is a closed set: the platform rejects words it does not list, and a word
    that gets mapped silently ("深夜" -> "夜晚") is worse than a failure. The error
    prints the offered labels so the mapping is decided by a person, not by a guess.

    Do not run this while the browser window is in the background: a click on a
    hidden page does not open the panel, and the same call then reports an empty
    option list.

    Plain text fields (title, lyrics, description) are not this script's job --
    type.ps1 fills those.
#>
[CmdletBinding()]
param(
    [string]$Near,
    [string[]]$Value,
    [switch]$Read,
    [string]$Selector,
    [string]$RowSelector = '[class*="labelSection"]',
    [int]$Port = 9222,
    [string]$UrlFilter = 'music.163.com',
    [string]$TargetId,
    [string]$StateFile,
    [int]$TimeoutMs = 30000
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'CdpSession.ps1')

if (-not $Selector -and -not $Near) { throw 'give -Near <row label> or -Selector <css of the select box>' }
if (-not $Read -and -not $Value) { throw 'give -Value <one or more option labels>, or -Read to only report the current chips' }

$cfg = [ordered]@{
    near     = $Near
    selector = $Selector
    rowSel   = $RowSelector
    want     = @(if ($Read) { @() } else { $Value })
}
$js = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'pick-select.js'), [System.Text.Encoding]::UTF8)
$js = $js.Replace('__CFG__', ($cfg | ConvertTo-Json -Compress -Depth 5))

$session = Open-CdpSession -Port $Port -UrlFilter $UrlFilter -TimeoutMs $TimeoutMs -TargetId $TargetId -StateFile $StateFile
try {
    $out = Invoke-CdpEval -Session $session -Expression $js -Await
    if ($out -and $out.error) {
        # "no row labelled 场景" is useless on its own: the row may be called
        # 场景标签, or the page may not be the upload form at all. List what is there.
        $knownText = if ($out.known -and $out.known.Count) { ' Rows on this page: ' + ($out.known -join ' / ') } else { '' }
        throw ($out.error + $knownText)
    }
    $out | ConvertTo-Json -Compress -Depth 6

    if (-not $Read -and -not $out.ok) {
        $what = ($out.missing -join ' / ')
        $offeredText = if ($out.offered -and $out.offered.Count) { ($out.offered -join ' / ') } else { '(the panel did not open -- is the window in front?)' }
        throw ('"' + $what + '" did not land in ' + $out.field + '; it now holds: ' + (($out.after -join ' / ')) + '. Offered: ' + $offeredText + '. Pick a word from that list -- do not retype blindly.')
    }
}
finally {
    Close-CdpSession $session
}
