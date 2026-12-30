<#
.SYNOPSIS
    Type text into an input / textarea / contenteditable, and prove it landed.

.DESCRIPTION
    The write half of the CDP channel, and the counterpart of click.ps1: click says
    where, this says what. Filling an album name, a description or ten lines of lyrics
    used to mean hand-writing a throwaway script each time, which is how the same five
    traps got rediscovered every run. They are handled here, once:

    1. FOCUS. Text goes to whatever has focus. Without an explicit focus() the insert
       lands on <body> and the page shows nothing -- the failure looks like "the tool
       did nothing".
    2. REACT. These forms are controlled components. Assigning el.value does not move
       React state, because React compares against its own last-known value. So the
       primary path is Input.insertText, which is the browser's real editing pipeline
       and fires a genuine input event. A JS fallback exists (native value setter +
       input + change) but it is the second choice, not the first.
    3. CLEAR. insertText inserts at the caret; typing into a field that already says
       "Midnight Frequency" gives you the text twice. The default is therefore to
       select the whole content first (input.select() / a range over contenteditable)
       so the insert REPLACES it -- selection only, never a value mutation, so React
       is untouched. -NoClear appends at the end instead.
    4. ONE SHOT, NOT KEYSTROKES. Per-character key events get eaten by IME state and
       are slow; insertText puts the whole string in atomically.
    5. VERIFY. Every call re-reads the value and reports expected vs actual length plus
       head/tail. A field that silently stayed empty is the expensive failure here, so
       this script throws instead of returning happily.

    Refuses the inputs that are not text: <input type=file> belongs to setfile.ps1,
    checkbox/radio/button belong to click.ps1.

.EXAMPLE
    pwsh ./scripts/cdp/type.ps1 -Selector 'input[placeholder^="输入专辑名称"]' -Value 'Midnight Frequency'
    pwsh ./scripts/cdp/type.ps1 -Selector '.albumform textarea' -Value 'late platform, last train' -NoClear
    pwsh ./scripts/cdp/type.ps1 -Selector 'textarea' -File '.\\tracks\\song\\song.txt'

.NOTES
    ASCII-only source, by the same rule as CdpSession.ps1: the text being typed comes
    from -Value / -File at runtime, never from a literal in this file.
#>
[CmdletBinding()]
param(
    [string]$Selector,
    [string]$Text,
    [string]$Scope,
    [int]$Index = 0,
    [string]$Value,
    [string]$File,
    [switch]$NoClear,
    [switch]$NoVerify,
    [switch]$NoJsFallback,
    [int]$Port = 9222,
    [string]$UrlFilter = 'music.163.com',
    [string]$TargetId = '',
    [string]$StateFile = '',
    [int]$TimeoutMs = 60000
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'CdpSession.ps1')

# --- what to type -------------------------------------------------------------------
$payloadGiven = $PSBoundParameters.ContainsKey('Value')
if ($File) {
    if ($payloadGiven) { throw 'give either -Value or -File, not both' }
    if (-not (Test-Path -LiteralPath $File)) { throw "file not found: $File" }
    $payload = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $File).Path, [System.Text.Encoding]::UTF8)
    $payload = $payload.TrimStart([char]0xFEFF) -replace "`r`n", "`n"
} elseif ($payloadGiven) {
    $payload = $Value
} else {
    throw 'nothing to type: give -Value (string) or -File (UTF-8 .txt, e.g. lyrics)'
}
if ($null -eq $payload -or $payload.Length -eq 0) { throw 'the text is empty: nothing would change on the page' }

# --- where ----------------------------------------------------------------------------
if ($Selector -and $Text) { throw 'give either -Selector or -Text, not both' }
if (-not $Selector -and -not $Text) { throw 'nothing to type into: give -Selector (preferred) or -Text' }

$finder = @'
(() => {
  const SEL = __SEL__, TXT = __TXT__, SCOPE = __SCOPE__, IDX = __IDX__;
  const t = (s) => (s || '').replace(/\s+/g, ' ').trim();
  const root = SCOPE ? document.querySelector(SCOPE) : document;
  if (!root) return null;
  if (SEL) return document.querySelector(SEL);
  const leaves = [...root.querySelectorAll('*')].filter(e => e.children.length === 0 && e.offsetParent !== null);
  let f = leaves.filter(e => t(e.textContent) === TXT);
  if (!f.length) f = leaves.filter(e => t(e.textContent).includes(TXT));
  return f[Math.min(IDX, f.length - 1)] || null;
})()
'@
$finder = $finder.Replace('__SEL__', ($(if ($Selector) { "'" + ($Selector -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__TXT__', ($(if ($Text) { "'" + ($Text -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__SCOPE__', ($(if ($Scope) { "'" + ($Scope -replace "'", "\'") + "'" } else { 'null' })))
$finder = $finder.Replace('__IDX__', [string]$Index)

$stateFn = @'
function () {
  const v = (this.value !== undefined) ? this.value : (this.textContent || '');
  return { tag: this.tagName, type: (this.type || ''), editable: !!this.isContentEditable,
           maxLength: this.maxLength || 0, len: v.length, head: v.slice(0, 40), tail: v.slice(-40) };
}
'@

$focusFn = @'
function (clear) {
  this.scrollIntoView({ block: 'center', inline: 'center' });
  this.focus();
  const v = (this.value !== undefined) ? this.value : (this.textContent || '');
  if (clear) {
    if (typeof this.select === 'function') { this.select(); }
    else if (this.isContentEditable) {
      const r = document.createRange(); r.selectNodeContents(this);
      const s = getSelection(); s.removeAllRanges(); s.addRange(r);
    }
  } else if (typeof this.setSelectionRange === 'function' && this.value !== undefined) {
    try { this.setSelectionRange(v.length, v.length); } catch (e) {}
  }
  const a = document.activeElement;
  return { focused: !!a && (a === this || this.contains(a)), active: a ? a.tagName : '' };
}
'@

$jsSetFn = @'
function (text) {
  const proto = this.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype
              : (this.isContentEditable ? null : HTMLInputElement.prototype);
  if (proto) {
    const d = Object.getOwnPropertyDescriptor(proto, 'value');
    d.set.call(this, text);
  } else {
    this.textContent = text;
  }
  this.dispatchEvent(new Event('input', { bubbles: true }));
  this.dispatchEvent(new Event('change', { bubbles: true }));
  return true;
}
'@

$session = Open-CdpSession -Port $Port -UrlFilter $UrlFilter -TimeoutMs $TimeoutMs -TargetId $TargetId -StateFile $StateFile
try {
    # Resolve to an objectId, not to a value: every later step then acts on that exact
    # element inside this one session, so a reflow between calls cannot move the target.
    $er = Invoke-Cdp -Session $session -Method 'Runtime.evaluate' -Params @{
        expression    = $finder
        returnByValue = $false
        objectGroup   = 'type'
    }
    if ($er.exceptionDetails) { throw ('page JS threw while locating: ' + $er.exceptionDetails.text) }
    $objId = $er.result.objectId
    if (-not $objId) { throw ('target not found: ' + $(if ($Selector) { $Selector } else { $Text })) }

    $st0 = Invoke-Cdp -Session $session -Method 'Runtime.callFunctionOn' -Params @{
        objectId = $objId; functionDeclaration = $stateFn; returnByValue = $true
    }
    $s0 = $st0.result.value
    $bad = @('file', 'checkbox', 'radio', 'submit', 'button', 'reset', 'range', 'color')
    if ($bad -contains $s0.type) {
        throw ('that is <input type=' + $s0.type + '>, not a text field: use setfile.ps1 for files, click.ps1 for toggles/buttons')
    }
    if ($s0.type -eq 'hidden') { throw 'that input is hidden: it takes no typing' }

    $before = $s0.len
    $f = Invoke-Cdp -Session $session -Method 'Runtime.callFunctionOn' -Params @{
        objectId = $objId; functionDeclaration = $focusFn; arguments = @(@{ value = (-not $NoClear) }); returnByValue = $true
    }
    $focusInfo = $f.result.value
    if (-not $focusInfo.focused) { throw ('could not put the caret in it (activeElement is ' + $focusInfo.active + '): the field may be disabled or behind an overlay') }

    $mode = 'insertText'
    Invoke-Cdp -Session $session -Method 'Input.insertText' -Params @{ text = $payload } | Out-Null
    Start-Sleep -Milliseconds 120

    $verify = { param($fn)
        $r = Invoke-Cdp -Session $session -Method 'Runtime.callFunctionOn' -Params @{
            objectId = $objId; functionDeclaration = $fn; returnByValue = $true
        }
        return $r.result.value
    }
    $s1 = & $verify $stateFn

    $expected = if ($NoClear) { $before + $payload.Length } else { $payload.Length }
    $ok = ($s1.len -eq $expected) -or ($s1.len -eq $payload.Length)
    $truncated = ($s1.maxLength -gt 0 -and $s1.len -eq $s1.maxLength -and $s1.len -lt $payload.Length)

    if (-not $ok -and -not $truncated -and -not $NoJsFallback) {
        # Second path: native setter + input/change. Seen on controls that ignore
        # insertText (a custom editor wrapper), never the first choice -- the event it
        # fires is real but synthesized.
        Invoke-Cdp -Session $session -Method 'Runtime.callFunctionOn' -Params @{
            objectId = $objId; functionDeclaration = $jsSetFn; arguments = @(@{ value = $payload }); returnByValue = $true
        } | Out-Null
        Start-Sleep -Milliseconds 120
        $s2 = & $verify $stateFn
        if ($s2.len -eq $payload.Length -or ($s2.maxLength -gt 0 -and $s2.len -eq $s2.maxLength)) {
            $mode = 'js-fallback'
            $s1 = $s2
            $truncated = ($s2.maxLength -gt 0 -and $s2.len -eq $s2.maxLength -and $s2.len -lt $payload.Length)
            $ok = $true
        }
    }

    $res = [ordered]@{
        ok        = $ok
        mode      = $mode
        tag       = $s1.tag
        type      = $s1.type
        editable  = $s1.editable
        clear     = (-not $NoClear)
        before    = $before
        expected  = $expected
        actual    = $s1.len
        head      = $s1.head
        tail      = $s1.tail
        target    = $session.Target.id
        target_source = $session.Source
    }
    if ($truncated) { $res.truncated_at = $s1.maxLength }
    if ($session.Note) { $res.warning = $session.Note }
    $res | ConvertTo-Json -Compress

    if (-not $ok) {
        throw ('text did not land: expected ' + $expected + ' chars, field holds ' + $s1.len + '. Read the field before typing again -- a second blind attempt can append the same text twice.')
    }
}
finally {
    try { Invoke-Cdp -Session $session -Method 'Runtime.releaseObjectGroup' -Params @{ objectGroup = 'type' } | Out-Null } catch { }
    Close-CdpSession $session
}
