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

$hitsJs = @'
(() => {
  const SEL = __SEL__, TXT = __TXT__, SCOPE = __SCOPE__, IDX = __IDX__;
  const t = (s) => (s || '').replace(/\s+/g, ' ').trim();
  const root = SCOPE ? document.querySelector(SCOPE) : document;
  if (!root) return 0;
  if (SEL) return document.querySelectorAll(SEL).length;
  const leaves = [...root.querySelectorAll('*')].filter(e => e.children.length === 0 && e.offsetParent !== null);
  let f = leaves.filter(e => t(e.textContent) === TXT);
  if (!f.length) f = leaves.filter(e => t(e.textContent).includes(TXT));
  return f.length;
})()
'@
$hitsJs = $hitsJs.Replace('__SEL__', ($(if ($Selector) { "'" + ($Selector -replace "'", "\'") + "'" } else { 'null' })))
$hitsJs = $hitsJs.Replace('__TXT__', ($(if ($Text) { "'" + ($Text -replace "'", "\'") + "'" } else { 'null' })))
$hitsJs = $hitsJs.Replace('__SCOPE__', ($(if ($Scope) { "'" + ($Scope -replace "'", "\'") + "'" } else { 'null' })))
$hitsJs = $hitsJs.Replace('__IDX__', [string]$Index)

# Where did the text actually go? A field that stayed empty while the text sits one
# control over is the worst failure here: the target's own value reads fine as "no
# change", and the mistake only surfaces at submit time. So after typing, look for the
# same string in every editable element on the page.
$scanFn = @'
function (text) {
  const els = [...document.querySelectorAll('input, textarea, [contenteditable=""], [contenteditable=true]')];
  const val = (el) => (el.value !== undefined ? el.value : (el.textContent || ''));
  const hits = [];
  els.forEach((el, i) => {
    const v = val(el);
    if (!v || v.indexOf(text) < 0) return;
    hits.push({ tag: el.tagName, id: el.id || '', cls: (el.className || '').toString().slice(0, 24), len: v.length });
  });
  return { in_self: val(this).indexOf(text) >= 0, found: hits.length, where: hits.slice(0, 5) };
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
    # How many elements the selector matched. One is the normal case; more means the
    # text may have gone into the wrong one, so it is reported instead of hidden.
    $hits = 1
    try { $hv = Invoke-CdpEvalRetry -Session $session -Expression $hitsJs; if ($null -ne $hv) { $hits = [int]$hv } } catch { }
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

    # Landing check: did the text end up where it was aimed? in_self is the only thing
    # that gates success; duplicates elsewhere are reported, not treated as failure --
    # a summary bar that echoes the album name is normal, an empty target is not.
    $scan = $null
    try {
        $sr = Invoke-Cdp -Session $session -Method 'Runtime.callFunctionOn' -Params @{
            objectId = $objId; functionDeclaration = $scanFn; arguments = @(@{ value = $payload }); returnByValue = $true
        }
        $scan = $sr.result.value
    } catch { $scan = $null }
    $landed = if ($scan) { [bool]$scan.in_self } else { [bool]$ok }

    $res = [ordered]@{
        ok        = ($ok -and $landed)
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
        hits      = $hits
        in_target = $landed
        target    = $session.Target.id
        target_source = $session.Source
    }
    if ($hits -gt 1) { $res.hits_warning = ('the selector matches ' + $hits + ' elements; the text went into the first one. Narrow the selector if that was not the field you meant') }
    if ($truncated) { $res.truncated_at = $s1.maxLength }
    if ($scan) {
        $res.found = $scan.found
        if ($scan.where) { $res.found_in = $scan.where }
    }
    if ($session.Note) { $res.warning = $session.Note }
    $res | ConvertTo-Json -Compress -Depth 6

    if (-not $ok -or -not $landed) {
        $where = $null
        if ($scan -and $scan.where -and -not $scan.in_self) {
            $where = (($scan.where | ForEach-Object { ($_.tag + $(if ($_.id) { '#' + $_.id } else { '.' + $_.cls })) }) -join ', ')
        }
        $tail = if ($where) { '; the target looks unchanged but ' + $scan.found + ' other field(s) now hold it (' + $where + ')' } else { '' }
        throw ('text did not land: expected ' + $expected + ' chars, field holds ' + $s1.len + $tail + '. Read the fields before typing again -- a blind retry leaves the same text in two places.')
    }
}
finally {
    try { Invoke-Cdp -Session $session -Method 'Runtime.releaseObjectGroup' -Params @{ objectGroup = 'type' } | Out-Null } catch { }
    Close-CdpSession $session
}
