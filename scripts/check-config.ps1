<#
.SYNOPSIS
    Validate a release.config.json before any upload work starts.

.DESCRIPTION
    release.config.json is the single source of truth for a release: what artist,
    which container, which fields, which tracks. This script refuses to let the
    rest of the pipeline run on a config that is incomplete, contradictory or still
    full of placeholders, so a typo cannot silently turn into a rejected upload.

    Checks:
      required keys        artist / account / defaults / release / tracks / notes
      placeholder values   <THIS> templates, TODO/TBD/FIXME, XXX, ??, zhan-wei, and
                           note-to-self wording such as dai-que-ren / dai-ding are
                           all errors, so "confirm later" cannot pass as a value
      enum values          release.unit, release.schedule
      platform wording     language / genre / license / per-track mood+scene
                           checked against assets/platform-enums.json; a known
                           alias of a platform word (see the "aliases" block in
                           that file) is an error, not a suggestion
      lyric line count     defaults.expected_lyric_lines vs the real txt line count
      consistency          unit vs track count, ai_work vs ai_tool, batch_size
      duplicates           duplicate track titles

    AI labelling is the user's call, and both answers must pass:
      ai_work false        ai_tool must be empty; an account that has not accepted
                           the AI agreement is fine, the flow simply continues
      ai_work true         ai_tool is required; the account must have accepted the
                           AI agreement or the contract page will stop the upload

    Exit codes:
      0  usable (warnings allowed)
      2  not usable: missing key, bad type, bad enum, placeholder left, contradiction
      3  usable but warnings were raised, and -FailOnWarn was passed (CI / pipeline gate)

.PARAMETER Config
    Path to release.config.json.

.PARAMETER Enums
    Path to platform-enums.json. Default: assets/platform-enums.json next to this
    script. Pass -Enums '' to skip the platform-wording checks.

.PARAMETER Json
    Emit one JSON object instead of text.

.PARAMETER FailOnWarn
    Treat warnings as a gate failure (exit 3). Interactive runs keep exiting 0 so a
    warning the agent has already decided on does not block the upload; CI runs pass
    this switch so a new warning cannot slip in unnoticed.

.EXAMPLE
    pwsh ./scripts/check-config.ps1 -Config 'D:\music\my-ep\release.config.json'

.EXAMPLE
    pwsh ./scripts/check-config.ps1 -Config '.ncm\release.config.json' -FailOnWarn
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Config,
    [string]$Enums,
    [switch]$Json,
    [switch]$FailOnWarn
)

$ErrorActionPreference = 'Stop'

$rows = New-Object System.Collections.Generic.List[object]
function Add-Row([string]$name, [string]$state, [string]$detail) {
    $rows.Add([pscustomobject]@{ name = $name; state = $state; detail = $detail })
}
function Test-Text([object]$v) {
    return ($null -ne $v -and ([string]$v).Trim().Length -gt 0)
}
# Placeholders come in three shapes, and only the first one is obvious:
#   1. <ANGLE-BRACKET> templates from the samples
#   2. note-to-self wording people type while waiting for the account or the
#      platform: dai-deng-lu-que-ren / dai-ding / TODO / TBD / FIXME
#   3. dummy text: XXX, ??, zhan-wei
# Anything matching is an error, so "I will confirm later" cannot pass as a value.
function Test-Placeholder([string]$v) {
    if (-not $v) { return $false }
    $s = $v.Trim()
    if ($s -match '^<[^<>]+>$') { return $true }
    if ($s -match '^(?i)(todo|tbd|fixme|xxx+|placeholder)(\b|$|:)') { return $true }
    if ($s -match '^[\?\uFF1F]+$') { return $true }
    if ($s -match '\u5360\u4F4D') { return $true }
    # dai + a "not settled yet" verb: dai-que-ren, dai-ding, dai-bu-chong, dai-deng-lu, dai-he-dui
    if ($s -match '^\u5F85(\u786E\u8BA4|\u786E\u5B9A|\u5B9A|\u8865\u5145|\u8865|\u767B\u5F55|\u6838\u5B9E|\u6838\u5BF9|\u586B|\u4E0A\u4F20|\u63D0\u4F9B|\u786E)') { return $true }
    if ($s -match '\u5F85\u786E\u8BA4$|\u5F85\u5B9A$|\u5F85\u8865$') { return $true }
    return $false
}

# A closed set is closed no matter which file the value came from: an alias is
# fine, an invented word is not. Both the fill.<k>.value path and the older
# defaults.<k> literal go through this -- otherwise defaults.<k> was the one
# honest-looking place where a word the widget cannot show slipped past.
function Test-EnumAllowed([object]$field, [string]$value) {
    foreach ($v in @($field.values)) { if ($v -eq $value) { return $true } }
    $ali = $field.aliases
    if ($ali) {
        foreach ($a in @($ali.PSObject.Properties)) {
            if ($a.Name -eq $value -or [string]$a.Value -eq $value) { return $true }
        }
    }
    return $false
}

# --- platform wording table -------------------------------------------------
$enumsPath = $Enums
if (-not $PSBoundParameters.ContainsKey('Enums')) {
    $enumsPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\platform-enums.json'
}
$enumTable = $null
if ($enumsPath -and (Test-Path -LiteralPath $enumsPath)) {
    try {
        $enumTable = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $enumsPath).Path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    } catch {
        Add-Row 'platform_enums' 'WARN' ("cannot parse {0}: wording checks skipped" -f $enumsPath)
    }
} elseif ($enumsPath) {
    Add-Row 'platform_enums' 'WARN' ("not found: {0} -- wording checks skipped" -f $enumsPath)
} else {
    Add-Row 'platform_enums' 'INFO' 'disabled by -Enums ""'
}

function Test-EnumValue([string]$field, [string]$value, [string]$rowName, [switch]$SkipOk, $ValuesOverride) {
    if (-not $enumTable) { return }
    $f = $enumTable.fields.$field
    if (-not $f) { return }
    $vals = @($f.values | ForEach-Object { [string]$_ })
    if ($ValuesOverride) { $vals = @($ValuesOverride | ForEach-Object { [string]$_ }) }
    if ($vals.Count -eq 0) {
        Add-Row $rowName 'WARN' 'value set not captured yet: confirm on the form'
        return
    }
    if ($vals -contains $value) { if (-not $SkipOk) { Add-Row $rowName 'OK' $value } ; return }
    $aliasNames = @()
    if ($f.aliases) { $aliasNames = @($f.aliases.PSObject.Properties.Name) }
    if ($aliasNames -contains $value) {
        $target = [string]$f.aliases.$value
        Add-Row $rowName 'ERROR' ("platform wording is '{0}', not '{1}'" -f $target, $value)
        return
    }
    if ($f.closed -eq $true) {
        Add-Row $rowName 'ERROR' ("not a platform value; allowed: " + ($vals -join ' / '))
    } else {
        Add-Row $rowName 'WARN' ("not in the captured list (" + ($vals -join ' / ') + "); confirm on the form")
    }
}

# Two lyric txt layouts are legal and both have to count the same way:
#   body    every non-empty line is a lyric line (what a person types first)
#   header  a short header block (title / genre / language / mood), one blank line,
#           then the body -- the shape examples/lyrics-template.txt uses
# The older rule ("count only what follows the first blank line") silently turned a
# body-only file into 0 lines, which is a false ERROR on the most natural file. So:
# treat it as a header only when a blank line appears early AND something sits above
# it; otherwise count every non-empty line; and if the header rule yields 0, fall
# back to the body count.
function Get-LyricLayout([string]$path) {
    $bytes = [System.IO.File]::ReadAllBytes($path)
    $utf8 = New-Object System.Text.UTF8Encoding($false, $true)
    try { $text = $utf8.GetString($bytes) }
    catch { $text = [System.Text.Encoding]::Default.GetString($bytes) }
    $lines = @($text -split '\r?\n')

    $bodyCount = 0
    foreach ($l in $lines) { if ($l.Trim().Length -gt 0) { $bodyCount++ } }

    $headerAt = -1
    $probe = [Math]::Min($lines.Count, 8)
    for ($i = 0; $i -lt $probe; $i++) {
        if ($lines[$i].Trim().Length -eq 0) { $headerAt = $i; break }
    }
    if ($headerAt -gt 0) {
        $n = 0
        for ($i = $headerAt + 1; $i -lt $lines.Count; $i++) {
            if ($lines[$i].Trim().Length -gt 0) { $n++ }
        }
        if ($n -gt 0) { return [pscustomobject]@{ lines = $n; layout = 'header'; all = $bodyCount } }
    }
    return [pscustomobject]@{ lines = $bodyCount; layout = 'body'; all = $bodyCount }
}

if (-not (Test-Path -LiteralPath $Config)) {
    Write-Output ("ERROR file not found: {0}" -f $Config)
    exit 2
}
try {
    $text = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $Config).Path, [System.Text.Encoding]::UTF8)
    $cfg = $text | ConvertFrom-Json
} catch {
    Write-Output ("ERROR not valid JSON: {0}" -f $Config)
    exit 2
}

# --- artist -----------------------------------------------------------------
# The backend shows three different strings and only one of them is a performer
# name: the account nickname, the user id, and the artist name. A number here (or
# the id itself) means someone copied the wrong one -- see references/artist-identity.md.
$artist = [string]$cfg.artist
$artistId = [string]$cfg.artist_id
if (-not (Test-Text $artist)) { Add-Row 'artist' 'ERROR' 'missing' }
elseif (Test-Placeholder $artist) { Add-Row 'artist' 'ERROR' 'still a placeholder' }
elseif ($artist -match '^\d+$') { Add-Row 'artist' 'ERROR' 'looks like a user/artist id, not an artist name: read G_ARTIST_INFO.artistName (scripts/cdp/extract-artist.js)' }
elseif ((Test-Text $artistId) -and $artist -eq $artistId) { Add-Row 'artist' 'ERROR' 'equals artist_id: that is the id, not the name' }
else { Add-Row 'artist' 'OK' $artist }
if (Test-Text $artistId) {
    if ($artistId -match '^\d+$') { Add-Row 'artist_id' 'OK' $artistId }
    else { Add-Row 'artist_id' 'ERROR' 'must be digits' }
} else {
    Add-Row 'artist_id' 'WARN' 'not set: the artist id from G_ARTIST_INFO pins the right performer when names collide'
}

# --- account ----------------------------------------------------------------
$deferAgreement = $false
if (-not $cfg.account) {
    Add-Row 'account' 'ERROR' 'missing block'
} else {
    $ok = $true
    if ($null -eq $cfg.account.verified) { Add-Row 'account.verified' 'ERROR' 'missing'; $ok = $false }
    if ($null -eq $cfg.account.ai_agreement_accepted) { Add-Row 'account.ai_agreement_accepted' 'ERROR' 'missing'; $ok = $false }
    if ($ok) {
        if ($cfg.account.verified -eq $false) { Add-Row 'account.verified' 'WARN' 'false: uploads may be blocked until the artist profile is verified' }
        else { Add-Row 'account.verified' 'OK' 'true' }
        if ($cfg.account.ai_agreement_accepted -eq $false) { $deferAgreement = $true }
        else { Add-Row 'account.ai_agreement_accepted' 'OK' 'true' }
    }
}

# --- defaults ---------------------------------------------------------------
$needDefaults = @('language', 'genre', 'ai_work', 'license')
if (-not $cfg.defaults) {
    Add-Row 'defaults' 'ERROR' 'missing block'
} else {
    foreach ($k in $needDefaults) {
        $v = $cfg.defaults.$k
        if ($k -eq 'ai_work') {
            if ($null -eq $v) { Add-Row "defaults.$k" 'ERROR' 'missing: true (AI) or false (not AI) is the user decision' }
            else { Add-Row "defaults.$k" 'OK' ([string]$v) }
            continue
        }
        if (-not (Test-Text $v)) { Add-Row "defaults.$k" 'ERROR' 'missing' ; continue }
        if (Test-Placeholder ([string]$v)) { Add-Row "defaults.$k" 'ERROR' 'still a placeholder'; continue }
        Add-Row "defaults.$k" 'OK' ([string]$v)
    }

    # --- the six selection controls the form fills in by itself -------------
    # These controls are widgets the page pre-fills on its own (radio / select /
    # date picker): song type, song version, AI-work flag, album type, album
    # version, release date. Each one is a decision, not a constant -- a literal
    # under defaults, or { mode: ai|custom|blank } under "fill".
    #   ai     -> the agent drafts a value; it must be restated before submit
    #   custom -> fill.<key>.value goes into the form verbatim
    #   blank  -> keep what the form pre-filled, touch nothing
    # All nine of these questions belong to the profile step, before the first upload
    # -- asking them while the form is already on screen is too late.
    # Two tiers, because a timeout is not consent:
    #   rights   : ai_work, publish_timing, license, member_package -- nobody may answer
    #              these on the user's behalf, so a missing answer blocks the run.
    #   cosmetic : song_type, version, album_type, album_version -- low-stakes wording.
    #              If the user let the prompt time out the agent may draft one, but the
    #              config has to say so (defaults.assumed_by_agent) and it is only a
    #              WARN: the value still gets restated to the user before submit.
    $fillRequired = @('song_type', 'version', 'ai_work', 'album_type', 'album_version', 'publish_timing')
    # Tier: hard rights (nobody answers these for the user), timed-default (a timeout
    # publishes now, which is the platform's own default), and cosmetic (agent drafts).
    $fillRights = @('ai_work')
    $fillDefaultNow = @('publish_timing')
    $assumed = @()
    if ($cfg.defaults.assumed_by_agent) { $assumed = @($cfg.defaults.assumed_by_agent | ForEach-Object { [string]$_ }) }
    foreach ($k in $fillRequired) {
        # An explicit decision under "fill" wins; a literal under "defaults" is the
        # older way of recording the same thing.
        $mode = ''
        if ($cfg.fill -and $cfg.fill.$k) { $mode = [string]$cfg.fill.$k.mode }
        if (-not (Test-Text $mode)) {
            $lit = [string]$cfg.defaults.$k
            if (Test-Text $lit) {
                if (Test-Placeholder $lit) { Add-Row "defaults.$k" 'ERROR' 'still a placeholder' }
                elseif ($enumTable -and $enumTable.fields.$k -and $enumTable.fields.$k.values) {
                    if (Test-EnumAllowed $enumTable.fields.$k $lit) {
                        if ($assumed -contains $k) { Add-Row "defaults.$k" 'WARN' ($lit + ' -- assumed by the agent after the prompt timed out; restate it before submit') }
                        else { Add-Row "defaults.$k" 'OK' $lit }
                    }
                    else { Add-Row "defaults.$k" 'ERROR' ("not in the closed set: " + (@($enumTable.fields.$k.values) -join ' / ')) }
                }
                else {
                    if ($assumed -contains $k) { Add-Row "defaults.$k" 'WARN' ($lit + ' -- assumed by the agent after the prompt timed out; restate it before submit') }
                    else { Add-Row "defaults.$k" 'OK' $lit }
                }
                continue
            }
            if ($fillRights -contains $k) {
                Add-Row ("fill.$k") 'ERROR' ("not answered: a rights decision, ask it before the first upload (1 ai / 2 custom / 3 blank) -- a timeout is not consent")
            }
            elseif ($fillDefaultNow -contains $k) {
                Add-Row ("fill.$k") 'WARN' 'not answered: the prompt timed out, so this runs as 立即发布 (publish now); restate it before submit'
            }
            else {
                Add-Row ("fill.$k") 'WARN' 'not answered and nothing assumed: ask it before the first upload (1 ai / 2 custom / 3 blank), or draft one and list it in defaults.assumed_by_agent so the user hears about it before submit'
            }
            continue
        }
        # ai_work is a rights decision, not a wording choice like version/album_type.
        # The form pre-ticks 否, so "blank: keep what the form pre-filled" would submit a
        # non-AI declaration that nobody made -- and that same tick decides which
        # agreement gets signed by whom. Silence is not an answer here.
        if ($k -eq 'ai_work' -and $mode -eq 'blank') {
            Add-Row 'fill.ai_work' 'ERROR' 'not a wording choice: blank would inherit the pre-ticked 否 and declare the work non-AI with nobody deciding it. Answer it (fill.ai_work.mode=custom with value 是/否, or defaults.ai_work)'
            continue
        }
        switch ($mode) {
            'blank'  { Add-Row ("fill.$k") 'OK' 'blank: keep what the form pre-filled' }
            'ai'     { Add-Row ("fill.$k") 'OK' 'ai: the agent drafts a value and restates it before submit' }
            'custom' {
                $val = [string]$cfg.fill.$k.value
                if (-not (Test-Text $val)) { Add-Row ("fill.$k") 'ERROR' 'mode=custom but value is empty' }
                elseif (Test-Placeholder $val) { Add-Row ("fill.$k") 'ERROR' 'still a placeholder' }
                elseif ($enumTable -and $enumTable.fields.$k -and $enumTable.fields.$k.values) {
                    # Closed set: reject values the widget cannot show, and accept the
                    # documented aliases (e.g. 原版 -> 录音室) instead of failing them.
                    if (Test-EnumAllowed $enumTable.fields.$k $val) { Add-Row ("fill.$k") 'OK' $val }
                    else { Add-Row ("fill.$k") 'ERROR' ("not in the closed set: " + (@($enumTable.fields.$k.values) -join ' / ')) }
                }
                else { Add-Row ("fill.$k") 'OK' $val }
            }
            default  { Add-Row ("fill.$k") 'ERROR' ("unknown mode: " + $mode + " (ai|custom|blank)") }
        }
    }

    # --- member package: its own question, three answers --------------------
    # The income page pre-ticks it, and a pre-ticked box is not consent. This one is
    # deliberately outside the six-widget list: ai = the agent decides and restates,
    # on = the user wants it ticked, off = the user wants it cleared (a real write
    # on the page, so the hand-off has to say "cleared", never "left alone").
    $mpMode = ''
    if ($cfg.fill -and $cfg.fill.member_package) { $mpMode = [string]$cfg.fill.member_package.mode }
    if (-not (Test-Text $mpMode)) { $mpMode = [string]$cfg.defaults.member_package }
    # AI works have no member-package block at all (incomeconfig renders 0 checkboxes,
    # 2026-12-30), so the question is not asked for them and an empty answer is fine.
    if ($cfg.defaults.ai_work -eq $true) {
        if (-not (Test-Text $mpMode)) {
            Add-Row 'fill.member_package' 'OK' 'n/a: AI works have no member-package block -- not asked, treated as unticked'
        }
        else {
            Add-Row 'fill.member_package' 'OK' ("recorded (" + $mpMode + ") but has no effect on an AI work")
        }
        $mpMode = '__done__'
    }
    if ($mpMode -eq '__done__') { }
    elseif (-not (Test-Text $mpMode)) {
        Add-Row 'fill.member_package' 'ERROR' 'not answered: ask it on its own before the first upload (1 ai / 2 on / 3 off) -- a pre-ticked box is not a decision'
    }
    elseif ($mpMode -match '^(?i)(ai)$') {
        Add-Row 'fill.member_package' 'OK' 'ai: the agent decides and restates it before submit'
    }
    elseif ($mpMode -match '^(?i)(on|tick|ticked|checked|勾选)$') {
        Add-Row 'fill.member_package' 'OK' 'on: keep it ticked, confirm once, do not click twice'
    }
    elseif ($mpMode -match '^(?i)(off|untick|unchecked|不勾选)$') {
        Add-Row 'fill.member_package' 'OK' 'off: clear the tick and read the box back; the hand-off must say it was cleared'
    }
    else {
        Add-Row 'fill.member_package' 'ERROR' ("unknown answer: " + $mpMode + " (ai|on|off)")
    }
    # ai_tool only exists for AI works: required when true, must be empty when false.
    $aiWork = $cfg.defaults.ai_work
    if ($aiWork -eq $true) {
        if (-not (Test-Text $cfg.defaults.ai_tool)) { Add-Row 'defaults.ai_tool' 'ERROR' 'ai_work=true but ai_tool is empty' }
        elseif (Test-Placeholder ([string]$cfg.defaults.ai_tool)) { Add-Row 'defaults.ai_tool' 'ERROR' 'still a placeholder' }
        else {
            $toolVal = [string]$cfg.defaults.ai_tool
            Add-Row 'defaults.ai_tool' 'OK' $toolVal
            # How the name reaches the form is a decision, so it is recorded instead
            # of guessed: the platform dropdown only offers its own list, and every
            # other generator (including the one this pipeline commonly uses) has to
            # go through the "other" option plus a free-text name. enum = the value
            # must be one of the captured options; custom = it deliberately is not.
            $toolMode = [string]$cfg.defaults.ai_tool_mode
            if ($toolMode -and @('enum', 'custom') -notcontains $toolMode) {
                Add-Row 'defaults.ai_tool_mode' 'ERROR' 'must be one of: enum / custom'
            } elseif ($enumTable -and $enumTable.fields.ai_tool) {
                $toolOpts = @($enumTable.fields.ai_tool.values | ForEach-Object { [string]$_ })
                $inList = ($toolOpts.Count -eq 0) -or ($toolOpts -contains $toolVal)
                if ($toolMode -eq 'custom') {
                    if ($inList) {
                        Add-Row 'defaults.ai_tool_mode' 'WARN' ("custom, but '{0}' is already in the captured options: use enum and pick it directly" -f $toolVal)
                    } else {
                        Add-Row 'defaults.ai_tool_mode' 'OK' 'custom: form path is "other" + free text (contract page shows the same name)'
                    }
                } elseif ($toolMode -eq 'enum') {
                    if (-not $inList) {
                        Add-Row 'defaults.ai_tool_mode' 'ERROR' ("enum, but '{0}' is not in the captured options (" -f $toolVal + ($toolOpts -join ' / ') + ')')
                    }
                } elseif ($toolOpts.Count -gt 0 -and -not $inList) {
                    Add-Row 'defaults.ai_tool.list' 'WARN' ("outside the captured options (" + ($toolOpts -join ' / ') + "): on the form it is 'other' + this free-text name -- set defaults.ai_tool_mode='custom' to accept that on purpose, and make sure the agreement page shows the same tool")
                }
            }
        }
    } elseif ($aiWork -eq $false) {
        if (Test-Text $cfg.defaults.ai_tool) {
            Add-Row 'defaults.ai_tool' 'WARN' 'ai_work=false but ai_tool is set: non-AI releases must leave it empty'
        } else {
            Add-Row 'defaults.ai_tool' 'OK' 'empty, as a non-AI release should be'
        }
    }

    if ($null -ne $aiWork -and $cfg.account) {
        if ($aiWork -eq $true -and $cfg.account.ai_agreement_accepted -eq $false) {
            Add-Row 'account.ai_agreement_accepted' 'ERROR' 'false but ai_work=true: the contract page will demand the AI agreement first; either accept it or publish as non-AI'
        } elseif ($aiWork -eq $false -and $cfg.account.ai_agreement_accepted -eq $false) {
            Add-Row 'account.ai_agreement_accepted' 'OK' 'not AI: the AI agreement is not involved, flow continues'
        }
    }
    if ($deferAgreement -and $null -eq $aiWork) {
        Add-Row 'account.ai_agreement_accepted' 'WARN' 'false: only non-AI tracks (ai_work=false) can be published here'
    }

    # Language and genre are required but the form pre-fills neither, so they are a
    # two-way question, not a three-way one: "ai" hands the pick to the agent (which
    # must restate it), anything else is the user's own value and has to be in the
    # closed set. There is no "keep the default" answer -- there is no default.
    $lv = [string]$cfg.defaults.language
    if ((Test-Text $lv) -and -not (Test-Placeholder $lv)) {
        if ($lv -match '^(?i)(ai|auto)$') { Add-Row 'defaults.language' 'OK' 'ai: the agent picks from the closed set and restates it before submit' }
        else { Test-EnumValue 'language' $lv 'defaults.language' -SkipOk }
    }
    # Genre is a multi-select on the form (at most 2). One string covers the
    # common case; several values can be separated by 、 , or /.
    $gvRaw = [string]$cfg.defaults.genre
    if ($gvRaw -match '^(?i)(ai|auto)$') {
        Add-Row 'defaults.genre' 'OK' 'ai: the agent picks 1-2 from the closed set and restates them before submit'
    }
    elseif ((Test-Text $gvRaw) -and -not (Test-Placeholder $gvRaw)) {
        $genres = @($gvRaw -split '[、,，/]' | ForEach-Object { $_.Trim() } | Where-Object { Test-Text $_ })
        $maxGenre = 2
        if ($enumTable -and $enumTable.fields.genre -and $enumTable.fields.genre.max_select) { $maxGenre = [int]$enumTable.fields.genre.max_select }
        if ($genres.Count -gt $maxGenre) {
            Add-Row 'defaults.genre' 'ERROR' ("the form takes at most {0}; config lists {1}" -f $maxGenre, $genres.Count)
        }
        foreach ($g in $genres) { Test-EnumValue 'genre' $g 'defaults.genre' }
    }
    # The contract page shows a different card set for AI works (two cards) than for
    # original non-AI songs (three cards), so the wording has to be checked against the
    # set that belongs to this work.
    $uv = [string]$cfg.defaults.license
    $licVals = $null
    if ($cfg.defaults.ai_work -eq $true -and $enumTable -and $enumTable.fields.license -and $enumTable.fields.license.values_ai) {
        $licVals = @($enumTable.fields.license.values_ai)
    }
    if ((Test-Text $uv) -and -not (Test-Placeholder $uv)) { Test-EnumValue 'license' $uv 'defaults.license' -SkipOk -ValuesOverride $licVals }

    $expLines = 0
    if ($cfg.defaults.expected_lyric_lines) { $expLines = [int]$cfg.defaults.expected_lyric_lines }
    if ($expLines -eq 0) {
        Add-Row 'defaults.expected_lyric_lines' 'WARN' 'not set: a lyric/audio mismatch (the top rejection reason) cannot be caught by scripts'
    } else {
        Add-Row 'defaults.expected_lyric_lines' 'OK' ([string]$expLines)
    }

    # Performer name: the form pre-fills the account's artist name. That is a
    # safe default, not a decision -- ask once and record it as keep or custom.
    $am = [string]$cfg.defaults.artist_mode
    $ac = [string]$cfg.defaults.artist_custom
    if (-not (Test-Text $am)) {
        Add-Row 'defaults.artist_mode' 'WARN' 'not set: ask once -- keep the name the form pre-fills, or use a custom one'
    } elseif (@('keep', 'custom') -notcontains $am) {
        Add-Row 'defaults.artist_mode' 'ERROR' 'must be one of: keep / custom'
    } elseif ($am -eq 'keep') {
        Add-Row 'defaults.artist_mode' 'OK' 'keep: leave the pre-filled performer name untouched'
        if ((Test-Text $ac) -and -not (Test-Placeholder $ac)) {
            Add-Row 'defaults.artist_custom' 'WARN' 'artist_mode=keep: clear the custom name or switch to custom'
        }
    } else {
        if (-not (Test-Text $ac)) { Add-Row 'defaults.artist_custom' 'ERROR' 'artist_mode=custom needs a name' }
        elseif (Test-Placeholder $ac) { Add-Row 'defaults.artist_custom' 'ERROR' 'still a placeholder' }
        else {
            Add-Row 'defaults.artist_mode' 'OK' 'custom: replace the pre-filled name with the user value'
            Add-Row 'defaults.artist_custom' 'OK' $ac
        }
    }
}

# --- release ----------------------------------------------------------------
$unitOk = $false
$tracks = @()
if (-not $cfg.release) {
    Add-Row 'release' 'ERROR' 'missing block'
} else {
    $unit = [string]$cfg.release.unit
    $units = @('single', 'ep', 'album', 'series')
    if ($units -notcontains $unit) { Add-Row 'release.unit' 'ERROR' ("must be one of: " + ($units -join ' / ')) }
    else { Add-Row 'release.unit' 'OK' $unit; $unitOk = $true }

    foreach ($k in @('name', 'cover', 'schedule')) {
        $v = [string]$cfg.release.$k
        if (-not (Test-Text $v)) { Add-Row "release.$k" 'ERROR' 'missing' }
        elseif (Test-Placeholder $v) { Add-Row "release.$k" 'ERROR' 'still a placeholder' }
        else { Add-Row "release.$k" 'OK' $v }
    }
    $sched = [string]$cfg.release.schedule
    $scheds = @('once', 'daily', 'weekly', 'custom')
    if ($sched -and $scheds -notcontains $sched) { Add-Row 'release.schedule' 'ERROR' ("must be one of: " + ($scheds -join ' / ')) }

    # The album form always pre-fills today's date. That is a silent decision, so
    # the config records it: auto = keep whatever the form pre-fills (today), or an
    # explicit YYYY-MM-DD the user asked for. Only a scheduled release without a
    # date is a real problem, so that is the only case that raises a row when the key
    # is missing -- otherwise every existing config would warn and warnings stop
    # being read.
    $relDate = [string]$cfg.release.release_date
    $timing = [string]$cfg.defaults.publish_timing
    if (-not (Test-Text $timing) -and $cfg.fill.publish_timing) { $timing = [string]$cfg.fill.publish_timing.value }
    if (-not (Test-Text $relDate)) {
        if ($timing -match '(?i)timed|schedule|ding-shi') {
            Add-Row 'release.release_date' 'ERROR' 'publish_timing is a scheduled release but release_date is missing: give YYYY-MM-DD'
        }
    } elseif ($relDate -eq 'auto') {
        Add-Row 'release.release_date' 'OK' 'auto: keep the date the form pre-fills (today)'
    } elseif ($relDate -match '^\d{4}-\d{2}-\d{2}$') {
        Add-Row 'release.release_date' 'OK' $relDate
    } else {
        Add-Row 'release.release_date' 'ERROR' 'must be auto or YYYY-MM-DD'
    }

    $bs = $cfg.release.batch_size
    if ($null -eq $bs) { Add-Row 'release.batch_size' 'ERROR' 'missing' }
    elseif ([int]$bs -lt 1 -or [int]$bs -gt 20) { Add-Row 'release.batch_size' 'ERROR' 'must be 1..20' }
    else { Add-Row 'release.batch_size' 'OK' ([string]$bs) }

    if ((Test-Text ([string]$cfg.release.cover)) -and -not (Test-Placeholder ([string]$cfg.release.cover))) {
        if (-not (Test-Path -LiteralPath ([string]$cfg.release.cover))) {
            Add-Row 'release.cover' 'WARN' 'path does not exist yet'
        }
    }

    # Cover origin: AI-generated and user-supplied are both legitimate; what is
    # not legitimate is leaving it unrecorded, because the handoff and the
    # archive note then cannot say where the image came from.
    $coverSrc = [string]$cfg.release.cover_source
    $coverTools = @('ai', 'user')
    if (-not (Test-Text $coverSrc)) {
        Add-Row 'release.cover_source' 'WARN' 'not set: say whether the cover is AI-generated or user-supplied (both are allowed)'
    } elseif ($coverTools -notcontains $coverSrc) {
        Add-Row 'release.cover_source' 'ERROR' ("must be one of: " + ($coverTools -join ' / '))
    } else {
        Add-Row 'release.cover_source' 'OK' $coverSrc
        $coverTool = [string]$cfg.release.cover_tool
        if ($coverSrc -eq 'ai') {
            if (-not (Test-Text $coverTool)) {
                Add-Row 'release.cover_tool' 'WARN' 'cover_source=ai: name the generator so the batch can be reproduced'
            } elseif (Test-Placeholder $coverTool) {
                Add-Row 'release.cover_tool' 'ERROR' 'still a placeholder'
            } else {
                Add-Row 'release.cover_tool' 'OK' $coverTool
            }
        } elseif (Test-Text $coverTool) {
            Add-Row 'release.cover_tool' 'WARN' 'cover_source=user: clear the tool name or switch cover_source to ai'
        }
    }
}

# --- optional fields --------------------------------------------------------
# Every optional field on the form is a user decision with exactly three
# answers: ai (the agent drafts it), custom (the user's own value) or blank
# (leave the control untouched). Files and platform choices cannot be drafted,
# so "ai" is only allowed for text.
if ($null -eq $cfg.optional) {
    Add-Row 'optional' 'WARN' 'no block: every optional field will be left blank -- confirm that with the user once'
} else {
    $modes = @('ai', 'custom', 'blank')
    $props = @($cfg.optional.PSObject.Properties)
    foreach ($pr in $props) {
        $key = $pr.Name
        $entry = $pr.Value
        $rowName = "optional.$key"
        $mode = [string]$entry.mode
        $val = [string]$entry.value
        if (-not (Test-Text $mode)) {
            Add-Row $rowName 'ERROR' 'missing mode: ai / custom / blank'
            continue
        }
        if ($modes -notcontains $mode) {
            Add-Row $rowName 'ERROR' ("mode must be one of: " + ($modes -join ' / '))
            continue
        }
        $spec = $null
        if ($enumTable -and $enumTable.optional_fields) { $spec = $enumTable.optional_fields.$key }
        $allowed = @('ai', 'custom', 'blank')
        if ($spec -and $spec.modes) { $allowed = @($spec.modes | ForEach-Object { [string]$_ }) }
        if ($allowed -notcontains $mode) {
            $t = 'this field'
            if ($spec -and $spec.type) { $t = [string]$spec.type }
            Add-Row $rowName 'ERROR' ((("mode '{0}' not allowed for {1}: allowed " -f $mode, $t)) + ($allowed -join ' / '))
            continue
        }
        if (-not $spec) {
            Add-Row $rowName 'WARN' 'not a captured platform field: keeping the decision, but confirm it appears on the form'
        }
        switch ($mode) {
            'custom' {
                if (-not (Test-Text $val)) { Add-Row $rowName 'ERROR' 'mode=custom needs a value' ; continue }
                if (Test-Placeholder $val) { Add-Row $rowName 'ERROR' 'value is still a placeholder' ; continue }
                Add-Row $rowName 'OK' ('custom: ' + $val)
            }
            'ai' {
                if (Test-Text $val) { Add-Row $rowName 'WARN' 'mode=ai ignores value: draft it, show the user, then drop the literal' ; continue }
                Add-Row $rowName 'OK' 'ai: agent drafts, user approves'
            }
            'blank' {
                if (Test-Text $val) { Add-Row $rowName 'WARN' 'mode=blank but a value is set: clear it or switch the mode' ; continue }
                Add-Row $rowName 'OK' 'blank: leave the control untouched'
            }
        }
    }
}

# --- how the page is driven ------------------------------------------------
# Which desktop, and which channel the agent uses to touch the form, are the
# user's calls -- not defaults the agent may assume. A missing block or a
# missing key is a WARN that tells the agent to go ask, never a silent pick.
if ($null -eq $cfg.automation) {
    Add-Row 'automation' 'WARN' 'no block: ask the user for the desktop (current / another one) and the channel (controls / pointer / cdp); do not assume either'
} else {
    # 1) desktop: current one, or one the user opened himself
    $deskMode = [string]$cfg.automation.desktop
    $deskModes = @('current', 'other')
    if (-not (Test-Text $deskMode)) {
        Add-Row 'automation.desktop' 'WARN' 'not set: ask the user -- work on the desktop he is looking at, or on another desktop / VM he opened'
    } elseif ($deskModes -notcontains $deskMode) {
        Add-Row 'automation.desktop' 'ERROR' ("must be one of: " + ($deskModes -join ' / '))
    } elseif ($deskMode -eq 'current') {
        Add-Row 'automation.desktop' 'OK' 'current: the desktop the user is looking at; he can take over at any moment'
    } else {
        Add-Row 'automation.desktop' 'OK' 'other: a desktop / VM the user opened himself'
        Add-Row 'automation.desktop_rule' 'WARN' 'before starting: prove it can screenshot, can list windows, and the user is there to take over (captcha, agreement); never create a desktop yourself'
    }

    # 2) channel: controls + keyboard, pointer fallback, or in-page script
    $inputMode = [string]$cfg.automation.input
    $inputModes = @('controls', 'pointer', 'cdp')
    if (-not (Test-Text $inputMode)) {
        Add-Row 'automation.input' 'WARN' 'not set: ask the user to pick controls / pointer / cdp; do not assume controls'
    } elseif ($inputModes -notcontains $inputMode) {
        Add-Row 'automation.input' 'ERROR' ("must be one of: " + ($inputModes -join ' / '))
    } elseif ($inputMode -eq 'controls') {
        Add-Row 'automation.input' 'OK' 'controls: UI patterns + keyboard, no pointer clicks'
    } elseif ($inputMode -eq 'pointer') {
        Add-Row 'automation.input' 'OK' 'pointer: coordinate clicks allowed as fallback'
        Add-Row 'automation.pointer_rule' 'WARN' 'every pointer click must be followed by reading the control value or a screenshot'
    } else {
        Add-Row 'automation.input' 'OK' 'cdp: in-page script; file inputs set directly, no OS dialog'
        Add-Row 'automation.cdp_rule' 'WARN' 'confirm the browser runs with a debugging port before promising this channel'
    }
    # Which browser to drive is the user's pick as well: record the one he
    # chose (typically the installed + already-logged-in one) instead of
    # silently taking whatever the host hands over.
    $browserName = [string]$cfg.automation.browser
    if (-not (Test-Text $browserName)) {
        Add-Row 'automation.browser' 'WARN' 'not set: ask the user which browser to drive; recommend his installed + logged-in one, never pick for him'
    } elseif (Test-Placeholder $browserName) {
        Add-Row 'automation.browser' 'ERROR' 'still a placeholder: write the browser the user actually picked'
    } else {
        Add-Row 'automation.browser' 'OK' ("user picked: " + $browserName)
    }
}

# Where the release trees live is the user's choice as well: his own folder, or
# inside this skill folder (releases/) so that everything sits in one place.
if ($null -eq $cfg.paths) {
    Add-Row 'paths' 'WARN' 'no block: ask the user where the releases should live -- a custom folder, or inside the skill folder (releases/)'
} else {
    $pathMode = [string]$cfg.paths.mode
    $rootPath = [string]$cfg.paths.root
    if (-not (Test-Text $pathMode)) {
        Add-Row 'paths.mode' 'WARN' 'not set: ask the user to pick custom or skill'
    } elseif (@('custom', 'skill') -notcontains $pathMode) {
        Add-Row 'paths.mode' 'ERROR' 'must be one of: custom / skill'
    } elseif ($pathMode -eq 'skill') {
        Add-Row 'paths.mode' 'OK' 'skill: releases live under <skill>\releases (git-ignored, not counted by install-manifest)'
        if (Test-Text $rootPath) { Add-Row 'paths.root' 'WARN' 'ignored when mode is skill' }
    } elseif (-not (Test-Text $rootPath)) {
        Add-Row 'paths.root' 'ERROR' 'mode is custom but root is empty: write the folder the user picked'
    } elseif (Test-Placeholder $rootPath) {
        Add-Row 'paths.root' 'ERROR' 'still a placeholder: write the folder the user picked'
    } elseif (-not [System.IO.Path]::IsPathRooted($rootPath)) {
        Add-Row 'paths.root' 'ERROR' 'must be an absolute path (a bare name would resolve against whatever folder the agent happens to be in)'
    } else {
        Add-Row 'paths.root' 'OK' ("custom: " + $rootPath)
    }

    # Scratch space always lives in this skill folder unless a full path is given:
    # one known place to throw away, and nothing of it enters the repo.
    $cacheChoice = [string]$cfg.paths.cache
    if (-not (Test-Text $cacheChoice)) {
        Add-Row 'paths.cache' 'WARN' 'not set: defaults to <skill>\cache (fine for most runs)'
    } elseif ($cacheChoice -eq 'skill') {
        Add-Row 'paths.cache' 'OK' 'skill: scratch lives under <skill>\cache (git-ignored, not counted by install-manifest)'
    } elseif (Test-Placeholder $cacheChoice) {
        Add-Row 'paths.cache' 'ERROR' 'still a placeholder: write skill, or an absolute folder'
    } elseif (-not [System.IO.Path]::IsPathRooted($cacheChoice)) {
        Add-Row 'paths.cache' 'ERROR' 'must be skill or an absolute path'
    } else {
        Add-Row 'paths.cache' 'OK' ("custom: " + $cacheChoice)
    }
}

# --- tracks -----------------------------------------------------------------
if ($null -eq $cfg.tracks) {
    Add-Row 'tracks' 'ERROR' 'missing array'
} else {
    $tracks = @($cfg.tracks)
    if ($tracks.Count -eq 0) { Add-Row 'tracks' 'ERROR' 'empty array' }
    else {
        $titles = New-Object System.Collections.Generic.List[string]
        $bad = 0
        foreach ($t in $tracks) {
            $title = [string]$t.title
            if (-not (Test-Text $title)) { $bad++; continue }
            if (Test-Placeholder $title) { $bad++; continue }
            if ($titles -contains $title) { $bad++; continue }
            $titles.Add($title)

            $wav = [string]$t.wav
            if ((Test-Text $wav) -and (Test-Placeholder $wav)) { Add-Row ("tracks[$title].wav") 'ERROR' 'still a placeholder' }

            foreach ($mf in @('mood', 'scene')) {
                $arr = @($t.$mf)
                if ($arr.Count -eq 0) { Add-Row ("tracks[$title].$mf") 'WARN' 'empty'; continue }
                $maxTag = 3
                if ($enumTable -and $enumTable.fields.$mf -and $enumTable.fields.$mf.max_select) { $maxTag = [int]$enumTable.fields.$mf.max_select }
                if ($arr.Count -gt $maxTag) {
                    Add-Row ("tracks[$title].$mf") 'ERROR' ("the form takes at most {0}; config has {1}" -f $maxTag, $arr.Count)
                    continue
                }
                foreach ($mv in $arr) {
                    if (-not (Test-Text $mv)) { continue }
                    Test-EnumValue $mf ([string]$mv) ("tracks[$title].$mf")
                }
            }

            if ($expLines -gt 0) {
                $lyr = [string]$t.lyrics
                if ($lyr -and (Test-Path -LiteralPath $lyr)) {
                    $lay = Get-LyricLayout $lyr
                    $n = $lay.lines
                    if ($n -ne $expLines) {
                        $hint = ''
                        # The body-only file read as a header file (or the reverse) is
                        # the usual cause: say which layout was detected so the fix is
                        # "edit the txt", not "edit expected_lyric_lines".
                        if ($lay.layout -eq 'header') { $hint = ' [header layout detected: blank line separates a header block from the body]' }
                        else { $hint = ' [body layout: every non-empty line counts]' }
                        Add-Row ("tracks[$title].lyrics") 'ERROR' ("txt has {0} lyric line(s), config says {1}{2}" -f $n, $expLines, $hint)
                    } else {
                        Add-Row ("tracks[$title].lyrics") 'OK' ("{0} lines ({1} layout), matches config" -f $n, $lay.layout)
                    }
                } else {
                    Add-Row ("tracks[$title].lyrics") 'WARN' 'lyrics txt not found: line count unverified'
                }
            }
        }
        if ($bad -gt 0) { Add-Row 'tracks.titles' 'ERROR' ("$bad invalid or duplicate title(s)") }
        else { Add-Row 'tracks.titles' 'OK' ([string]$titles.Count + ' unique') }

        if ($unitOk) {
            $unit = [string]$cfg.release.unit
            $n = $tracks.Count
            switch ($unit) {
                'single' { if ($n -ne 1) { Add-Row 'release.unit' 'ERROR' "single must hold exactly 1 track, config has $n" } }
                'ep'     { if ($n -lt 2 -or $n -gt 6) { Add-Row 'release.unit' 'WARN' "ep usually holds 2..6 tracks, config has $n" } }
                'album'  { if ($n -lt 2) { Add-Row 'release.unit' 'ERROR' "album needs at least 2 tracks, config has $n" }
                           elseif ($n -lt 7) { Add-Row 'release.unit' 'WARN' "album customarily holds 7+, config has $n" } }
                'series' { Add-Row 'release.unit' 'OK' "series: $n track(s) across containers" }
            }
        }
    }
}

# --- notes ------------------------------------------------------------------
if (-not (Test-Text ([string]$cfg.notes_template))) { Add-Row 'notes_template' 'ERROR' 'missing: every batch needs a post note' }
elseif (Test-Placeholder ([string]$cfg.notes_template)) { Add-Row 'notes_template' 'ERROR' 'still a placeholder' }
else { Add-Row 'notes_template' 'OK' 'present' }

# --- summary ----------------------------------------------------------------
$errors = @($rows | Where-Object { $_.state -eq 'ERROR' }).Count
$warnRows = @($rows | Where-Object { $_.state -eq 'WARN' })
$warns = $warnRows.Count
$exit = if ($errors -gt 0) { 2 } elseif ($warns -gt 0 -and $FailOnWarn) { 3 } else { 0 }

if ($Json) {
    [pscustomobject]@{
        ok      = ($errors -eq 0)
        exit    = $exit
        errors  = $errors
        warnings = $warns
        warning_rows = @($warnRows | ForEach-Object { $_.name })
        checks  = $rows
    } | ConvertTo-Json -Depth 4
} else {
    foreach ($r in $rows) { Write-Output ('{0,-6} {1,-34} {2}' -f $r.state, $r.name, $r.detail) }
    Write-Output '---'
    if ($errors -eq 0) {
        if ($exit -eq 3) {
            Write-Output ("SUMMARY: config usable, {0} warning(s) -- -FailOnWarn turned them into exit 3" -f $warns)
        } else {
            Write-Output ("SUMMARY: config usable, {0} warning(s)" -f $warns)
        }
        # A warning nobody re-reads is the same as no check at all, so the names are
        # echoed back as a to-do list at the end where the eye actually lands.
        foreach ($w in $warnRows) { Write-Output ("WARN-ITEM {0}" -f $w.name) }
    } else {
        Write-Output ("SUMMARY: config not usable, {0} error(s) -- fix these before filling any form" -f $errors)
        if (@($rows | Where-Object { $_.detail -eq 'still a placeholder' }).Count -gt 0) {
            Write-Output 'HINT  placeholder shapes refused: <THIS>, TODO/TBD/FIXME, XXX, ??, zhan-wei, dai-que-ren / dai-ding / dai-bu-chong'
            Write-Output 'HINT  a real value is shorter to type than an excuse; if it is genuinely unknown, leave the key out and ask the user'
        }
        if (@($rows | Where-Object { $_.name -eq 'tracks.titles' -or $_.name -like '*lyrics*' }).Count -gt 0) {
            Write-Output 'HINT  lyric txt: body-only (every non-empty line counts) and header+blank+body both pass;'
            Write-Output 'HINT  the ERROR line names the layout it detected, so fix the txt rather than expected_lyric_lines'
        }
    }
}

exit $exit
