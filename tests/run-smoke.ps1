#requires -Version 7.0
<#
.SYNOPSIS
    One-command proof that the scripts in this repo still work.

.DESCRIPTION
    Builds a throwaway fixture in %TEMP%, then asserts the behaviour the docs promise:

      manifest   : exit 0, one row per track, manifest.json parses, default -OutDir
                   stays inside -Root (never the current working directory)
      guard      : exit 2 when a track folder has no wav
      package    : exit 0, VERIFY: PASSED, zip built, process dirs excluded,
                   delete gate open on pass and closed on failure
      cache      : staging and verify extracts land in the skill cache folder,
                   not in %TEMP%

    No real audio, no network, no writes outside %TEMP% and the skill cache.
    Exit code 0 = all green.

.PARAMETER Keep
    Keep the fixture directory for inspection instead of deleting it.

.EXAMPLE
    pwsh ./tests/run-smoke.ps1
#>
param(
    [switch]$Keep
)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = Split-Path -Parent $here
$scripts = Join-Path $repo 'scripts'

$pass = 0
$fail = 0
function Check([string]$name, [bool]$ok, [string]$detail) {
    if ($ok) { $script:pass++; Write-Output ("PASS  {0}" -f $name) }
    else { $script:fail++; Write-Output ("FAIL  {0}  {1}" -f $name, $detail) }
}

$root = Join-Path ([System.IO.Path]::GetTempPath()) 'ncm-smoke-test'
if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
$relDir = & (Join-Path $here 'make-fixture.ps1') -Root $root -Release 'SmokeEP' -Tracks 3 -Quiet
$relDir = ($relDir | Select-Object -Last 1)
$tracksDir = Join-Path $relDir 'tracks'

Write-Output '--- 1. build-manifest: happy path ---'
& (Join-Path $scripts 'build-manifest.ps1') -Root $tracksDir -OutDir $relDir -ExpectedLyricLines 4 -Quiet | Out-Null
Check 'build-manifest exits 0' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
$csv = Join-Path $relDir 'manifest.csv'
$json = Join-Path $relDir 'manifest.json'
Check 'manifest.csv written' (Test-Path -LiteralPath $csv) 'missing manifest.csv'
$rows = @(Import-Csv -LiteralPath $csv)
Check 'manifest.csv has 3 rows' ($rows.Count -eq 3) "rows=$($rows.Count)"
Check 'wav and txt paired' (($rows | Where-Object { $_.HasWav -eq 'True' }).Count -eq 3) 'HasWav not all True'
$jsonOk = $false
try { $null = Get-Content -LiteralPath $json -Raw | ConvertFrom-Json; $jsonOk = $true } catch { }
Check 'manifest.json parses' $jsonOk 'invalid JSON'

Write-Output '--- 2. build-manifest: default -OutDir must not use the CWD ---'
$cwdBefore = @(Get-ChildItem -LiteralPath (Get-Location).Path -Filter 'manifest.csv' -File -ErrorAction SilentlyContinue).Count
& (Join-Path $scripts 'build-manifest.ps1') -Root $tracksDir -Quiet | Out-Null
$cwdAfter = @(Get-ChildItem -LiteralPath (Get-Location).Path -Filter 'manifest.csv' -File -ErrorAction SilentlyContinue).Count
Check 'default -OutDir writes into -Root' (Test-Path -LiteralPath (Join-Path $tracksDir 'manifest.csv')) 'no manifest.csv in -Root'
Check 'default -OutDir leaves the CWD alone' ($cwdAfter -eq $cwdBefore) 'manifest.csv appeared in the working directory'
Remove-Item -LiteralPath (Join-Path $tracksDir 'manifest.csv') -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $tracksDir 'manifest.json') -Force -ErrorAction SilentlyContinue

Write-Output '--- 3. build-manifest: missing wav must fail ---'
$ghost = Join-Path $tracksDir 'Ghost'
New-Item -ItemType Directory -Path $ghost -Force | Out-Null
$lyric = "Title: Ghost`nBPM: 90`nInstrument: piano`nMood: calm`n`nline one`nline two"
[System.IO.File]::WriteAllText((Join-Path $ghost 'Ghost.txt'), $lyric, (New-Object System.Text.UTF8Encoding($false)))
& (Join-Path $scripts 'build-manifest.ps1') -Root $tracksDir -OutDir $relDir -Quiet | Out-Null
Check 'build-manifest exits 2 on missing wav' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Remove-Item -LiteralPath $ghost -Recurse -Force

Write-Output '--- 4. package-release: zip is the only format ---'
$rootd = Join-Path $root 'defaultfmt'
$reld = & (Join-Path $here 'make-fixture.ps1') -Root $rootd -Release 'DefaultEP' -Tracks 2 -Quiet
$reld = ($reld | Select-Object -Last 1)
$outd = & (Join-Path $scripts 'package-release.ps1') -SourceDir $reld 2>&1
Check 'package exits 0' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'package reports zip' ((($outd -join "`n") -match 'mode      : zip')) 'no zip mode line'
Check 'package writes a .zip archive' (Test-Path -LiteralPath (Join-Path $rootd 'DefaultEP.zip')) 'no DefaultEP.zip'
Check 'package writes nothing else' (-not (Test-Path -LiteralPath (Join-Path $rootd 'DefaultEP.7z'))) 'a second archive format appeared'
Check 'package verify passed' ((($outd -join "`n") -match 'VERIFY: PASSED')) 'no VERIFY: PASSED line'

Write-Output '--- 5. package-release: archive contents ---'
$outs = & (Join-Path $scripts 'package-release.ps1') -SourceDir $relDir 2>&1
Check 'contents run exits 0' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
$zip = Join-Path $root 'SmokeEP.zip'
Check 'archive created' (Test-Path -LiteralPath $zip) "missing $zip"
try { Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue } catch { }
$za = [System.IO.Compression.ZipFile]::OpenRead($zip)
try { $entries = @($za.Entries | ForEach-Object { $_.FullName }) } finally { $za.Dispose() }
Check 'archive has 3 wav' (@($entries | Where-Object { $_ -like '*.wav' }).Count -eq 3) 'wav count wrong'
Check 'archive has 3 txt' (@($entries | Where-Object { $_ -like '*.txt' }).Count -eq 3) 'txt count wrong'
Check 'archive has 1 image' (@($entries | Where-Object { $_ -match '\.(jpg|jpeg|png)$' }).Count -eq 1) 'img count wrong'
Check 'archive excludes _raw' (@($entries | Where-Object { $_ -match '_raw' }).Count -eq 0) 'found _raw entry'
Check 'archive excludes _batch-01' (@($entries | Where-Object { $_ -match '_batch-01' }).Count -eq 0) 'found _batch-01 entry'

Write-Output '--- 6. package-release: delete gate open on pass ---'
$root2 = Join-Path $root 'gate'
$rel2 = & (Join-Path $here 'make-fixture.ps1') -Root $root2 -Release 'GateEP' -Tracks 2 -Quiet
$rel2 = ($rel2 | Select-Object -Last 1)
& (Join-Path $scripts 'package-release.ps1') -SourceDir $rel2 -DeleteSource 2>&1 | Out-Null
Check 'gate: exit 0' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'gate: source removed after pass' (-not (Test-Path -LiteralPath $rel2)) 'source still exists'

Write-Output '--- 7. package-release: delete gate closed on failure ---'
$root3 = Join-Path $root 'gatefail'
$rel3 = & (Join-Path $here 'make-fixture.ps1') -Root $root3 -Release 'GateFailEP' -Tracks 2 -Quiet
$rel3 = ($rel3 | Select-Object -Last 1)
& (Join-Path $scripts 'package-release.ps1') -SourceDir $rel3 -SampleEntry 'does-not-exist.wav' -DeleteSource 2>&1 | Out-Null
Check 'gate: exit 1 on failed check' ($LASTEXITCODE -eq 1) "exit=$LASTEXITCODE"
Check 'gate: source kept after failure' (Test-Path -LiteralPath $rel3) 'source was deleted on failure'

Write-Output '--- 8. cache folder: scratch stays in the skill, not in %TEMP% ---'
$skillCache = Join-Path $repo 'cache'
Check 'cache folder exists after packaging' (Test-Path -LiteralPath $skillCache) 'no cache folder in the skill'
Check 'no staging folder left behind' (@(Get-ChildItem -LiteralPath $skillCache -Directory -Filter 'pack-*' -ErrorAction SilentlyContinue).Count -eq 0) 'a pack-* folder was left behind'
Check 'no verify copy left behind' (@(Get-ChildItem -LiteralPath $skillCache -Directory -Filter 'verify-*' -ErrorAction SilentlyContinue).Count -eq 0) 'a verify-* folder was left behind'
$altCache = Join-Path $root 'altcache'
$rootc = Join-Path $root 'cacheep'
$relc = & (Join-Path $here 'make-fixture.ps1') -Root $rootc -Release 'CacheEP' -Tracks 1 -Quiet
$relc = ($relc | Select-Object -Last 1)
$outc = & (Join-Path $scripts 'package-release.ps1') -SourceDir $relc -CacheDir $altCache 2>&1
Check 'a custom cache folder is honoured' (($LASTEXITCODE -eq 0) -and (Test-Path -LiteralPath $altCache) -and (($outc -join "`n") -match ('cache     : ' + [regex]::Escape($altCache)))) 'custom cache not used'
Check 'a custom cache folder is emptied again' (@(Get-ChildItem -LiteralPath $altCache -Force -ErrorAction SilentlyContinue).Count -eq 0) 'leftovers in the custom cache'
Write-Output '--- 9. check-config: placeholders, platform wording, lyric lines ---'
$sampleCfg = Join-Path $repo 'examples\release.config.sample.json'
& (Join-Path $scripts 'check-config.ps1') -Config $sampleCfg | Out-Null
Check 'check-config exits 2 on the placeholder sample' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

$cfgDir = Join-Path $root 'cfg'
New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
function Write-JsonFile([string]$p, [string]$text) { [System.IO.File]::WriteAllText($p, $text, $utf8NoBom) }

# Fixtures speak the platform's real words, taken from the shipped table, so a wording
# regression cannot pass the suite. Non-ASCII stays out of this file.
$enumFile = Join-Path $repo 'assets\platform-enums.json'
Check 'platform-enums.json exists' (Test-Path -LiteralPath $enumFile) 'missing platform-enums.json'
$enumTbl = [System.IO.File]::ReadAllText($enumFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$langOk    = [string]$enumTbl.fields.language.values[0]
$genreOk   = [string]$enumTbl.fields.genre.values[0]
$licOk     = [string]$enumTbl.fields.license.values[1]
$moodOk    = [string]$enumTbl.fields.mood.values[8]
$sceneOk   = [string]$enumTbl.fields.scene.values[2]
$langAlias = [string]@($enumTbl.fields.language.aliases.PSObject.Properties.Name)[0]
$moodCount = @($enumTbl.fields.mood.values).Count
$sceneCount = @($enumTbl.fields.scene.values).Count
Check 'mood enum holds 15 closed values' ($moodCount -eq 15) "count=$moodCount"
Check 'scene enum holds 11 closed values' ($sceneCount -eq 11) "count=$sceneCount"

$lyrPath = Join-Path $cfgDir 'lyr.txt'
Write-JsonFile $lyrPath "h`r`n`r`n1`r`n2`r`n3`r`n4"

function New-Track([string]$title, [string]$mood, [string]$scene, [string]$lyricsPath) {
    $o = [ordered]@{ title = $title; mood = @($mood); scene = @($scene) }
    if ($lyricsPath) { $o['lyrics'] = $lyricsPath }
    return $o
}
function New-Cfg([string]$name, [hashtable]$overDefaults, [object[]]$cfgTracks, [string]$unit, [hashtable]$overAccount) {
    $d = [ordered]@{
        language = $langOk; genre = $genreOk; ai_work = $true; ai_tool = 'Suno'
        song_type = 'original'; version = 'studio'; publish_timing = 'now'
        album_type = '专辑'; album_version = '录音室版'; member_package = 'on'
        license = $licOk; expected_lyric_lines = 4
    }
    foreach ($k in $overDefaults.Keys) { $d[$k] = $overDefaults[$k] }
    $acct = [ordered]@{ verified = $true; ai_agreement_accepted = $true }
    if ($overAccount) { foreach ($k in $overAccount.Keys) { $acct[$k] = $overAccount[$k] } }
    $obj = [ordered]@{
        artist = 'Tester'
        account = $acct
        defaults = $d
        release = [ordered]@{ unit = $unit; name = 'SmokeEP'; cover = 'cover.jpg'; schedule = 'once'; batch_size = 3 }
        tracks = $cfgTracks
        notes_template = 'note'
    }
    $p = Join-Path $cfgDir $name
    Write-JsonFile $p ($obj | ConvertTo-Json -Depth 8)
    return $p
}

$goodCfgPath = New-Cfg 'good.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath),
    (New-Track 'Track02' $moodOk $sceneOk ''),
    (New-Track 'Track03' $moodOk $sceneOk '')
) 'ep'
& (Join-Path $scripts 'check-config.ps1') -Config $goodCfgPath | Out-Null
Check 'check-config exits 0 on a filled config' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"

# The label is the user's call. Not tagging AI must stay a first-class path, so a
# non-AI config has to pass even when the account never accepted the AI agreement.
$nonAiCfgPath = New-Cfg 'non-ai.json' @{ ai_work = $false; ai_tool = '' } @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single' @{ ai_agreement_accepted = $false }
$nonAiOut = & (Join-Path $scripts 'check-config.ps1') -Config $nonAiCfgPath 2>&1
Check 'check-config exits 0 on a non-AI config with no AI agreement' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'check-config says the AI agreement is not involved' (($nonAiOut -join "`n") -match 'AI agreement is not involved') 'no not-involved line'

$noAgreeCfgPath = New-Cfg 'ai-no-agreement.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single' @{ ai_agreement_accepted = $false }
$noAgreeOut = & (Join-Path $scripts 'check-config.ps1') -Config $noAgreeCfgPath 2>&1
Check 'check-config exits 2 on ai_work=true without the AI agreement' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'check-config offers both ways out of that conflict' (($noAgreeOut -join "`n") -match 'accept it or publish as non-AI') 'no conflict hint'

$staleToolCfgPath = New-Cfg 'non-ai-with-tool.json' @{ ai_work = $false; ai_tool = 'Suno' } @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single' @{ ai_agreement_accepted = $false }
$staleToolOut = & (Join-Path $scripts 'check-config.ps1') -Config $staleToolCfgPath 2>&1
Check 'check-config warns when a non-AI config still names a tool' (($staleToolOut -join "`n") -match 'non-AI releases must leave it empty') 'no stale-tool warning'
Check 'check-config still exits 0 on that warning' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"

$singleCfgPath = New-Cfg 'single-two-tracks.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk ''),
    (New-Track 'Track02' $moodOk $sceneOk '')
) 'single'
& (Join-Path $scripts 'check-config.ps1') -Config $singleCfgPath | Out-Null
Check 'check-config exits 2 when single holds 2 tracks' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

$brokenCfgPath = Join-Path $cfgDir 'broken.json'
Write-JsonFile $brokenCfgPath '{"artist":"Tester"'
& (Join-Path $scripts 'check-config.ps1') -Config $brokenCfgPath | Out-Null
Check 'check-config exits 2 on invalid JSON' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

$aliasCfgPath = New-Cfg 'alias.json' @{ language = $langAlias } @(
    (New-Track 'Track01' $moodOk $sceneOk '')
) 'single'
$aliasOut = & (Join-Path $scripts 'check-config.ps1') -Config $aliasCfgPath 2>&1
Check 'check-config exits 2 on a known alias wording' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'check-config names the platform wording' (($aliasOut -join "`n") -match 'platform wording is') 'no alias hint'
# 语种是实测出来的 11 项闭集（2026-12-29），不是「只有国语」：写粤语必须放行，
# 写闭集外的词必须拦下。两条都验，否则收敛成「只认国语」也不会有人发现。
$langClosed = @($enumTbl.fields.language.values)
Check 'language is a closed set of 11 captured values' ($langClosed.Count -eq 11) ("values=" + $langClosed.Count)
Check 'language no longer pretends to be single-value only' ($enumTbl.fields.language.multi -eq $true) 'multi flag lost: 语种 is a multi-select widget'
$yueCfgPath = New-Cfg 'lang-yue.json' @{ language = '粤语' } @(
    (New-Track 'Track01' $moodOk $sceneOk '')
) 'single'
$yueOut = & (Join-Path $scripts 'check-config.ps1') -Config $yueCfgPath 2>&1
Check 'a captured non-default language passes' ($LASTEXITCODE -eq 0) ("exit=$LASTEXITCODE ; " + (($yueOut -join ' ') -replace '\s+', ' ').Substring(0, [Math]::Min(160, (($yueOut -join ' ') -replace '\s+', ' ').Length)))
$fakeCfgPath = New-Cfg 'lang-fake.json' @{ language = '四川话' } @(
    (New-Track 'Track01' $moodOk $sceneOk '')
) 'single'
& (Join-Path $scripts 'check-config.ps1') -Config $fakeCfgPath | Out-Null
Check 'a language outside the captured set is rejected' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
# 专辑类型/版本是 2026-12-30 逐项点开取证的闭集（6 / 5 项）：老手册里的
# 「单曲」「翻唱集」都不在表里，改回来必须能被拦下。
$albumType = @($enumTbl.fields.album_type.values)
Check 'album_type is a closed set of 6 captured values' ($albumType.Count -eq 6) ("values=" + $albumType.Count)
Check 'album_type uses the platform wording Single' ($albumType -contains 'Single') ('values=' + ($albumType -join '/'))
$albumVer = @($enumTbl.fields.album_version.values)
Check 'album_version is a closed set of 5 captured values' ($albumVer.Count -eq 5) ("values=" + $albumVer.Count)
Check 'album_version drops the made-up 翻唱集' (($albumVer -contains '伴奏版') -and -not ($albumVer -contains '翻唱集')) ('values=' + ($albumVer -join '/'))
# 授权卡面跟「是否 AI 作品」走：非AI 三张、AI 两张，老口径「非独家永久授权」只剩别名
$licVals = @($enumTbl.fields.license.values)
Check 'license lists the three non-AI cards' (($licVals.Count -eq 3) -and ($licVals -contains '非独家歌曲授权')) ('values=' + ($licVals -join '/'))
$licAi = @($enumTbl.fields.license.values_ai)
Check 'license carries the two AI cards' (($licAi.Count -eq 2) -and ($licAi -contains '非独家永久授权')) ('values_ai=' + ($licAi -join '/'))
Check 'the old non-AI wording is only an alias' ((-not ($licVals -contains '非独家永久授权')) -and ([string]$enumTbl.fields.license.aliases.'非独家永久授权' -eq '非独家歌曲授权')) 'alias drift'
$albCfgPath = New-Cfg 'album-single.json' @{ album_type = 'Single'; album_version = '伴奏版' } @(
    (New-Track 'Track01' $moodOk $sceneOk '')
) 'single'
& (Join-Path $scripts 'check-config.ps1') -Config $albCfgPath | Out-Null
Check 'captured album type/version pass' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
$albBadPath = New-Cfg 'album-bad.json' @{ album_version = '翻唱集' } @(
    (New-Track 'Track01' $moodOk $sceneOk '')
) 'single'
& (Join-Path $scripts 'check-config.ps1') -Config $albBadPath | Out-Null
Check 'a made-up album version is rejected' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
$moodCfgPath = New-Cfg 'closed-mood.json' @{ expected_lyric_lines = 0 } @(
    (New-Track 'Track01' 'not-a-platform-mood' $sceneOk '')
) 'single'
& (Join-Path $scripts 'check-config.ps1') -Config $moodCfgPath | Out-Null
Check 'check-config exits 2 on a value outside a closed set' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

$lineCfgPath = New-Cfg 'line-count.json' @{ expected_lyric_lines = 5 } @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$lineOut = & (Join-Path $scripts 'check-config.ps1') -Config $lineCfgPath 2>&1
Check 'check-config exits 2 when txt lines != expected' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'check-config reports the real line count' (($lineOut -join "`n") -match 'txt has 4 lyric line') 'no line-count line'

Write-Output '--- 10. build-manifest -Config: promised track must exist ---'
& (Join-Path $scripts 'build-manifest.ps1') -Root $tracksDir -OutDir $relDir -Config $goodCfgPath -Quiet | Out-Null
Check 'build-manifest -Config exits 0 when titles match' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"

$missingCfgPath = New-Cfg 'missing-track.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk ''),
    (New-Track 'Track09' $moodOk $sceneOk '')
) 'ep'
& (Join-Path $scripts 'build-manifest.ps1') -Root $tracksDir -OutDir $relDir -Config $missingCfgPath -Quiet | Out-Null
Check 'build-manifest -Config exits 2 when a promised track is absent' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

Write-Output '--- 11. diff-form: form dump vs config ---'
$dumpGood = Join-Path $cfgDir 'dump-good.json'
$dumpGoodObj = [ordered]@{
    release  = 'SmokeEP'
    saved_at = '2026-01-01T00:00:00'
    fields   = [ordered]@{
        language = $langOk; genre = $genreOk; ai_work = $true; ai_tool = 'Suno'
        song_type = 'original'; version = 'studio'; license = $licOk
        album_type = '专辑'; album_version = '录音室版'; member_package = 'on'
    }
    tracks   = @(
        [ordered]@{ title = 'Track01'; lyric_lines = 4 },
        [ordered]@{ title = 'Track02'; lyric_lines = 4 },
        [ordered]@{ title = 'Track03'; lyric_lines = 4 }
    )
}
Write-JsonFile $dumpGood ($dumpGoodObj | ConvertTo-Json -Depth 6)
& (Join-Path $scripts 'diff-form.ps1') -Dump $dumpGood -Config $goodCfgPath -Manifest $csv | Out-Null
Check 'diff-form exits 0 when the form matches' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"

$dumpBad = Join-Path $cfgDir 'dump-bad.json'
$dumpBadObj = [ordered]@{
    release = 'SmokeEP'
    fields  = [ordered]@{
        language = 'en'; genre = $genreOk; ai_work = $false; ai_tool = ''
        song_type = 'original'; version = 'demo'; license = 'nonexclusive'
        album_type = '专辑'; album_version = '录音室版'; member_package = 'on'
    }
    tracks  = @(
        [ordered]@{ title = 'Track01'; lyric_lines = 9 },
        [ordered]@{ title = 'Track09'; lyric_lines = 4 }
    )
}
Write-JsonFile $dumpBad ($dumpBadObj | ConvertTo-Json -Depth 6)
$diffOut = & (Join-Path $scripts 'diff-form.ps1') -Dump $dumpBad -Config $goodCfgPath -Manifest $csv 2>&1
Check 'diff-form exits 1 on differences' ($LASTEXITCODE -eq 1) "exit=$LASTEXITCODE"
$diffText = $diffOut -join "`n"
Check 'diff-form reports a field mismatch' ($diffText -match 'MISMATCH\s+language') 'no MISMATCH language line'
Check 'diff-form reports a missing track' ($diffText -match 'MISSING\s+track\s+Track02') 'no MISSING Track02 line'
Check 'diff-form reports an extra track' ($diffText -match 'EXTRA\s+track\s+Track09') 'no EXTRA Track09 line'
Check 'diff-form compares lyric line counts' ($diffText -match 'lines:Track01') 'no lyric line diff'

Write-Output '--- 12. to-wav: verdicts, transcoding, guard rails ---'
$fakeFf = Join-Path $here 'fake-ffmpeg.ps1'
$rawDirty = Join-Path $root 'towav-dirty'
New-Item -ItemType Directory -Path $rawDirty -Force | Out-Null
foreach ($n in @('good.m4a', 'hot.m4a', 'quiet.m4a', 'clip.m4a')) {
    [System.IO.File]::WriteAllBytes((Join-Path $rawDirty $n), [byte[]](1..16))
}
$towavOut = & (Join-Path $scripts 'to-wav.ps1') -Root $rawDirty -OutDir $rawDirty -Ffmpeg $fakeFf 2>&1
$towavText = $towavOut -join "`n"
Check 'to-wav exits 1 when some files are out of tolerance' ($LASTEXITCODE -eq 1) "exit=$LASTEXITCODE"
Check 'to-wav flags HOT' ($towavText -match 'HOT') 'no HOT verdict'
Check 'to-wav flags LOUDNESS' ($towavText -match 'LOUDNESS') 'no LOUDNESS verdict'
Check 'to-wav flags CLIPPED' ($towavText -match 'CLIPPED') 'no CLIPPED verdict'
Check 'to-wav writes wav into a per-track folder' ((Test-Path -LiteralPath (Join-Path $rawDirty 'good\good.wav'))) 'good\good.wav missing'

$rawClean = Join-Path $root 'towav-clean'
New-Item -ItemType Directory -Path $rawClean -Force | Out-Null
[System.IO.File]::WriteAllBytes((Join-Path $rawClean 'good.m4a'), [byte[]](1..16))
& (Join-Path $scripts 'to-wav.ps1') -Root $rawClean -OutDir $rawClean -Ffmpeg $fakeFf -Quiet | Out-Null
Check 'to-wav exits 0 when everything is in tolerance' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"

$rawDry = Join-Path $root 'towav-dry'
New-Item -ItemType Directory -Path $rawDry -Force | Out-Null
[System.IO.File]::WriteAllBytes((Join-Path $rawDry 'good.m4a'), [byte[]](1..16))
& (Join-Path $scripts 'to-wav.ps1') -Root $rawDry -OutDir $rawDry -Ffmpeg $fakeFf -DryRun -Quiet | Out-Null
Check 'to-wav -DryRun writes nothing' (-not (Test-Path -LiteralPath (Join-Path $rawDry 'good\good.wav'))) 'wav created in dry run'

& (Join-Path $scripts 'to-wav.ps1') -Root $rawClean -OutDir $rawClean -Ffmpeg 'C:\nope\ffmpeg.exe' -Quiet | Out-Null
Check 'to-wav exits 2 when ffmpeg is missing' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

# a first run must not die on a folder that does not exist yet
$rawNew = Join-Path $root 'towav-newdir'
$outNew = Join-Path $root 'towav-out-new'
New-Item -ItemType Directory -Path $rawNew -Force | Out-Null
[System.IO.File]::WriteAllBytes((Join-Path $rawNew 'good.m4a'), [byte[]](1..16))
$newOut = & (Join-Path $scripts 'to-wav.ps1') -Root $rawNew -OutDir $outNew -Ffmpeg $fakeFf 2>&1
Check 'to-wav creates a missing -OutDir' ((Test-Path -LiteralPath (Join-Path $outNew 'good\good.wav'))) 'OutDir was not created'
Check 'to-wav says it created the -OutDir' ((($newOut -join "`n") -match 'created just now')) 'no created note'

# -Flat is the escape hatch for throwaway listening copies; the release tree
# keeps the folder form so build-manifest and the upload hand-off agree.
$flatDir = Join-Path $root 'towav-flat'
& (Join-Path $scripts 'to-wav.ps1') -Root $rawNew -OutDir $flatDir -Flat -Ffmpeg $fakeFf -Quiet | Out-Null
Check 'to-wav -Flat writes beside the folder, not inside it' ((Test-Path -LiteralPath (Join-Path $flatDir 'good.wav'))) 'flat wav missing'

Write-Output '--- 13. tokens.json drives the lyric header parser ---'
$tokensPath = Join-Path $repo 'assets\tokens.json'
$tokensOk = Test-Path -LiteralPath $tokensPath
Check 'assets/tokens.json exists' $tokensOk 'missing tokens.json'
if ($tokensOk) {
    $tk = Get-Content -LiteralPath $tokensPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $tokDir = Join-Path $root 'tok'
    $tokTrack = Join-Path $tokDir 'Tok01'
    New-Item -ItemType Directory -Path $tokTrack -Force | Out-Null
    $labelTitle = [string]$tk.lyric_labels.title
    $colon = [string]$tk.colon_fullwidth
    $body = @(
        ($labelTitle + $colon + 'ParsedTitle')
        'BPM: 92'
        ''
        'line one'
        'line two'
    ) -join "`n"
    [System.IO.File]::WriteAllText((Join-Path $tokTrack 'Tok01.txt'), $body, $utf8NoBom)
    [System.IO.File]::WriteAllBytes((Join-Path $tokTrack 'Tok01.wav'), [byte[]](1..64))
    & (Join-Path $scripts 'build-manifest.ps1') -Root $tokDir -Quiet | Out-Null
    $tokManifest = Get-Content -LiteralPath (Join-Path $tokDir 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Check 'tokens.json: Chinese header parsed into the title' ([string]$tokManifest.Title -eq 'ParsedTitle') ("got title=" + $tokManifest.Title)
    Check 'tokens.json: BPM still read' ([string]$tokManifest.BPM -eq '92') ("got BPM=" + $tokManifest.BPM)
}

Write-Output '--- 14. placeholders beyond <THIS>, duplicate rows ---'
# dai deng lu que ren: a note to self someone types while waiting for the account
$noteToSelf = [string]([char]0x5F85 + [char]0x767B + [char]0x5F55 + [char]0x786E + [char]0x8BA4)
$noteCfgPath = New-Cfg 'note-to-self.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$noteObj = [System.IO.File]::ReadAllText($noteCfgPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$noteObj.artist = $noteToSelf
Write-JsonFile $noteCfgPath ($noteObj | ConvertTo-Json -Depth 8)
$noteOut = & (Join-Path $scripts 'check-config.ps1') -Config $noteCfgPath 2>&1
Check 'check-config exits 2 on a note-to-self placeholder' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'check-config calls it a placeholder' ((($noteOut -join "`n") -match 'still a placeholder')) 'not reported as placeholder'

$goodOut = & (Join-Path $scripts 'check-config.ps1') -Config $goodCfgPath 2>&1
$goodLines = @($goodOut | Where-Object { $_ -match '^OK\s+defaults\.language' })
Check 'check-config prints each default field once' ($goodLines.Count -eq 1) ("language rows=" + $goodLines.Count)

Write-Output '--- 15. install completeness ---'
$manifestScript = Join-Path $scripts 'install-manifest.ps1'
Check 'scripts/install-manifest.ps1 exists' (Test-Path -LiteralPath $manifestScript) 'missing'
& (Join-Path $scripts 'install-manifest.ps1') -Quiet | Out-Null
Check 'install-manifest verifies the shipped tree' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"

$fakeRepo = Join-Path $root 'fake-install'
New-Item -ItemType Directory -Path (Join-Path $fakeRepo 'assets') -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $repo 'assets\install-manifest.json') -Destination (Join-Path $fakeRepo 'assets\install-manifest.json')
& (Join-Path $scripts 'install-manifest.ps1') -RepoRoot $fakeRepo -Quiet | Out-Null
Check 'install-manifest exits 2 on a half-extracted copy' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

# A retried extract over an old folder leaves strays; that must be called out,
# not waved through as "local junk".
$strayRepo = Join-Path $root 'stray-install'
robocopy $repo $strayRepo /E /XD '.git' '.claude' '__pycache__' 'releases' 'cache' /XF '*.zip' /NFL /NDL /NJH /NJS /NP | Out-Null
Set-Content -LiteralPath (Join-Path $strayRepo 'references\old-leftover.md') -Value 'x'
$strayOut = & (Join-Path $scripts 'install-manifest.ps1') -RepoRoot $strayRepo 2>&1
Check 'install-manifest flags leftovers from an interrupted extract' (($strayOut -join "`n") -match 'unexpected file') 'no unexpected-file warning'



Write-Output '--- 16. cover origin is the user choice, and it is recorded ---'
# Both routes are legal; what the script refuses is a value outside the two,
# because then the handoff cannot say where the image came from.
$coverAiCfg = New-Cfg 'cover-ai.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$caiObj = [System.IO.File]::ReadAllText($coverAiCfg, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$caiObj.release | Add-Member -NotePropertyName cover_source -NotePropertyValue 'ai' -Force
Write-JsonFile $coverAiCfg ($caiObj | ConvertTo-Json -Depth 8)
$coverAiOut = & (Join-Path $scripts 'check-config.ps1') -Config $coverAiCfg 2>&1
Check 'check-config accepts an AI-generated cover' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'check-config asks for the cover generator when cover_source=ai' ((($coverAiOut -join "`n") -match 'name the generator')) 'no generator hint'

$coverUserCfg = New-Cfg 'cover-user.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$cusObj = [System.IO.File]::ReadAllText($coverUserCfg, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$cusObj.release | Add-Member -NotePropertyName cover_source -NotePropertyValue 'user' -Force
Write-JsonFile $coverUserCfg ($cusObj | ConvertTo-Json -Depth 8)
& (Join-Path $scripts 'check-config.ps1') -Config $coverUserCfg | Out-Null
Check 'check-config accepts a user-supplied cover' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"

$coverBadCfg = New-Cfg 'cover-bad.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$cbadObj = [System.IO.File]::ReadAllText($coverBadCfg, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$cbadObj.release | Add-Member -NotePropertyName cover_source -NotePropertyValue 'stock' -Force
Write-JsonFile $coverBadCfg ($cbadObj | ConvertTo-Json -Depth 8)
& (Join-Path $scripts 'check-config.ps1') -Config $coverBadCfg | Out-Null
Check 'check-config rejects a cover_source outside ai / user' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

Write-Output '--- 17. AI tool is the user choice, not the preselected default ---'
# The form preselects the last used tool; a name outside the captured options is
# legal (it goes through "other" + free text), so it must warn, never block.
$toolCfg = New-Cfg 'ai-tool-custom.json' @{ ai_tool = 'NoSuchTool' } @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$toolOut = & (Join-Path $scripts 'check-config.ps1') -Config $toolCfg 2>&1
Check 'check-config accepts an AI tool outside the captured options' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'check-config tells the user to use other + free text' ((($toolOut -join "`n") -match "other' \+ this free-text name")) 'no other+free-text hint'

$toolKnownCfg = New-Cfg 'ai-tool-known.json' @{ ai_tool = [string]$enumTbl.fields.ai_tool.values[0] } @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$toolKnownOut = & (Join-Path $scripts 'check-config.ps1') -Config $toolKnownCfg 2>&1
Check 'check-config stays quiet when the tool is a captured option' (-not (($toolKnownOut -join "`n") -match 'outside the captured options')) 'unexpected list warning'

# Recording the route is what turns a warning into a checked decision: the same
# unknown name with ai_tool_mode=custom is the intended path, not a mistake.
$toolModeCfg = New-Cfg 'ai-tool-mode-custom.json' @{ ai_tool = 'NoSuchTool'; ai_tool_mode = 'custom' } @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$toolModeOut = & (Join-Path $scripts 'check-config.ps1') -Config $toolModeCfg 2>&1
Check 'ai_tool_mode=custom accepts an unknown tool without a warning' ((-not (($toolModeOut -join "`n") -match 'outside the captured options')) -and ($LASTEXITCODE -eq 0)) "exit=$LASTEXITCODE"

$toolModeBadCfg = New-Cfg 'ai-tool-mode-bad.json' @{ ai_tool = 'NoSuchTool'; ai_tool_mode = 'enum' } @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
& (Join-Path $scripts 'check-config.ps1') -Config $toolModeBadCfg | Out-Null
Check 'ai_tool_mode=enum rejects an unknown tool' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

Write-Output '--- 19. tag caps and multi-genre come from platform-enums.json ---'
$moodVals = @($enumTbl.fields.mood.values | ForEach-Object { [string]$_ })
$tooManyCfg = New-Cfg 'mood-too-many.json' @{} @(
    [ordered]@{ title = 'Track01'; mood = @($moodVals[0], $moodVals[1], $moodVals[2], $moodVals[3]); scene = @($sceneOk) }
) 'single'
$tooManyOut = & (Join-Path $scripts 'check-config.ps1') -Config $tooManyCfg 2>&1
Check 'check-config exits 2 on 4 moods' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'check-config names the mood cap' ((($tooManyOut -join "`n") -match 'at most 3')) 'no cap message'

$threeCfg = New-Cfg 'mood-three.json' @{} @(
    [ordered]@{ title = 'Track01'; mood = @($moodVals[0], $moodVals[1], $moodVals[2]); scene = @($sceneOk) }
) 'single'
& (Join-Path $scripts 'check-config.ps1') -Config $threeCfg | Out-Null
Check 'check-config accepts 3 moods' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"

$twoGenre = @($enumTbl.fields.genre.values | ForEach-Object { [string]$_ })
$genre2Cfg = New-Cfg 'genre-two.json' @{ genre = ($twoGenre[0] + [char]0x3001 + $twoGenre[1]) } @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
& (Join-Path $scripts 'check-config.ps1') -Config $genre2Cfg | Out-Null
Check 'check-config accepts two genres written with the ideographic comma' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"

$genre3Cfg = New-Cfg 'genre-three.json' @{ genre = ($genreOk + ' / 民谣 / ' + $twoGenre[2]) } @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
& (Join-Path $scripts 'check-config.ps1') -Config $genre3Cfg | Out-Null
Check 'check-config rejects three genres' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

Write-Output '--- 20. prune-workdir: dry run by default, never touches tracks ---'
$rel = Join-Path $root 'prune-release'
$trackDir = Join-Path $rel 'tracks\Song01'
New-Item -ItemType Directory -Path $trackDir -Force | Out-Null
[System.IO.File]::WriteAllBytes((Join-Path $trackDir 'Song01.wav'), [byte[]](1..64))
[System.IO.File]::WriteAllText((Join-Path $trackDir 'Song01.txt'), 'x', $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $rel 'cover.jpg'), 'img', $utf8NoBom)
New-Item -ItemType Directory -Path (Join-Path $rel '_raw') -Force | Out-Null
[System.IO.File]::WriteAllBytes((Join-Path $rel '_raw\Song01.m4a'), [byte[]](1..32))
New-Item -ItemType Directory -Path (Join-Path $rel '_batch-01') -Force | Out-Null
[System.IO.File]::WriteAllText((Join-Path $rel '_batch-01\form.tmp'), 't', $utf8NoBom)
New-Item -ItemType Directory -Path (Join-Path $rel 'emptycorner') -Force | Out-Null

$pruneDry = & (Join-Path $scripts 'prune-workdir.ps1') -Release $rel 2>&1
Check 'prune-workdir defaults to a dry run' (($pruneDry -join "`n") -match 'DRY RUN') 'no dry-run notice'
Check 'prune-workdir dry run keeps _raw' (Test-Path -LiteralPath (Join-Path $rel '_raw\Song01.m4a')) '_raw was deleted'
Check 'prune-workdir dry run lists the empty folder' (($pruneDry -join "`n") -match 'emptycorner') 'empty folder not listed'

& (Join-Path $scripts 'prune-workdir.ps1') -Release $rel -Apply | Out-Null
Check 'prune-workdir -Apply without -Yes refuses' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'refusal deleted nothing' (Test-Path -LiteralPath (Join-Path $rel '_raw\Song01.m4a')) '_raw was deleted without -Yes'

& (Join-Path $scripts 'prune-workdir.ps1') -Release $rel -Apply -Yes -Quiet | Out-Null
Check 'prune-workdir -Apply -Yes exits 0' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'prune-workdir removed _raw' (-not (Test-Path -LiteralPath (Join-Path $rel '_raw'))) '_raw still there'
Check 'prune-workdir removed the batch folder' (-not (Test-Path -LiteralPath (Join-Path $rel '_batch-01'))) '_batch-01 still there'
Check 'prune-workdir kept the track wav' (Test-Path -LiteralPath (Join-Path $trackDir 'Song01.wav')) 'track wav deleted'
Check 'prune-workdir kept the cover' (Test-Path -LiteralPath (Join-Path $rel 'cover.jpg')) 'cover deleted'

$noWav = Join-Path $root 'prune-empty'
New-Item -ItemType Directory -Path (Join-Path $noWav 'tracks') -Force | Out-Null
& (Join-Path $scripts 'prune-workdir.ps1') -Release $noWav -Apply -Yes | Out-Null
Check 'prune-workdir refuses a release with no wav' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

Write-Output '--- 22. optional fields are a per-field user decision: ai / custom / blank ---'
# Every optional field is the user's call. The script's job is only to make sure
# the recorded decision is executable: a mode exists, the mode is allowed for that
# field type, and a value is present exactly when the mode needs one.
$optCfg = New-Cfg 'optional-ok.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$optObj = [System.IO.File]::ReadAllText($optCfg, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$optObj | Add-Member -NotePropertyName optional -NotePropertyValue ([pscustomobject]@{
    producer_note = [pscustomobject]@{ mode = 'ai' }
    alias         = [pscustomobject]@{ mode = 'custom'; value = 'AliasOne' }
    campaign      = [pscustomobject]@{ mode = 'blank' }
}) -Force
Write-JsonFile $optCfg ($optObj | ConvertTo-Json -Depth 8)
$optOut = & (Join-Path $scripts 'check-config.ps1') -Config $optCfg 2>&1
Check 'check-config accepts ai / custom / blank' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'check-config records the ai draft as pending user approval' ((($optOut -join "`n") -match 'user approves')) 'no ai-approval row'
Check 'check-config echoes the custom value' ((($optOut -join "`n") -match 'AliasOne')) 'custom value not echoed'

function New-OptCfg([string]$name, [object]$block) {
    $p = New-Cfg $name @{} @( (New-Track 'Track01' $moodOk $sceneOk $lyrPath) ) 'single'
    $o = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    $o | Add-Member -NotePropertyName optional -NotePropertyValue $block -Force
    Write-JsonFile $p ($o | ConvertTo-Json -Depth 8)
    return $p
}

$optBadMode = New-OptCfg 'optional-bad-mode.json' ([pscustomobject]@{ producer_note = [pscustomobject]@{ mode = 'auto' } })
$optBadModeOut = & (Join-Path $scripts 'check-config.ps1') -Config $optBadMode 2>&1
Check 'check-config rejects an unknown mode' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'unknown mode error lists the three legal modes' ((($optBadModeOut -join "`n") -match 'ai / custom / blank')) 'no mode list'

$optNoValue = New-OptCfg 'optional-no-value.json' ([pscustomobject]@{ alias = [pscustomobject]@{ mode = 'custom' } })
$optNoValueOut = & (Join-Path $scripts 'check-config.ps1') -Config $optNoValue 2>&1
Check 'check-config rejects custom without a value' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

$optFileAi = New-OptCfg 'optional-file-ai.json' ([pscustomobject]@{ originality_proof = [pscustomobject]@{ mode = 'ai' } })
$optFileAiOut = & (Join-Path $scripts 'check-config.ps1') -Config $optFileAi 2>&1
Check 'check-config rejects ai for a file field' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'file-field rejection names the allowed modes' ((($optFileAiOut -join "`n") -match "not allowed for file")) 'no per-type rejection'

$optChoiceAi = New-OptCfg 'optional-choice-ai.json' ([pscustomobject]@{ campaign = [pscustomobject]@{ mode = 'ai' } })
& (Join-Path $scripts 'check-config.ps1') -Config $optChoiceAi | Out-Null
Check 'check-config rejects ai for a platform choice (campaign)' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

$optBlankValue = New-OptCfg 'optional-blank-value.json' ([pscustomobject]@{ material = [pscustomobject]@{ mode = 'blank'; value = 'x.jpg' } })
$optBlankValueOut = & (Join-Path $scripts 'check-config.ps1') -Config $optBlankValue 2>&1
Check 'check-config warns when blank carries a value' (($LASTEXITCODE -eq 0) -and (($optBlankValueOut -join "`n") -match 'mode=blank but a value is set')) "exit=$LASTEXITCODE"

$optUnknown = New-OptCfg 'optional-unknown.json' ([pscustomobject]@{ theme_song = [pscustomobject]@{ mode = 'blank' } })
$optUnknownOut = & (Join-Path $scripts 'check-config.ps1') -Config $optUnknown 2>&1
Check 'check-config warns on a field it has not captured' (($LASTEXITCODE -eq 0) -and (($optUnknownOut -join "`n") -match 'not a captured platform field')) "exit=$LASTEXITCODE"

$optMissing = New-Cfg 'optional-missing.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$optMissingOut = & (Join-Path $scripts 'check-config.ps1') -Config $optMissing 2>&1
Check 'check-config asks once when the whole optional block is absent' (($LASTEXITCODE -eq 0) -and (($optMissingOut -join "`n") -match 'no block: every optional field will be left blank')) "exit=$LASTEXITCODE"

$enumOptText = [System.IO.File]::ReadAllText((Join-Path $repo 'assets\platform-enums.json'), [System.Text.Encoding]::UTF8)
Check 'platform-enums registers the optional field set' ($enumOptText -match 'optional_fields') 'no optional_fields in platform-enums.json'
$profText = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
Check 'profile.md documents the three modes' (($profText -match '## §2\.5')) 'no §2.5 section'

Write-Output '--- 24. performer name is keep / custom, not a silent default ---'
$amCfg = New-Cfg 'artist-keep.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$amObj = [System.IO.File]::ReadAllText($amCfg, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$amObj.defaults | Add-Member -NotePropertyName artist_mode -NotePropertyValue 'keep' -Force
Write-JsonFile $amCfg ($amObj | ConvertTo-Json -Depth 8)
$amOut = & (Join-Path $scripts 'check-config.ps1') -Config $amCfg 2>&1
Check 'check-config accepts artist_mode=keep' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'keep is spelled out as leave-untouched' ((($amOut -join "`n") -match 'leave the pre-filled performer name untouched')) 'no keep row'

$amCustomCfg = New-Cfg 'artist-custom.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$amcObj = [System.IO.File]::ReadAllText($amCustomCfg, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$amcObj.defaults | Add-Member -NotePropertyName artist_mode -NotePropertyValue 'custom' -Force
Write-JsonFile $amCustomCfg ($amcObj | ConvertTo-Json -Depth 8)
$amcOut = & (Join-Path $scripts 'check-config.ps1') -Config $amCustomCfg 2>&1
Check 'custom without a name is rejected' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'the rejection says the name is required' ((($amcOut -join "`n") -match 'artist_mode=custom needs a name')) 'no custom-name error'

$amBadCfg = New-Cfg 'artist-bad.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$ambObj = [System.IO.File]::ReadAllText($amBadCfg, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$ambObj.defaults | Add-Member -NotePropertyName artist_mode -NotePropertyValue 'rename' -Force
Write-JsonFile $amBadCfg ($ambObj | ConvertTo-Json -Depth 8)
& (Join-Path $scripts 'check-config.ps1') -Config $amBadCfg | Out-Null
Check 'an unknown artist_mode is rejected' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"

$profAm = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
Check 'profile asks the performer question with the two options' (($profAm -match 'artist_mode') -and ($profAm -match '平台的音乐人名称') -and ($profAm -match '自定义')) 'no artist_mode question'
$flowAm = [System.IO.File]::ReadAllText((Join-Path $repo 'references\workflow.md'), [System.Text.Encoding]::UTF8)
Check 'workflow treats listening checks as opt-in' ($flowAm -match '听校：默认不做') 'no opt-in listening rule'
$packAm = [System.IO.File]::ReadAllText((Join-Path $repo 'references\qa-and-packaging.md'), [System.Text.Encoding]::UTF8)
Check 'packaging doc names zip as the default' ($packAm -match '<RELEASE>\.zip') 'no zip default in qa doc'

Write-Output '--- 25. the real musician entry URL stays in the docs ---'
$play = [System.IO.File]::ReadAllText((Join-Path $repo 'references\upload-playbook.md'), [System.Text.Encoding]::UTF8)
Check 'upload-playbook records the verified entry URL' ($play -match 'music\.163\.com/musician/artist/home') 'no verified entry URL'
Check 'upload-playbook warns that /st/ is a 404' ($play -match '/st/musician/artist/home') 'no /st/ warning'
$stBad = [string]([char]0x0034 + [char]0x0030 + [char]0x0034)
Check 'upload-playbook says 404 is a URL mistake, not a missing account' (($play -match $stBad) -and ($play -match 'URL')) 'no 404 rule'
$pit = [System.IO.File]::ReadAllText((Join-Path $repo 'references\pitfalls.md'), [System.Text.Encoding]::UTF8)
Check 'pitfalls lists the 404 entry trap' (($pit -match '/st/') -and ($pit -match 'artist/home')) 'no pitfall row'
Check 'the entry rule says judge by page elements' ($play -match '发布作品') 'no element-based judgement'

Write-Output '--- 26. the input channel is the user choice, and it is enforced ---'
function New-AutoCfg([string]$name, [string]$mode) {
    $p = New-Cfg $name @{} @( (New-Track 'Track01' $moodOk $sceneOk $lyrPath) ) 'single'
    $o = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    $o | Add-Member -NotePropertyName automation -NotePropertyValue ([pscustomobject]@{ input = $mode }) -Force
    Write-JsonFile $p ($o | ConvertTo-Json -Depth 8)
    return $p
}

$autoCtl = New-AutoCfg 'automation-controls.json' 'controls'
$autoCtlOut = & (Join-Path $scripts 'check-config.ps1') -Config $autoCtl 2>&1
Check 'check-config accepts controls' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'controls is described as no pointer clicks' ((($autoCtlOut -join "`n") -match 'no pointer clicks')) 'no controls description'

$autoPtr = New-AutoCfg 'automation-pointer.json' 'pointer'
$autoPtrOut = & (Join-Path $scripts 'check-config.ps1') -Config $autoPtr 2>&1
Check 'check-config accepts pointer' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'pointer mode demands a read-back after every click' ((($autoPtrOut -join "`n") -match 'followed by reading the control value')) 'no read-back rule'

$autoCdp = New-AutoCfg 'automation-cdp.json' 'cdp'
$autoCdpOut = & (Join-Path $scripts 'check-config.ps1') -Config $autoCdp 2>&1
Check 'check-config accepts cdp' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
Check 'cdp mode asks for a debugging port' ((($autoCdpOut -join "`n") -match 'debugging port')) 'no port caveat'

$autoBad = New-AutoCfg 'automation-bad.json' 'mouse'
$autoBadOut = & (Join-Path $scripts 'check-config.ps1') -Config $autoBad 2>&1
Check 'an unknown input channel is rejected' ($LASTEXITCODE -eq 2) "exit=$LASTEXITCODE"
Check 'the rejection lists the three channels' ((($autoBadOut -join "`n") -match 'controls / pointer / cdp')) 'no channel list'

$autoNone = New-Cfg 'automation-missing.json' @{} @(
    (New-Track 'Track01' $moodOk $sceneOk $lyrPath)
) 'single'
$autoNoneOut = & (Join-Path $scripts 'check-config.ps1') -Config $autoNone 2>&1
Check 'a missing automation block only warns and tells the agent to ask' (($LASTEXITCODE -eq 0) -and (($autoNoneOut -join "`n") -match 'ask the user')) "exit=$LASTEXITCODE"

$hostTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'references\host-control.md'), [System.Text.Encoding]::UTF8)
Check 'host-control documents the four channels' (($hostTxt -match 'automation\.input') -and ($hostTxt -match 'performSecondaryAction')) 'no channel section'
Check 'host-control forbids silent upgrades' ($hostTxt -match '不许自己悄悄升级') 'no silent-upgrade rule'
$profAuto = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
Check 'profile records the input channel as a user choice' ($profAuto -match 'automation\.input') 'no automation row in profile'

if (-not $Keep) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }

Write-Output '--- 18. host capability doc is shipped and linked ---'
$hostDoc = Join-Path $repo 'references\host-control.md'
Check 'references/host-control.md exists' (Test-Path -LiteralPath $hostDoc) 'missing host-control.md'
if (Test-Path -LiteralPath $hostDoc) {
    $hd = [System.IO.File]::ReadAllText($hostDoc, [System.Text.Encoding]::UTF8)
    $shotWord = [string]([char]0x622A + [char]0x5C4F)                                   # screenshot
    $dlgWord = [string]([char]0x6587 + [char]0x4EF6 + [char]0x5BF9 + [char]0x8BDD + [char]0x6846)  # file dialog
    Check 'host-control covers the three capability checks' (($hd -match $shotWord) -and ($hd -match $dlgWord)) 'missing screenshot or file-dialog rule'
}
$skillText = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL.md points at host-control.md' ($skillText -match 'host-control\.md') 'no link from SKILL.md'

Write-Output '--- 21. real-machine findings stay in the docs ---'
$uiText = [System.IO.File]::ReadAllText((Join-Path $repo 'references\ui-automation-notes.md'), [System.Text.Encoding]::UTF8)
$fieldText = [System.IO.File]::ReadAllText((Join-Path $repo 'references\field-spec.md'), [System.Text.Encoding]::UTF8)
Check 'ui-notes teach secondary actions for dropdowns and radios' ($uiText -match 'performSecondaryAction') 'no secondary-action rule'
$pct = [string]([char]0x0033 + [char]0x0030 + [char]0x0025)
Check 'ui-notes warn that 30% is copy, not progress' (($uiText -match $pct) -and ($uiText -match '1:55')) 'no 30% / duration rule'
Check 'ui-notes cover the modal error window greying the dialog' ($uiText -match 'INPUT_FOCUS_CHANGED') 'no error-window rule'
$thirteen = [string]([char]0x0031 + [char]0x0033)
Check 'field-spec says the optional set is 13+ items' ($fieldText -match $thirteen) 'no 13+ note'
Check 'SKILL mentions prune-workdir in the script map' ($skillText -match 'prune-workdir') 'no prune-workdir in SKILL.md'

Write-Output '--- 27. AI label vs AI tool is asked as two questions, options in fixed order ---'
$enumTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'assets\platform-enums.json'), [System.Text.Encoding]::UTF8)
$enumObj = $enumTxt | ConvertFrom-Json
$aiBlock = $enumObj.fields.ai_tool
Check 'ai_tool declares a choice_order' ($null -ne $aiBlock.choice_order) 'no choice_order on ai_tool'
if ($null -ne $aiBlock.choice_order) {
    Check 'choice_order starts with the current tool' ($aiBlock.choice_order[0] -eq 'current') "first=$($aiBlock.choice_order[0])"
    Check 'choice_order ends with other' ($aiBlock.choice_order[-1] -eq 'other') "last=$($aiBlock.choice_order[-1])"
    Check 'choice_order has the three segments' ($aiBlock.choice_order.Count -eq 3) "count=$($aiBlock.choice_order.Count)"
}
$curTool = -join @([char]0x5F53, [char]0x524D, [char]0x7528, [char]0x7684, [char]0x5DE5, [char]0x5177)   # current tool
$labelQ  = -join @([char]0x6807, [char]0x4E0D, [char]0x6807)                                        # label-or-not
$skillTxt2 = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
$profTxt2  = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
$pbTxt     = [System.IO.File]::ReadAllText((Join-Path $repo 'references\upload-playbook.md'), [System.Text.Encoding]::UTF8)
$qsTxt     = [System.IO.File]::ReadAllText((Join-Path $repo 'QUICKSTART-single.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL asks label-or-not separately from the tool' (($skillTxt2 -match $labelQ) -and ($skillTxt2 -match $curTool)) 'SKILL.md still merges the two questions'
Check 'profile puts the current tool first' (($profTxt2 -match $curTool) -and ($profTxt2 -match $labelQ)) 'profile.md lacks the ordering'
Check 'upload-playbook states the two questions' (($pbTxt -match $curTool) -and ($pbTxt -match $labelQ)) 'playbook lacks the two-question rule'
Check 'quickstart lists current tool first' (($qsTxt -match $curTool) -and ($qsTxt -match $labelQ)) 'quickstart lacks the ordering'
$fieldTxt2 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\field-spec.md'), [System.Text.Encoding]::UTF8)
Check 'field-spec spells out the three-part option order' (($fieldTxt2 -match $curTool) -and ($fieldTxt2 -match 'ai_work')) 'field-spec row not updated'

Write-Output '--- 28. pass-through: native wav is copied, never transcoded ---'
function New-TestWav([string]$path, [int]$rate, [int]$ch, [int]$sec) {
    $bits = 16
    $blockAlign = $ch * 2
    $n = $rate * $sec * $blockAlign
    $bytes = New-Object byte[] $n
    for ($i = 0; $i -lt $n; $i += 2) {
        $v = [int16]([math]::Sin(2 * [math]::PI * 440 * ($i / $blockAlign) / $rate) * 8000)
        $b = [BitConverter]::GetBytes($v)
        $bytes[$i] = $b[0]
        $bytes[$i + 1] = $b[1]
    }
    $fs = [System.IO.File]::Create($path)
    $bw = New-Object System.IO.BinaryWriter($fs)
    $bw.Write([System.Text.Encoding]::ASCII.GetBytes('RIFF'))
    $bw.Write([int32](36 + $n))
    $bw.Write([System.Text.Encoding]::ASCII.GetBytes('WAVE'))
    $bw.Write([System.Text.Encoding]::ASCII.GetBytes('fmt '))
    $bw.Write([int32]16)
    $bw.Write([int16]1)
    $bw.Write([int16]$ch)
    $bw.Write([int32]$rate)
    $bw.Write([int32]($rate * $blockAlign))
    $bw.Write([int16]$blockAlign)
    $bw.Write([int16]$bits)
    $bw.Write([System.Text.Encoding]::ASCII.GetBytes('data'))
    $bw.Write([int32]$n)
    $bw.Write($bytes)
    $bw.Flush()
    $fs.Dispose()
}

$ptRoot = Join-Path $root 'pt'
$ptRaw = Join-Path $ptRoot '_raw'
New-Item -ItemType Directory -Path $ptRaw -Force | Out-Null
$goodWav = Join-Path $ptRaw 'Good.wav'
New-TestWav -path $goodWav -rate 44100 -ch 2 -sec 2
$ptOut = Join-Path $ptRoot 'tracks'
$ptLog = (& (Join-Path $scripts 'to-wav.ps1') -Root $ptRaw -OutDir $ptOut -PassThrough -Ffmpeg 'C:\no-such\ffmpeg.exe' 2>&1 | Out-String)
$ptCode = $LASTEXITCODE
Check 'pass-through exits 0 on a compliant wav' ($ptCode -eq 0) "exit=$ptCode"
$ptDst = Join-Path $ptOut 'Good\Good.wav'
Check 'pass-through writes <TITLE>\<TITLE>.wav' (Test-Path -LiteralPath $ptDst) 'destination missing'
if (Test-Path -LiteralPath $ptDst) {
    $h1 = (Get-FileHash -LiteralPath $goodWav).Hash
    $h2 = (Get-FileHash -LiteralPath $ptDst).Hash
    Check 'pass-through copies the bytes unchanged' ($h1 -eq $h2) 'hash differs (re-encoded?)'
}
Check 'pass-through never touches ffmpeg' ($ptLog -notmatch 'ffmpeg not found') 'script demanded ffmpeg'
Check 'pass-through says loudness was not measured' ($ptLog -match 'loudness NOT measured') 'no loudness caveat'

$offRaw = Join-Path $ptRoot '_off'
New-Item -ItemType Directory -Path $offRaw -Force | Out-Null
New-TestWav -path (Join-Path $offRaw 'Off.wav') -rate 22050 -ch 1 -sec 2
$offLog = (& (Join-Path $scripts 'to-wav.ps1') -Root $offRaw -OutDir (Join-Path $ptRoot 'off_out') -PassThrough 2>&1 | Out-String)
$offCode = $LASTEXITCODE
Check 'pass-through flags an off-spec wav' (($offCode -eq 1) -and ($offLog -match 'RATE')) "exit=$offCode"

$mixRaw = Join-Path $ptRoot '_mix'
New-Item -ItemType Directory -Path $mixRaw -Force | Out-Null
New-TestWav -path (Join-Path $mixRaw 'Good.wav') -rate 44100 -ch 2 -sec 2
Set-Content -LiteralPath (Join-Path $mixRaw 'Song.mp3') -Value 'not really audio' -Encoding ascii
$mixLog = (& (Join-Path $scripts 'to-wav.ps1') -Root $mixRaw -OutDir (Join-Path $ptRoot 'mix_out') -PassThrough 2>&1 | Out-String)
$mixCode = $LASTEXITCODE
Check 'pass-through rejects a lossy source instead of pretending' (($mixCode -eq 2) -and ($mixLog -match 'cannot pass through')) "exit=$mixCode"

$shortLog = (& (Join-Path $scripts 'to-wav.ps1') -Root $ptRaw -OutDir (Join-Path $ptRoot 'short_out') -PassThrough -MinSeconds 90 2>&1 | Out-String)
Check 'pass-through honours -MinSeconds' (($LASTEXITCODE -eq 1) -and ($shortLog -match 'SHORT')) "exit=$LASTEXITCODE"

$wfText = [System.IO.File]::ReadAllText((Join-Path $repo 'references\workflow.md'), [System.Text.Encoding]::UTF8)
$gcText = [System.IO.File]::ReadAllText((Join-Path $repo 'references\generation-capability.md'), [System.Text.Encoding]::UTF8)
Check 'workflow documents the no-transcode path' ($wfText -match '-PassThrough') 'workflow.md missing -PassThrough'
Check 'generation doc prefers native wav' ($gcText -match '\-PassThrough') 'generation-capability.md missing -PassThrough'

# doctor must not declare the audio scripts dead when only the transcode path is
# off: a machine that never sees an mp3 still works end to end.
$docOut = (& (Join-Path $scripts 'doctor.ps1') 2>&1 | Out-String)
if ($docOut -match 'ffmpeg\s+not found') {
    Check 'doctor offers the pass-through alternative when ffmpeg is absent' ($docOut -match 'PassThrough') 'doctor still calls to-wav unusable'
    Check 'doctor does not call the audio path dead' ($docOut -notmatch 'unusable; transcode by hand') 'stale unusable wording'
} else {
    Check 'doctor sees ffmpeg, pass-through check skipped' $true 'n/a'
    Check 'doctor sees ffmpeg, unusable wording check skipped' $true 'n/a'
}

Write-Output '--- 29. browser is the user pick, recorded in automation.browser ---'
$browserDir = Join-Path ([System.IO.Path]::GetTempPath()) 'ncm-smoke-g29'
if (Test-Path -LiteralPath $browserDir) { Remove-Item -LiteralPath $browserDir -Recurse -Force }
New-Item -ItemType Directory -Path $browserDir -Force | Out-Null
function New-AutoCfg([string]$name, [hashtable]$automation) {
    $auto = [ordered]@{}
    foreach ($k in $automation.Keys) { $auto[$k] = $automation[$k] }
    $obj = [ordered]@{
        artist = 'Tester'
        account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
        defaults = [ordered]@{
            language = $langOk; genre = $genreOk; ai_work = $false; ai_tool = ''
            song_type = 'original'; version = 'studio'; publish_timing = 'now'
            album_type = '专辑'; album_version = '录音室版'; member_package = 'on'
            license = $licOk; expected_lyric_lines = 0
        }
        release = [ordered]@{ unit = 'single'; name = 'SmokeEP'; cover = 'cover.jpg'; schedule = 'once'; batch_size = 1 }
        tracks = @([ordered]@{ title = 'Track01'; mood = @($moodOk); scene = @($sceneOk) })
        notes_template = 'note'
        automation = $auto
    }
    $p = Join-Path $browserDir $name
    Write-JsonFile $p ($obj | ConvertTo-Json -Depth 8)
    return $p
}
$noBrowser = New-AutoCfg 'auto-nobrowser.json' @{ input = 'controls' }
$noBrowserOut = (& (Join-Path $scripts 'check-config.ps1') -Config $noBrowser 2>&1 | Out-String)
Check 'a missing browser choice only warns' (($LASTEXITCODE -eq 0) -and ($noBrowserOut -match 'which browser')) "exit=$LASTEXITCODE"

$pickedBrowser = New-AutoCfg 'auto-browser.json' @{ input = 'controls'; browser = 'Edge' }
$pickedOut = (& (Join-Path $scripts 'check-config.ps1') -Config $pickedBrowser 2>&1 | Out-String)
$pickedCode = $LASTEXITCODE
Check 'a picked browser passes' (($pickedCode -eq 0) -and ($pickedOut -match 'user picked: Edge')) "exit=$pickedCode"

$staleBrowser = New-AutoCfg 'auto-browser-placeholder.json' @{ input = 'controls'; browser = '<BROWSER_PICKED_BY_USER>' }
$staleOut = (& (Join-Path $scripts 'check-config.ps1') -Config $staleBrowser 2>&1 | Out-String)
$staleCode = $LASTEXITCODE
Check 'a placeholder browser is refused' (($staleCode -eq 2) -and ($staleOut -match 'still a placeholder')) "exit=$staleCode"

$userPick = -join @([char]0x7531, [char]0x7528, [char]0x6237, [char]0x9009)   # chosen by the user
$hostTxt2 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\host-control.md'), [System.Text.Encoding]::UTF8)
Check 'host-control hands the browser choice to the user' (($hostTxt2 -match $userPick) -and ($hostTxt2 -match 'automation\.browser')) 'host-control still picks for the user'
$profTxt3 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
Check 'profile records automation.browser' (($profTxt3 -match 'automation\.browser') -and ($profTxt3 -match $userPick)) 'profile has no browser choice'
$skillTxt3 = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL points at the browser choice' (($skillTxt3 -match 'automation\.browser') -and ($skillTxt3 -match $userPick)) 'SKILL.md still auto-picks'
$qcTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'references\qc-checklist.md'), [System.Text.Encoding]::UTF8)
Check 'QC checks the browser was the user pick' ($qcTxt -match 'automation\.browser') 'QC has no browser gate'
$sampleTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'examples\release.config.sample.json'), [System.Text.Encoding]::UTF8)
Check 'the sample config shows the browser key' ($sampleTxt -match '"browser"') 'sample lacks browser key'

Write-Output '--- 30. release folder: custom path or inside the skill, user picks ---'
$pathDir = Join-Path ([System.IO.Path]::GetTempPath()) 'ncm-smoke-g30'
if (Test-Path -LiteralPath $pathDir) { Remove-Item -LiteralPath $pathDir -Recurse -Force }
New-Item -ItemType Directory -Path $pathDir -Force | Out-Null
function New-PathCfg([string]$name, $pathsBlock) {
    $obj = [ordered]@{
        artist = 'Tester'
        account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
        defaults = [ordered]@{
            language = $langOk; genre = $genreOk; ai_work = $false; ai_tool = ''
            song_type = 'original'; version = 'studio'; publish_timing = 'now'
            album_type = '专辑'; album_version = '录音室版'; member_package = 'on'
            license = $licOk; expected_lyric_lines = 0
        }
        release = [ordered]@{ unit = 'single'; name = 'SmokeEP'; cover = 'cover.jpg'; schedule = 'once'; batch_size = 1 }
        tracks = @([ordered]@{ title = 'Track01'; mood = @($moodOk); scene = @($sceneOk) })
        notes_template = 'note'
    }
    if ($null -ne $pathsBlock) { $obj['paths'] = $pathsBlock }
    $p = Join-Path $pathDir $name
    Write-JsonFile $p ($obj | ConvertTo-Json -Depth 8)
    return $p
}
$noPaths = New-PathCfg 'paths-none.json' $null
$noPathsOut = (& (Join-Path $scripts 'check-config.ps1') -Config $noPaths 2>&1 | Out-String)
Check 'a missing paths block only warns' (($LASTEXITCODE -eq 0) -and ($noPathsOut -match 'where the releases should live')) "exit=$LASTEXITCODE"

$customOk = New-PathCfg 'paths-custom.json' ([ordered]@{ mode = 'custom'; root = 'D:\Music\lib' })
$customOut = (& (Join-Path $scripts 'check-config.ps1') -Config $customOk 2>&1 | Out-String)
Check 'an absolute custom folder passes' (($LASTEXITCODE -eq 0) -and ($customOut -match 'custom: D:\\Music\\lib')) "exit=$LASTEXITCODE"

$relative = New-PathCfg 'paths-relative.json' ([ordered]@{ mode = 'custom'; root = 'my-music' })
$relativeOut = (& (Join-Path $scripts 'check-config.ps1') -Config $relative 2>&1 | Out-String)
Check 'a relative folder is refused' (($LASTEXITCODE -eq 2) -and ($relativeOut -match 'must be an absolute path')) "exit=$LASTEXITCODE"

$skillOk = New-PathCfg 'paths-skill.json' ([ordered]@{ mode = 'skill' })
$skillOut = (& (Join-Path $scripts 'check-config.ps1') -Config $skillOk 2>&1 | Out-String)
Check 'the skill folder mode passes' (($LASTEXITCODE -eq 0) -and ($skillOut -match 'releases')) "exit=$LASTEXITCODE"

$skillWithRoot = New-PathCfg 'paths-skill-root.json' ([ordered]@{ mode = 'skill'; root = 'D:\Music\lib' })
$skillRootOut = (& (Join-Path $scripts 'check-config.ps1') -Config $skillWithRoot 2>&1 | Out-String)
Check 'a root next to mode skill only warns' (($LASTEXITCODE -eq 0) -and ($skillRootOut -match 'ignored when mode is skill')) "exit=$LASTEXITCODE"

$badMode = New-PathCfg 'paths-badmode.json' ([ordered]@{ mode = 'somewhere'; root = 'D:\Music\lib' })
$badModeOut = (& (Join-Path $scripts 'check-config.ps1') -Config $badMode 2>&1 | Out-String)
Check 'an unknown mode is refused' (($LASTEXITCODE -eq 2) -and ($badModeOut -match 'must be one of: custom / skill')) "exit=$LASTEXITCODE"

$manifestSrc = [System.IO.File]::ReadAllText((Join-Path $scripts 'install-manifest.ps1'), [System.Text.Encoding]::UTF8)
Check 'install-manifest ignores the releases folder' ($manifestSrc -match "'releases'") 'releases not skipped by the manifest scan'
$gitignoreSrc = [System.IO.File]::ReadAllText((Join-Path $repo '.gitignore'), [System.Text.Encoding]::UTF8)
Check '.gitignore ignores the releases folder' ($gitignoreSrc -match 'releases/') 'releases not git-ignored'
$profPaths = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
Check 'profile documents the folder choice' (($profPaths -match 'paths\.mode') -and ($profPaths -match 'paths\.root')) 'profile lacks the paths choice'
$wfPaths = [System.IO.File]::ReadAllText((Join-Path $repo 'references\workflow.md'), [System.Text.Encoding]::UTF8)
Check 'workflow ties LIB_ROOT to the choice' ($wfPaths -match 'paths\.mode') 'workflow still assumes one fixed root'

Write-Output '--- 31. no 7z anywhere; the cache choice is validated ---'
Check 'scripts/find-7z.ps1 is gone' (-not (Test-Path -LiteralPath (Join-Path $scripts 'find-7z.ps1'))) 'find-7z.ps1 still shipped'
$pkgSrc = [System.IO.File]::ReadAllText((Join-Path $scripts 'package-release.ps1'), [System.Text.Encoding]::UTF8)
Check 'package-release has no 7z switches' (($pkgSrc -notmatch "'7z'") -and ($pkgSrc -notmatch 'SevenZip') -and ($pkgSrc -notmatch 'ZipFallback')) 'a 7z switch survived'
Check 'package-release knows the cache folder' (($pkgSrc -match 'CacheDir') -and ($pkgSrc -notmatch 'GetTempPath')) 'packaging still stages in %TEMP%'
$docOut2 = (& (Join-Path $scripts 'doctor.ps1') 2>&1 | Out-String)
Check 'doctor reports no archiver at all' (($docOut2 -notmatch '(?m)^(OK|WARN|INFO)\s+7z') -and ($docOut2 -match '(?m)^OK\s+cache')) 'doctor still checks 7z or skips cache'
$docHits = @()
foreach ($doc in @(Get-ChildItem -LiteralPath $repo -Recurse -File -Include '*.md' |
                   Where-Object { $_.FullName -notmatch '\\(releases|cache)\\' })) {
    $text = [System.IO.File]::ReadAllText($doc.FullName, [System.Text.Encoding]::UTF8)
    # The changelog is a record of what happened; the operating text is what must stay clean.
    if ($doc.Name -eq 'README.md') {
        $cut = $text.IndexOf('## ')
        while ($cut -ge 0 -and -not $text.Substring($cut, [Math]::Min(20, $text.Length - $cut)).StartsWith('## ')) { $cut = -1 }
        $mark = $text.IndexOf('## 变更记录')
        if ($mark -gt 0) { $text = $text.Substring(0, $mark) }
    }
    if ($text -match '7z|7-Zip') { $docHits += $doc.FullName }
}
Check 'no operating doc mentions 7z any more' ($docHits.Count -eq 0) ("still mentioned in: " + ($docHits -join ', '))

$cacheSkillCfg = New-PathCfg 'cache-skill.json' ([ordered]@{ mode = 'skill'; cache = 'skill' })
$cacheSkillOut = (& (Join-Path $scripts 'check-config.ps1') -Config $cacheSkillCfg 2>&1 | Out-String)
Check 'paths.cache skill is accepted' (($LASTEXITCODE -eq 0) -and ($cacheSkillOut -match 'paths.cache')) "exit=$LASTEXITCODE"
$cacheAbsCfg = New-PathCfg 'cache-abs.json' ([ordered]@{ mode = 'skill'; cache = 'D:\scratch' })
$cacheAbsOut = (& (Join-Path $scripts 'check-config.ps1') -Config $cacheAbsCfg 2>&1 | Out-String)
Check 'an absolute paths.cache is accepted' (($LASTEXITCODE -eq 0) -and ($cacheAbsOut -match 'custom: D:\\scratch')) "exit=$LASTEXITCODE"
$cacheRelCfg = New-PathCfg 'cache-rel.json' ([ordered]@{ mode = 'skill'; cache = 'scratch' })
$cacheRelOut = (& (Join-Path $scripts 'check-config.ps1') -Config $cacheRelCfg 2>&1 | Out-String)
Check 'a relative paths.cache is refused' (($LASTEXITCODE -eq 2) -and ($cacheRelOut -match 'must be skill or an absolute path')) "exit=$LASTEXITCODE"
$cacheAbsentCfg = New-PathCfg 'cache-none.json' ([ordered]@{ mode = 'skill' })
$cacheAbsentOut = (& (Join-Path $scripts 'check-config.ps1') -Config $cacheAbsentCfg 2>&1 | Out-String)
Check 'a missing paths.cache only warns' (($LASTEXITCODE -eq 0) -and ($cacheAbsentOut -match 'defaults to <skill>\\cache')) "exit=$LASTEXITCODE"

$pruneSrc = [System.IO.File]::ReadAllText((Join-Path $scripts 'prune-workdir.ps1'), [System.Text.Encoding]::UTF8)
Check 'prune-workdir can sweep the cache on request' ($pruneSrc -match 'IncludeCache') 'no -IncludeCache switch'

Write-Output '--- 33. desktop and channel are the user pick, never an agent default ---'
$deskMissing = New-AutoCfg 'auto-desktop-missing.json' @{ input = 'controls' }
$deskMissingOut = (& (Join-Path $scripts 'check-config.ps1') -Config $deskMissing 2>&1 | Out-String)
Check 'a missing desktop key only warns' (($LASTEXITCODE -eq 0) -and ($deskMissingOut -match 'ask the user')) "exit=$LASTEXITCODE"
Check 'a missing desktop key is never reported as OK' ($deskMissingOut -notmatch '(?m)^OK\s+automation\.desktop') 'desktop silently accepted'

$deskCurrent = New-AutoCfg 'auto-desktop-current.json' @{ desktop = 'current'; input = 'controls' }
$deskCurrentOut = (& (Join-Path $scripts 'check-config.ps1') -Config $deskCurrent 2>&1 | Out-String)
Check 'desktop=current is accepted' (($LASTEXITCODE -eq 0) -and ($deskCurrentOut -match 'OK\s+automation\.desktop\s+current')) "exit=$LASTEXITCODE"

$deskOther = New-AutoCfg 'auto-desktop-other.json' @{ desktop = 'other'; input = 'pointer' }
$deskOtherOut = (& (Join-Path $scripts 'check-config.ps1') -Config $deskOther 2>&1 | Out-String)
Check 'desktop=other is accepted' (($LASTEXITCODE -eq 0) -and ($deskOtherOut -match 'OK\s+automation\.desktop\s+other')) "exit=$LASTEXITCODE"
Check 'desktop=other demands the three proofs' ($deskOtherOut -match 'never create a desktop yourself') 'no proof rule for another desktop'

$deskBad = New-AutoCfg 'auto-desktop-bad.json' @{ desktop = 'virtual'; input = 'controls' }
$deskBadOut = (& (Join-Path $scripts 'check-config.ps1') -Config $deskBad 2>&1 | Out-String)
Check 'an unknown desktop value is rejected' (($LASTEXITCODE -eq 2) -and ($deskBadOut -match 'must be one of: current / other')) "exit=$LASTEXITCODE"

$hostTxt4 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\host-control.md'), [System.Text.Encoding]::UTF8)
Check 'host-control says the desktop has no default' ($hostTxt4 -match '没有默认值') 'desktop still has an agent default'
Check 'host-control offers both desktop options in one question' (($hostTxt4 -match '现在看的这个桌面') -and ($hostTxt4 -match '另开一个桌面')) 'desktop question incomplete'
Check 'host-control names the three channels as the user would say them' (($hostTxt4 -match '控件') -and ($hostTxt4 -match '键鼠') -and ($hostTxt4 -match '自动化')) 'channel names unclear'
Check 'host-control says the channel has no default' ([regex]::Matches($hostTxt4, '没有默认值').Count -ge 2) 'channel still defaults to controls'

$profTxt4 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
Check 'profile asks for the desktop before touching the page' (($profTxt4 -match 'automation\.desktop') -and ($profTxt4 -match '没有默认值')) 'profile lacks the desktop question'
Check 'profile lists all three channels as choices' (($profTxt4 -match '1 自动化') -and ($profTxt4 -match '2 控件') -and ($profTxt4 -match '3 键鼠')) 'profile channel list out of order or incomplete'

$skillTxt4 = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL states the desktop is the user pick' (($skillTxt4 -match 'automation\.desktop') -and ($skillTxt4 -match '没有默认值')) 'SKILL skips the desktop question'

$qcTxt4 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\qc-checklist.md'), [System.Text.Encoding]::UTF8)
Check 'QC gates the desktop and the channel' (($qcTxt4 -match 'automation\.desktop') -and ($qcTxt4 -match 'automation\.input')) 'QC has no automation gate'

$qsTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'QUICKSTART-single.md'), [System.Text.Encoding]::UTF8)
Check 'QUICKSTART repeats the two automation questions' (($qsTxt -match 'automation') -and ($qsTxt -match '没有默认值')) 'QUICKSTART silent on desktop and channel'
Write-Output '--- 34. the docs tell the same story as their own headings ---'
$profTxt5 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
$profHead5 = ([regex]::Match($profTxt5, '(?m)^## §1 .+$')).Value
$profRows5 = [regex]::Matches($profTxt5, '(?m)^\| \d+ \|').Count
Check 'profile §1 heading matches the number of questions it lists' ($profHead5 -match '七' -and $profRows5 -eq 7) "heading=$profHead5 rows=$profRows5"
Check 'profile says to ask all of them in one go' ($profTxt5 -match '一次问完七条') 'profile tells the agent to ask piecemeal'

$hostTxt5 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\host-control.md'), [System.Text.Encoding]::UTF8)
$hostHead5 = ([regex]::Match($hostTxt5, '(?m)^## §4\.5 .+$')).Value
$chanRows5 = [regex]::Matches($hostTxt5, '(?m)^\| (?:\*\*)?[123] (控件|键鼠|自动化)').Count
Check 'host-control §4.5 heading does not promise a fourth channel' ($hostHead5 -notmatch '四通道' -and $chanRows5 -eq 3) "heading=$hostHead5 channels=$chanRows5"
Check 'host-control keeps the hand-off outside the three channels' ($hostTxt5 -match '(?m)^\| 4 交给人') 'the hand-off row is gone'
Check 'host-control puts CDP first and calls it the recommendation' (($hostTxt5 -match '(?m)^\| \*\*1 自动化') -and ($hostTxt5 -match '推荐')) 'CDP is not the first recommendation'

$skillVer5 = ([regex]::Match([System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8), '(?m)^version:\s*(\S+)\s*$')).Groups[1].Value
$readmeVer5 = ([regex]::Match([System.IO.File]::ReadAllText((Join-Path $repo 'README.md'), [System.Text.Encoding]::UTF8), 'badge/version-(\d+\.\d+\.\d+)-')).Groups[1].Value
Check 'SKILL version equals the README badge version' ($skillVer5 -ne '' -and $skillVer5 -eq $readmeVer5) "skill=$skillVer5 badge=$readmeVer5"

$mdBad5 = @()
foreach ($doc in Get-ChildItem -LiteralPath (Join-Path $repo 'references') -Filter *.md) {
    $txt5 = [System.IO.File]::ReadAllText($doc.FullName, [System.Text.Encoding]::UTF8)
    if ($txt5.Length -eq 0) { $mdBad5 += $doc.Name }
}
Check 'no reference doc is empty' ($mdBad5.Count -eq 0) ($mdBad5 -join ', ')

Write-Output '--- 35. the CDP channel pins its tab instead of guessing one ---'
$cdpTxt6 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel forbids picking a window by URL' (($cdpTxt6 -match '-NewTab') -and ($cdpTxt6 -match 'target_source')) 'no pinning rule in cdp-channel.md'
Check 'cdp-channel explains the first-run window trap' (($cdpTxt6 -match '登录以同步') -and ($cdpTxt6 -match 'page')) 'the first-run trap is not documented'
Check 'cdp-channel requires sending the login screenshot to the user' (($cdpTxt6 -match '截图') -and ($cdpTxt6 -match 'viewport')) 'no screenshot rule for the login page'
Check 'cdp-channel warns that a narrow window hides the QR code' (($cdpTxt6 -match 'launch.ps1') -and ($cdpTxt6 -match '工作区')) 'no screen-fitted window size rule'

$openPage = Join-Path $scripts 'cdp\open-page.ps1'
Check 'open-page.ps1 exists' (Test-Path -LiteralPath $openPage) 'the one-command open+screenshot entry is missing'
$openParse = $null
if (Test-Path -LiteralPath $openPage) {
    $openErr = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($openPage, [ref]$openParse, [ref]$openErr)
    Check 'open-page.ps1 parses' ($null -eq $openErr -or $openErr.Count -eq 0) ($openErr | ForEach-Object { $_.Message } | Select-Object -First 1)
}
$cdpSessTxt6 = [System.IO.File]::ReadAllText((Join-Path $scripts 'cdp\CdpSession.ps1'), [System.Text.Encoding]::UTF8)
Check 'CdpSession can open and pin a tab' (($cdpSessTxt6 -match 'function New-CdpTab') -and ($cdpSessTxt6 -match 'function Save-CdpTargetState') -and ($cdpSessTxt6 -match 'function Read-CdpTargetState')) 'tab pinning helpers missing'
Check 'CdpSession offers -NewTab and -TargetId' (($cdpSessTxt6 -match '\[switch\]\$NewTab') -and ($cdpSessTxt6 -match '\$TargetId')) 'Open-CdpSession still guesses by URL only'
$cdpCliTxt6 = [System.IO.File]::ReadAllText((Join-Path $scripts 'cdp\cdp.ps1'), [System.Text.Encoding]::UTF8)
Check 'cdp.ps1 exposes -NewTab' ($cdpCliTxt6 -match '\[switch\]\$NewTab') 'cdp.ps1 cannot open its own tab'

$profTxt6 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
Check 'profile demands the user supply a custom release root' (($profTxt6 -match '必须由他给出地址') -and ($profTxt6 -match '不许自己挑')) 'custom root can still be invented'
$skillTxt6 = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL repeats the custom-root rule' ($skillTxt6 -match '选自定义就必须由他给出地址') 'SKILL lets the agent pick a folder'

Write-Output '--- 35b. coordinates: no stored pixels, a fraction of an anchor, a screen-fitted window ---'
$clickScript = Join-Path $scripts 'cdp\click.ps1'
Check 'click.ps1 accepts an anchor + fractions' ((Test-Path -LiteralPath $clickScript) -and ([System.IO.File]::ReadAllText($clickScript, [System.Text.Encoding]::UTF8) -match '\$Fx') -and ([System.IO.File]::ReadAllText($clickScript, [System.Text.Encoding]::UTF8) -match '\$Anchor')) 'click.ps1 has no anchor-fraction mode'
$guardXY = (& pwsh -NoProfile -File $clickScript -AtX 100 -AtY 200 2>&1) -join "`n"
Check 'click.ps1 refuses raw viewport coordinates by default' (($LASTEXITCODE -ne 0) -and ($guardXY -match 'AllowViewport')) 'a stored pixel pair would still be accepted silently'
$guardBoth = (& pwsh -NoProfile -File $clickScript -Selector '.x' -AtX 1 -AtY 2 -AllowViewport 2>&1) -join "`n"
Check 'click.ps1 refuses a selector together with -AtX' (($LASTEXITCODE -ne 0) -and ($guardBoth -match 'not both')) 'two ways of saying where would be merged'
$guardFrac = (& pwsh -NoProfile -File $clickScript -Fx 0.5 -Fy 0.5 2>&1) -join "`n"
Check 'click.ps1 refuses a fraction without an anchor' (($LASTEXITCODE -ne 0) -and ($guardFrac -match 'without an anchor')) 'a fraction with no reference box would be accepted'
$guardAnchor = (& pwsh -NoProfile -File $clickScript -Anchor '.ant-modal' 2>&1) -join "`n"
Check 'click.ps1 refuses an anchor without fractions' (($LASTEXITCODE -ne 0) -and ($guardAnchor -match 'needs -Fx and -Fy')) 'anchor click would silently use the centre'

$launchScript = Join-Path $scripts 'cdp\launch.ps1'
Check 'launch.ps1 exists' (Test-Path -LiteralPath $launchScript) 'no single entry for starting the browser'
if (Test-Path -LiteralPath $launchScript) {
    $lErr = $null
    $lAst = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($launchScript, [ref]$lAst, [ref]$lErr)
    Check 'launch.ps1 parses' ($null -eq $lErr -or $lErr.Count -eq 0) ($lErr | ForEach-Object { $_.Message } | Select-Object -First 1)
    $lPlan = (& pwsh -NoProfile -File $launchScript -NoStart 2>&1) -join "`n"
    $lJson = $null
    try { $lJson = $lPlan | ConvertFrom-Json } catch { }
    Check 'launch.ps1 sizes the window from the work area' ([bool]($lJson -and $lJson.work_area -and $lJson.window_size -and $lJson.requested)) 'no work-area based sizing'
    Check 'launch.ps1 pins the profile, the port and the two prompt-killing flags' ([bool]($lJson -and ($lJson.arguments -join ' ') -match '--disable-sync') -and (($lJson.arguments -join ' ') -match '--disable-extensions') -and (($lJson.arguments -join ' ') -match '--remote-debugging-port') -and (($lJson.arguments -join ' ') -match '--user-data-dir')) 'the launch flags are not fixed in one place'
    Check 'launch.ps1 starts on about:blank' ([bool]($lJson -and ($lJson.arguments -contains 'about:blank'))) 'the work URL would be in the launch line'
    $lTxt = [System.IO.File]::ReadAllText($launchScript, [System.Text.Encoding]::UTF8)
    Check 'launch.ps1 is idempotent when the port already answers' ($lTxt -match 'already_running') 'a second call would start a second browser'
}

$openTxt6b = [System.IO.File]::ReadAllText($openPage, [System.Text.Encoding]::UTF8)
Check 'open-page reports whether the QR actually fits the viewport' ($openTxt6b -match 'qr_in_viewport' -and $openTxt6b -match 'qrInVp') 'only a raw width was reported'
Check 'open-page writes a device profile' ($openTxt6b -match 'device\.json') 'no device.json for cross-machine comparisons'
Check 'cdp-channel forbids storing pixel pairs' (($cdpTxt6 -match '不存像素') -and ($cdpTxt6 -match 'qr_in_viewport') -and ($cdpTxt6 -match '锚点')) 'the coordinate discipline is not written down'

Write-Output '--- 35c. platform facts found by debugging, not by guessing ---'
$pbTxt2 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\upload-playbook.md'), [System.Text.Encoding]::UTF8)
Check 'playbook drops the "click the container, not the <p>" claim that measured false' ($pbTxt2 -match '不成立') 'the old wrong rule still stands'
Check 'playbook makes the album dropdown a read-then-click-then-recheck loop' (($pbTxt2 -match 'albumselector-option-item') -and ($pbTxt2 -match "display === 'block'") -and ($pbTxt2 -match '回读')) 'a click is still fire-and-forget'
Check 'playbook records the two states of the album selector' (($pbTxt2 -match '两种状态') -and ($pbTxt2 -match '重新选择')) 'the two states are undocumented'
Check 'playbook says a collapsed album form is not a lost form' (($pbTxt2 -match '不要重填') -and ($pbTxt2 -match '摘要')) 'a collapsed form would be refilled, wiping other fields'
Check 'cdp-channel judges a modal by visibility, not by node height' (($cdpTxt6 -match 'elementFromPoint') -and ($cdpTxt6 -match 'visibility') -and ($cdpTxt6 -match 'height > 50')) 'the height-based liveness check is still recommended'
Check 'cdp-channel warns that a second corrective click is worse than a bad check' ($cdpTxt6 -match '补一刀') 'the retry reflex is not called out'
$qcTxt2 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\qc-checklist.md'), [System.Text.Encoding]::UTF8)
Check 'qc-checklist repeats the visibility rule for the crop modal' ($qcTxt2 -match '不要用节点 height') 'the checklist still trusts height'

Write-Output '--- 35d. typing is a tool, not a throwaway script ---'
$typePs = Join-Path $repo 'scripts\cdp\type.ps1'
Check 'typing has its own script' (Test-Path -LiteralPath $typePs) 'every run has to hand-write a type script again'
$typeTxt = if (Test-Path -LiteralPath $typePs) { [System.IO.File]::ReadAllText($typePs, [System.Text.Encoding]::UTF8) } else { '' }
Check 'type.ps1 types through the real editing pipeline' ($typeTxt -match 'Input\.insertText') 'assignment to value would never move React state'
Check 'type.ps1 clears by selecting, not by mutating value' (($typeTxt -match 'this\.select\(\)') -and ($typeTxt -match 'createRange')) 'a second insert would append instead of replace'
Check 'type.ps1 keeps a JS setter only as fallback' (($typeTxt -match 'js-fallback') -and ($typeTxt -match 'HTMLInputElement\.prototype')) 'the synthesized path is the first choice'
Check 'type.ps1 refuses file/checkbox/radio inputs' (($typeTxt -match "'file'") -and ($typeTxt -match 'setfile\.ps1')) 'it would silently do nothing on the wrong control'
Check 'type.ps1 re-reads the field and fails loudly' (($typeTxt -match 'actual') -and ($typeTxt -match 'did not land')) 'an empty field would look like success'
Check 'type.ps1 normalises file input and reads UTF-8' (($typeTxt -match '0xFEFF') -and ($typeTxt -match 'ReadAllText')) 'BOM or CRLF would change the expected length'
Check 'type.ps1 counts how many elements the selector matched' (($typeTxt -match '\$hitsJs') -and ($typeTxt -match 'hits_warning')) 'a selector that matches two fields types into whichever came first'
Check 'type.ps1 checks the text landed in the target' (($typeTxt -match '\$scanFn') -and ($typeTxt -match 'in_self') -and ($typeTxt -match 'in_target')) 'a field that stayed empty reads as "no change" and only shows up at submit'
Check 'type.ps1 names the field the text went to instead' (($typeTxt -match 'other field\(s\) now hold it') -and ($typeTxt -match 'found_in')) 'the operator is told the text vanished but not where it is'

Write-Output '--- 35f. tag selects are picked by row label, in one page turn ---'
$pickPs = Join-Path $repo 'scripts\cdp\pick-select.ps1'
$pickJs = Join-Path $repo 'scripts\cdp\pick-select.js'
Check 'pick-select has a script and a page-side helper' ((Test-Path -LiteralPath $pickPs) -and (Test-Path -LiteralPath $pickJs)) 'every tag field is hand-written JS again'
$pickTxt = if (Test-Path -LiteralPath $pickPs) { [System.IO.File]::ReadAllText($pickPs, [System.Text.Encoding]::UTF8) } else { '' }
$pickJsTxt = if (Test-Path -LiteralPath $pickJs) { [System.IO.File]::ReadAllText($pickJs, [System.Text.Encoding]::UTF8) } else { '' }
Check 'pick-select locates the field by row label, not by build hash' (($pickTxt -match 'labelSection') -and ($pickJsTxt -match 'near\.startsWith') -and ($pickJsTxt -match 's\.startsWith\(near\)')) 'a hash rename (labelSection--DBG4G) breaks the whole form'
Check 'pick-select does open+pick+verify in one page turn' (($pickJsTxt -match 'await sleep') -and ($pickTxt -match '-Await')) 'two calls let any click close the list in between'
Check 'pick-select handles both option structures' (($pickJsTxt -match 'panel-item\.able') -and ($pickJsTxt -match 'ant-select-dropdown')) 'genre is a hand-drawn panel, language is an antd dropdown'
Check 'pick-select skips values already present' (($pickJsTxt -match 'already') -and ($pickJsTxt -match 'hasValue')) 'clicking a chosen chip removes it, which reads as success'
Check 'pick-select lists the offered labels when a value is rejected' (($pickTxt -match 'Offered:') -and ($pickJsTxt -match 'offered')) 'a closed-set mismatch otherwise looks like a broken tool'
$cdpTxt6f = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel documents the tag-select traps' (($cdpTxt6f -match 'pick-select\.ps1') -and ($cdpTxt6f -match '情绪标签') -and ($cdpTxt6f -match '任何一次点击都会把它关掉')) 'the four traps are not written down'
$readmeTxt6f = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'), [System.Text.Encoding]::UTF8)
Check 'README names pick-select in the script inventory' ($readmeTxt6f -match '`pick-select`') 'the file list predates the tool'
$cdpTxt6c = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel lists type.ps1 and its five traps' (($cdpTxt6c -match 'type\.ps1') -and ($cdpTxt6c -match 'React') -and ($cdpTxt6c -match '不要盲目再打一次')) 'the typing rules are not written down'
$readmeTxt6c = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'), [System.Text.Encoding]::UTF8)
Check 'README names type.ps1 in the script inventory' ($readmeTxt6c -match '`type`') 'the file list predates the tool'
Check 'README keeps an explicit unverified list' (($readmeTxt6c -match '## 未验证清单') -and ($readmeTxt6c -match 'Quill')) 'unverified claims hide inside the results'
Check 'README avoids multi-column tables that break narrow screens' (-not ($readmeTxt6c -split "`n" | Where-Object { $_ -match '^\|\s.*\|.*\|' } | Select-Object -First 1)) 'a wide table pushes the whole page sideways on a phone'
Check 'README states its own formatting rules' ($readmeTxt6c -match '## 维护约定') 'the layout rules are not written down, so they drift again'

Write-Output '--- 35e. the login code is exported, not photographed ---'
$openTxt7 = [System.IO.File]::ReadAllText($openPage, [System.Text.Encoding]::UTF8)
Check 'open-page exports the QR with toDataURL' ($openTxt7 -match 'toDataURL') 'the code is still only photographed through the window, so window size decides whether it is scannable'
Check 'open-page looks inside same-origin iframes' (($openTxt7 -match 'contentDocument') -and ($openTxt7 -match 'iframe')) 'a QR that lives in a frame would never be found'
Check 'open-page ranks candidates by area, not by document order' (($openTxt7 -match 'area') -and ($openTxt7 -match 'cands\.sort')) 'a 34x34 icon would still win the first match'
Check 'open-page falls back to a clipped screenshot beyond the viewport' (($openTxt7 -match 'captureBeyondViewport') -and ($openTxt7 -match "'clip'")) 'a non-canvas QR would be lost'
Check 'open-page reports qr_file / qr_source / qr_px' (($openTxt7 -match 'qr_file') -and ($openTxt7 -match 'qr_source') -and ($openTxt7 -match 'qr_px')) 'the caller cannot tell what was saved'
Check 'open-page no longer tells anyone to maximize the window' ($openTxt7 -notmatch 'Maximize the window, then re-run') 'the old workaround is still the advice'
$sessionTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'scripts\cdp\CdpSession.ps1'), [System.Text.Encoding]::UTF8)
Check 'CdpSession retries a evaluate that a navigation interrupted' (($sessionTxt -match 'Invoke-CdpEvalRetry') -and ($sessionTxt -match 'Inspected target navigated or closed')) 'a redirect reads as a hard failure and the run restarts for nothing'
Check 'cdp-channel documents exporting the code' (($cdpTxt6c -match 'qr_file') -and ($cdpTxt6c -match 'toDataURL')) 'the rule is not written down'
Check 'SKILL sends qr_file, not a window screenshot' ($skillTxt6 -match 'qr_file') 'the entry doc still points at the old flow'
Check 'open-page can skip the page picture' (($openTxt7 -match '\[switch\]\$NoShot') -and ($openTxt7 -match 'if \(-not \$NoShot\)')) 'a code-only run still drops an unused PNG'
Check 'open-page rejects -NoShot together with -Shot' ($openTxt7 -match 'contradict each other') 'a contradiction would be resolved silently'
Check 'open-page says -Shot takes a path' ($openTxt7 -match 'takes a path') 'the next person tries "-Shot" bare again'

Write-Output '--- 35g. four hand-fixed CDP traps stay fixed ---'
$clickTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'scripts\cdp\click.ps1'), [System.Text.Encoding]::UTF8)
Check 'click.ps1 does not search leaf nodes only' (($clickTxt -notmatch 'children\.length === 0') -and ($clickTxt -match 'innermost')) 'an option row wraps its label, so a leaf-only search reports "text not found"'
Check 'click.ps1 counts -Index over visible matches' (($clickTxt -match 'counts VISIBLE') -and ($clickTxt -match '\$res\.visible')) 'DOM order and visible order differ whenever the page keeps hidden copies'
$sessionTxtG = [System.IO.File]::ReadAllText((Join-Path $repo 'scripts\cdp\CdpSession.ps1'), [System.Text.Encoding]::UTF8)
Check 'CdpSession -ReuseBlank keeps the pinned tab' (($sessionTxtG -match 'kept the already pinned tab') -and ($sessionTxtG -match "source = 'pinned'")) 'a fresh tab silently moves every later command off the half-filled form'
$openTxtG = [System.IO.File]::ReadAllText($openPage, [System.Text.Encoding]::UTF8)
Check 'open-page only scans for a code on the login route' (($openTxtG -match 'onLogin') -and ($openTxtG -match 'qrSkip')) 'a signed-in page carries a promo code and reports a false qr_rendered'
Check 'open-page reports qr_skip' (($openTxtG -match 'qr_skip') -and ($openTxtG -match 'qr_skip\s*=')) 'the caller cannot tell "no code here" from "code missed"'
Check 'cdp-channel documents both click fixes' (($cdpTxt6c -match 'visible') -and ($cdpTxt6c -match '叶元素')) 'the next run repeats the leaf-only search'
Check 'cdp-channel documents the reused-pin rule' (($cdpTxt6c -match 'kept the already pinned tab') -or ($cdpTxt6c -match '不许拿新标签顶掉旧 pin')) 'a -ReuseBlank call can still steal the pin'
Check 'cdp-channel warns that a tab id can change' (($cdpTxt6c -match '标签 id 会自己变') -and ($cdpTxt6c -match '只读回读')) 'a live pin reads as "the draft is still there"'
Check 'cdp-channel gates the code scan on the login route' ($cdpTxt6c -match 'qr_skip') 'the false-positive rule is not written down'

Write-Output '--- 35h. the numbers the docs quote are not stale ---'
$readmeH = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'), [System.Text.Encoding]::UTF8)
$skillH = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
# The count itself changes whenever a check is added, so it cannot be a literal here --
# that is exactly how it went stale twice. What must hold is that the two documents
# agree with each other and that no retired number is still lying around.
$numReadme = @([regex]::Matches($readmeH, '逻辑自测，(\d+) 项') | ForEach-Object { $_.Groups[1].Value })
$numSkillH = @([regex]::Matches($skillH, 'run-smoke\.ps1`（(\d+) 项断言') | ForEach-Object { $_.Groups[1].Value })
Check 'README and SKILL quote the same smoke count' (($numReadme.Count -eq 1) -and ($numSkillH.Count -eq 1) -and ($numReadme[0] -eq $numSkillH[0])) ("README says " + ($numReadme -join ',') + ", SKILL says " + ($numSkillH -join ','))
Check 'the quoted smoke count is in the right ballpark' (($numReadme.Count -eq 1) -and ([int]$numReadme[0] -ge 400)) 'a truncated or mistyped number reads as a smaller suite'
Check 'no doc still quotes a retired smoke count' (($readmeH -notmatch '412') -and ($skillH -notmatch '365 项')) 'a stale number makes a full green run look like a smaller one'
$agentsH = [System.IO.File]::ReadAllText((Join-Path $repo 'AGENTS.md'), [System.Text.Encoding]::UTF8)
$bottomH = ($agentsH -split '## 六条底线')[-1]
$bulletsH = @($bottomH -split "`n" | Where-Object { $_ -match '^- ' }).Count
Check 'AGENTS.md counts its own bottom lines right' (($agentsH -match '## 六条底线') -and ($bulletsH -eq 6)) ("the heading says one number and the list has " + $bulletsH)
Check 'AGENTS.md sends a fresh copy through doctor too' (($agentsH -match 'install-manifest') -and ($agentsH -match 'doctor')) 'a copy that passes the file check is announced as installed'
$agentsH = [System.IO.File]::ReadAllText((Join-Path $repo 'AGENTS.md'), [System.Text.Encoding]::UTF8)
$bottomH = ($agentsH -split '## 六条底线')[-1]
$bulletsH = @($bottomH -split "`n" | Where-Object { $_ -match '^- ' }).Count
Check 'AGENTS.md counts its own bottom lines right' (($agentsH -match '## 六条底线') -and ($bulletsH -eq 6)) ("the heading says one number and the list has " + $bulletsH)
Check 'AGENTS.md sends a fresh copy through doctor too' (($agentsH -match 'install-manifest') -and ($agentsH -match 'doctor')) 'a copy that passes the file check is announced as installed'

Write-Output '--- 35i. opening a page and taking evidence are separate jobs ---'
$openTxtI = [System.IO.File]::ReadAllText($openPage, [System.Text.Encoding]::UTF8)
$urlParamLine = @($openTxtI -split "`n" | Where-Object { $_ -match '^\s*\[string\]\$Url' }) | Select-Object -First 1
Check 'open-page has no default destination' (($urlParamLine) -and ($urlParamLine -notmatch 'http')) 'the console home was the default, so every call reloaded the pinned tab'
Check 'open-page reports whether it moved the page' ($openTxtI -match 'navigated\s+=\s+\$navigated') 'a caller cannot tell "looked" from "reloaded"'
Check 'open-page refuses to navigate over a draft' (($openTxtI -match 'refusing to navigate away') -and ($openTxtI -match 'uploadentry') -and ($openTxtI -match '\[switch\]\$Force')) 'a reload erases the only copy of an unsent draft, silently'
Check 'open-page points at cdp.ps1 -Shot instead' ($openTxtI -match 'cdp\.ps1 -Shot') 'the next person reaches for the command that navigates'
$cdpTxtI = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel separates the two jobs' (($cdpTxtI -match '开页和取证是两个动作') -and ($cdpTxtI -match 'navigated: true')) 'the rule is not written down, so it drifts back'
Check 'cdp-channel tells readers to pass -Url before re-fetching a code' (($cdpTxtI -match '要带 `-Url` 才会重新跳页刷新')) 're-running without -Url silently does nothing now'
Check 'SKILL says no -Url means no navigation' (($skillTxt6 -match '不给 `-Url` 就不动页面') -or ($skillH -match '不给就不动页面')) 'the entry doc still implies the command always opens the page'

Write-Output '--- 35j. the quickstart, the rights gate and the first command agree ---'
$quickTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'QUICKSTART-single.md'), [System.Text.Encoding]::UTF8)
Check 'QUICKSTART asks about the member package' (($quickTxt -match '会员包') -and ($quickTxt -match 'fill\.member_package')) 'the fast path cannot pass check-config without it, and that page never mentioned it'
Check 'QUICKSTART says the AI answer has no blank option' (($quickTxt -match '没有「不填」这一档') -and ($quickTxt -match 'fill\.ai_work\.mode: blank')) 'a fast path that allows blank walks straight back into the loophole'
Check 'QUICKSTART asks album type and version' (($quickTxt -match 'fill\.album_type') -and ($quickTxt -match 'fill\.album_version')) 'a single still creates an album container, and the silent default is 专辑'
$aiBlankCfg = Join-Path $cfgDir 'ai-work-blank.json'
$null = New-Item -ItemType Directory -Force -Path $cfgDir
Write-JsonFile $aiBlankCfg ([ordered]@{
    artist = 'Tester'
    account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
    defaults = [ordered]@{ language = $langOk; genre = $genreOk; ai_work = $false; ai_tool = ''; license = $licOk; expected_lyric_lines = 4
        album_type = '专辑'; album_version = '录音室版'; member_package = 'on' }
    fill = [ordered]@{ song_type = [ordered]@{ mode = 'blank' }; version = [ordered]@{ mode = 'blank' }
        publish_timing = [ordered]@{ mode = 'blank' }; ai_work = [ordered]@{ mode = 'blank' } }
    release = [ordered]@{ unit = 'single'; name = 'SmokeSingle'; cover = 'cover.jpg'; cover_source = 'user'; release_date = 'auto'; schedule = 'once'; batch_size = 1 }
    tracks = @((New-Track 'Track01' $moodOk $sceneOk $lyrPath))
    notes_template = 'note'
} | ConvertTo-Json -Depth 8)
$outAiBlank = (& (Join-Path $scripts 'check-config.ps1') -Config $aiBlankCfg) -join "`n"
$codeAiBlank = $LASTEXITCODE
Check 'check-config refuses a blank AI-work answer' (($codeAiBlank -eq 2) -and ($outAiBlank -match 'nobody deciding it')) ("exit=$codeAiBlank") 'blank inherits the pre-ticked 否, so the work is declared non-AI by a default'
$qcsTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'references\qc-checklist.md'), [System.Text.Encoding]::UTF8)
Check 'qc-checklist asks for -ReuseBlank, not -NewTab' (($qcsTxt -match '-ReuseBlank') -and ($qcsTxt -notmatch 'open-page\.ps1 -NewTab')) 'the checklist failed a correct run and approved one that leaves the draft behind'
$cdpTxtJ = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel opens with -ReuseBlank' (($cdpTxtJ -match '调用带 `-ReuseBlank`') -and ($cdpTxtJ -notmatch '调用带 `-NewTab`')) 'two opening moves live in one file'
$hostTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'references\host-control.md'), [System.Text.Encoding]::UTF8)
Check 'host-control opens with -ReuseBlank' (($hostTxt -match '第一次调用必须带 `-ReuseBlank`') -and ($hostTxt -notmatch '第一次调用必须带 `-NewTab`')) 'the host prep doc contradicts the channel doc'

Write-Output '--- 35k. one canonical statement per conflict ---'
$cdpTxtK = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel does not raise the window by default' (($cdpTxtK -match '默认全程不置前') -and ($cdpTxtK -notmatch '当前取舍是：\*\*跑的时候让窗口在前台')) 'two rules said opposite things and the old one survived'
$pbTxtK = [System.IO.File]::ReadAllText((Join-Path $repo 'references\upload-playbook.md'), [System.Text.Encoding]::UTF8)
Check 'playbook does not require foreground focus before clicking' (($pbTxtK -notmatch '窗口不在前台就别点控件') -and ($pbTxtK -match '先回读状态，确实没开再置前重试一次')) 'the old rule made a routine click look broken in the background'
$readmeK = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'), [System.Text.Encoding]::UTF8)
Check 'README does not promise a window on top' (($readmeK -notmatch '窗口置顶') -and ($readmeK -match '不抢焦点')) 'the close-out recipe contradicted the channel rules'
Check 'README names the five project questions as a different set' (($readmeK -match '立项五问') -and ($readmeK -match '不是同一组')) 'two different lists both called 五问, so one silently replaces the other'
Check 'README admits the form gate has no script outside CDP' (($readmeK -match '不假装它也有一道自动闸') -or ($readmeK -match '别的通道按清单人工核')) 'a gate that cannot run is advertised as a gate'
$skillK = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL sends qr_file, not a window picture' (($skillK -match '把 `qr_file`') -and ($skillK -notmatch '必须把窗口截图发到对话里请用户扫')) 'the entry doc still tells the agent to photograph the screen'
Check 'SKILL asks about the artist name' (($skillK -match '署名见 §1 第 6 项') -or ($skillK -match '6\. \*\*署名\*\*')) 'whether the credit is asked was decided in three different places'
$qcK = [System.IO.File]::ReadAllText((Join-Path $repo 'references\qc-checklist.md'), [System.Text.Encoding]::UTF8)
Check 'qc-checklist ships the exported code, not a viewport check' (($qcK -match '`qr_file`') -and ($qcK -notmatch '看过 `viewport`')) 'the checklist demanded evidence that no longer means anything'
$quickK = [System.IO.File]::ReadAllText((Join-Path $repo 'QUICKSTART-single.md'), [System.Text.Encoding]::UTF8)
Check 'QUICKSTART asks mood and scene as a选择框' (($quickK -match '情绪 / 场景') -and ($quickK -match '三档选择框')) 'the fast path fills tags nobody agreed to, which is what happened on 午夜频率'
Check 'nine-before-upload and nine-on-form are not the same nine' (($skillK -match '上传前九项') -and ($quickK -match '表单九格')) 'both lists had nine items and the same name, so answering one looked like answering the other'

Write-Output '--- 35l. protocol scroll: geometry, not a magic count ---'
$pbScroll = [System.IO.File]::ReadAllText((Join-Path $repo 'references\upload-playbook.md'), [System.Text.Encoding]::UTF8)
$qcScroll = [System.IO.File]::ReadAllText((Join-Path $repo 'references\qc-checklist.md'), [System.Text.Encoding]::UTF8)
$pfScroll = [System.IO.File]::ReadAllText((Join-Path $repo 'references\pitfalls.md'), [System.Text.Encoding]::UTF8)
$qbScroll = [System.IO.File]::ReadAllText((Join-Path $repo 'QUICKSTART-single.md'), [System.Text.Encoding]::UTF8)
Check 'protocol scroll is derived, never a fixed count' (
  ($pbScroll -match 'ceil\(差值 / 300\)') -and
  ($pbScroll -notmatch '12 次 `Input') -and
  ($qcScroll -notmatch '16–28 次') -and
  ($pfScroll -notmatch '16–28 次') -and
  ($qbScroll -notmatch '16–28 次')
) 'two different constants described the same act, and one of them also listed a scrollbar drag that never unlocks the box'

Write-Output '--- 35m. license cards: AI and non-AI are different sets, in the docs too ---'
$qcLic = [System.IO.File]::ReadAllText((Join-Path $repo 'references\qc-checklist.md'), [System.Text.Encoding]::UTF8)
Check 'license check names the non-AI cards, not the AI ones' (
  ($qcLic -match '非独家歌曲授权') -and
  ($quickK -match '非独家歌曲授权') -and
  ($quickK -match '只在 AI 页存在')
) 'the checklist sent the operator to a card that does not exist on the non-AI page, so the run stalls at submit'

Write-Output '--- 35n. one counting system, no self-certified install ---'
$profN = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
$readmeN = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'), [System.Text.Encoding]::UTF8)
Check 'the profile questions are seven everywhere' (
  ($skillK -match '七项口径') -and
  ($profN -match '## §1 七问口径') -and
  ($skillK -notmatch '五项必问') -and
  ($profN -notmatch '五项必问') -and
  ($readmeN -notmatch '口径五问')
) 'two different five-item lists both called 必问, so answering one looked like answering the other'
Check 'QUICKSTART no longer counts its own questions' (($quickK -notmatch '六问口径') -and ($quickK -notmatch '上传前还有四问') -and ($quickK -match '上传前九项')) 'every re-count was a new number, and each one drifted from check-config'
Check 'the nine grid carries 发布时间, not 发行日期' (($skillK -match '发布时间、专辑类型、专辑版本') -and ($quickK -match '发布时间')) 'publish_timing is a required key; leaving it out of the list produced a config that still had to be fixed later'
Check 'missing answers are graded, not all called ERROR' (($skillK -match '缺答不是一律 ERROR') -and ($skillK -notmatch '缺任何一项 `check-config` 判 ERROR')) 'the doc promised ERROR for four keys the script only warns about, so a clean run looked like a broken script'
Check 'mood and scene are not described as pre-filled' (($skillK -match '选填且无预填值') -and ($skillK -notmatch '情绪/场景/活动/关联 Beat 这些下拉）一律给三档')) 'the invariant told the agent to offer "keep the default" for fields that have no default'
Check 'the install check is not allowed to write its own baseline' ($skillK -match '不带 `-Write`') '-Write would turn whatever is on disk into the standard, so a half-updated copy certifies itself'
Check 'no stale version in the update examples' (($skillK -notmatch '1\.18\.1') -and ($readmeN -notmatch '1\.18\.1')) 'an example pinned to an old version teaches the wrong expectation about what "behind" means'
$launchInstr = [regex]::Matches($skillK, 'open-page\.ps1 -ReuseBlank -Url').Count
Check 'the launch recipe appears in exactly one place' ($launchInstr -eq 1) "open-page first-command recipe appears $launchInstr times, so two copies will drift apart"

Write-Output '--- 36. doctor is the mandatory last step of an install ---'
Check 'SKILL makes doctor the last install step' (($skillTxt6 -match '安装 / 升级 / 重装之后') -and ($skillTxt6 -match 'doctor')) 'SKILL does not gate an install on doctor'
$readmeTxt6 = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'), [System.Text.Encoding]::UTF8)
Check 'README says doctor must run after installing' (($readmeTxt6 -match '装完必须跑') -and ($readmeTxt6 -match 'install-manifest')) 'README still treats doctor as optional'
$qsTxt6 = [System.IO.File]::ReadAllText((Join-Path $repo 'QUICKSTART-single.md'), [System.Text.Encoding]::UTF8)
Check 'QUICKSTART repeats the install-then-doctor rule' ($qsTxt6 -match '装完必须跑') 'QUICKSTART stops at install-manifest'
Check 'doctor exists and parses' (Test-Path -LiteralPath (Join-Path $scripts 'doctor.ps1')) 'doctor.ps1 missing'

Write-Output '--- 37. browser-level prompts are tamed inside the profile, not on the machine ---'
$bootScript = Join-Path $scripts 'cdp\profile-bootstrap.ps1'
Check 'profile-bootstrap.ps1 exists' (Test-Path -LiteralPath $bootScript) 'no profile bootstrap entry'
$bootErr = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($bootScript, [ref]$null, [ref]$bootErr)
Check 'profile-bootstrap.ps1 parses' ($null -eq $bootErr -or $bootErr.Count -eq 0) ($bootErr | ForEach-Object { $_.Message } | Select-Object -First 1)

$bootTmp = Join-Path $root 'boot-profile'
$bootDry = (& $bootScript -ProfileDir $bootTmp 2>&1 | Out-String)
Check 'profile-bootstrap dry-runs by default' (($bootDry -match 'dry-run') -and -not (Test-Path -LiteralPath (Join-Path $bootTmp 'Default\Preferences'))) 'dry run still wrote a file'
$bootOut = (& $bootScript -ProfileDir $bootTmp -Apply 2>&1 | Out-String)
$bootPref = Join-Path $bootTmp 'Default\Preferences'
$bootJson = if (Test-Path -LiteralPath $bootPref) { Get-Content -LiteralPath $bootPref -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null }
Check 'profile-bootstrap writes the quiet-profile keys' ($bootJson -and $bootJson.browser.has_seen_welcome_page -eq $true -and $bootJson.signin.allowed -eq $false -and $bootJson.sync.requested -eq $false) ($bootOut | Select-Object -First 3)
Check 'profile-bootstrap also marks the state file' (Test-Path -LiteralPath (Join-Path $bootTmp 'Local State')) 'Local State not written'

$defaultProfile = Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data'
$refuseOut = (& $bootScript -ProfileDir $defaultProfile -Apply 2>&1 | Out-String)
$refuseCode = $LASTEXITCODE
Check 'profile-bootstrap refuses the browser default profile' (($refuseCode -eq 2) -and ($refuseOut -match 'REFUSED')) "exit=$refuseCode"

$bootTxt = [System.IO.File]::ReadAllText($bootScript, [System.Text.Encoding]::UTF8)
Check 'profile-bootstrap touches no registry' (-not ($bootTxt -match 'HKLM|HKCU|New-ItemProperty|reg add')) 'the bootstrap script writes registry keys'

$cdpTxt7 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel says page screenshots miss browser UI' (($cdpTxt7 -match 'os_shot') -and ($cdpTxt7 -match '拍不到浏览器')) 'the blindness of Page.captureScreenshot is not documented'
Check 'cdp-channel forbids machine-wide policy by default' (($cdpTxt7 -match 'profile-bootstrap') -and ($cdpTxt7 -match '不要|不做|❌')) 'policy path is not bounded'
$openTxt7 = [System.IO.File]::ReadAllText((Join-Path $scripts 'cdp\open-page.ps1'), [System.Text.Encoding]::UTF8)
Check 'open-page can take an OS-level shot' (($openTxt7 -match '\[switch\]\$OsShot') -and ($openTxt7 -match 'CopyFromScreen')) 'no desktop capture in open-page'

Write-Output '--- 38. one run, one tab: reuse the first empty page ---'
$openPath = Join-Path $scripts 'cdp\open-page.ps1'
$sessPath = Join-Path $scripts 'cdp\CdpSession.ps1'
$openErr8 = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($openPath, [ref]$null, [ref]$openErr8)
$sessErr8 = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($sessPath, [ref]$null, [ref]$sessErr8)
Check 'open-page.ps1 still parses' ($null -eq $openErr8 -or $openErr8.Count -eq 0) ($openErr8 | ForEach-Object { $_.Message } | Select-Object -First 1)
Check 'CdpSession.ps1 still parses' ($null -eq $sessErr8 -or $sessErr8.Count -eq 0) ($sessErr8 | ForEach-Object { $_.Message } | Select-Object -First 1)
$openTxt = [System.IO.File]::ReadAllText($openPath, [System.Text.Encoding]::UTF8)
$sessTxt = [System.IO.File]::ReadAllText($sessPath, [System.Text.Encoding]::UTF8)
Check 'open-page exposes -ReuseBlank' ($openTxt -match '\[switch\]\$ReuseBlank') 'no reuse-blank switch'
Check 'open-page passes it to the session' ($openTxt -match '-ReuseBlank:\$ReuseBlank') 'the switch is not forwarded'
Check 'blank-page takeover is defined' (($sessTxt -match 'function Find-CdpBlankTarget') -and ($sessTxt -match "about:blank\*")) 'no blank-target lookup (only about:blank counts, not the new-tab page)'
Check 'reuse and newtab are mutually exclusive' ($sessTxt -match 'mutually exclusive') 'both switches would silently pick one'
$cdpTxt8 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel starts the run with -ReuseBlank' ($cdpTxt8 -match 'open-page\.ps1 -ReuseBlank') 'the documented first command still opens a second tab'
Check 'cdp-channel says why the launch URL stays blank' (($cdpTxt8 -match 'about:blank') -and ($cdpTxt8 -match '302') -and ($cdpTxt8 -match '叠在业务页')) 'the launch-URL tradeoff is not written down'
$skillTxt8 = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL uses -ReuseBlank for the first command' ($skillTxt8 -match 'open-page\.ps1 -ReuseBlank') 'SKILL still tells agents to open a new tab first'

Write-Output '--- 39. evidence that cannot lie: window shots, verified focus, QR readiness ---'
$openTxt9 = [System.IO.File]::ReadAllText($openPath, [System.Text.Encoding]::UTF8)
Check 'the shot is of the window, not the desktop' (($openTxt9 -match 'function Save-WindowShot') -and ($openTxt9 -match 'GetWindowRect')) 'a desktop grab photographs whatever window is in front'
Check 'no full-screen capture is left behind' (-not ($openTxt9 -match 'Save-DesktopShot')) 'the old whole-screen grab still exists'
Check 'focus is verified, not assumed' (($openTxt9 -match 'GetForegroundWindow') -and ($openTxt9 -match 'AttachThreadInput')) 'raised would report true without the window being in front'
Check 'an unraised window makes the shot untrustworthy' ($openTxt9 -match 'NOT in front') 'nothing tells the reader the shot may show another window'
Check 'readiness is polled, not slept' (($openTxt9 -match 'ReadyTimeoutMs') -and ($openTxt9 -match 'qr_rendered')) 'a fixed sleep can photograph an empty login card'
Check 'a still-empty login card is called out' ($openTxt9 -match 'login card is still empty') 'nothing stops an empty card from being sent as a QR code'

$bootTxt9 = [System.IO.File]::ReadAllText($bootScript, [System.Text.Encoding]::UTF8)
Check 'bootstrap writes the profile Preferences Chromium reads' ($bootTxt9 -match 'Default\\Preferences') 'Preferences at the user-data-dir root is inert'
Check 'bootstrap dropped the inert distribution keys' (-not ($bootTxt9 -match "distribution\.skip_first_run_ui'\s*=")) 'distribution.* is master_preferences, not a profile pref'
$cdpTxt9 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'launch args disable extensions' ($cdpTxt9 -match '--disable-extensions') 'an external installer can push a debugger-capable extension into the profile'
Check 'cdp-channel names the external-extension source' (($cdpTxt9 -match 'HKCU') -and ($cdpTxt9 -match 'fldmhc')) 'the registry origin of the "extension added" bubble is not documented'
$skillTxt9 = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL launches with --disable-extensions' ($skillTxt9 -match '--disable-extensions') 'SKILL does not pin the flag that keeps the pushed extension out'

Write-Output '--- 40. the settled boundaries stay settled ---'
$cdpTxt10 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel has a settled-boundaries section' ($cdpTxt10 -match '已经议定的三条边界') 'the decisions are not written down, so they get reopened'
Check 'the no-new-engine decision is recorded' (($cdpTxt10 -match '不换内核') -and ($cdpTxt10 -match '180 MB')) 'nothing stops a future run from re-proposing a download'
Check 'the avatar decision is recorded' (($cdpTxt10 -match '不处理账户头像') -and ($cdpTxt10 -match 'SSO')) 'the sign-in avatar will be chased again'
Check 'the device boundary is restated there' ($cdpTxt10 -match '不动设备') 'the profile-only rule is not repeated next to these decisions'

Write-Output '--- 41. focus is an explicit request, never a side effect ---'
$openTxt11 = [System.IO.File]::ReadAllText($openPath, [System.Text.Encoding]::UTF8)
Check 'raising happens on exactly one gated path' ((([regex]::Matches($openTxt11, 'Wait-Foreground -Hwnd')).Count) -eq 1) 'more than one call site can raise, so a page shot may still steal focus'
Check 'raising is gated on the switch' ($openTxt11 -match 'if \(\$Raise\) \{ \$raised = Wait-Foreground') 'the raise is not behind -Raise'
Check 'focus can be read without moving anything' (($openTxt11 -match 'function Test-Foreground') -and ($openTxt11 -match 'os_shot_in_front')) 'the shot reports no focus state, so its reliability is assumed'
Check 'cdp-channel states the focus rule' (($cdpTxt10+$openTxt11) -match '不需要 OS 焦点' -or ($openTxt11 -match 'do not need OS')) 'the "CDP needs no focus" rule is not written down'
$cdpTxt11 = [System.IO.File]::ReadAllText((Join-Path $repo 'references\cdp-channel.md'), [System.Text.Encoding]::UTF8)
Check 'cdp-channel says when to raise' ($cdpTxt11 -match '给人看的图') 'nothing tells the agent which shots need -Raise'

$enum5 = Get-Content -LiteralPath (Join-Path $repo 'assets\platform-enums.json') -Raw -Encoding utf8 | ConvertFrom-Json
$optCount5 = @($enum5.optional_fields.PSObject.Properties).Count
Check 'platform-enums still carries the optional-field list' ($optCount5 -ge 7) "optional fields=$optCount5"
Write-Output '--- 42. updating a copy never rolls it back ---'
$updPath = Join-Path $repo 'scripts\update.ps1'
Check 'update.ps1 exists' (Test-Path -LiteralPath $updPath) 'no way to ask upstream what changed'
$updErr = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($updPath, [ref]$null, [ref]$updErr)
Check 'update.ps1 parses' ($null -eq $updErr -or $updErr.Count -eq 0) ($updErr | ForEach-Object { $_.Message } | Select-Object -First 1)
$updTxt = [System.IO.File]::ReadAllText($updPath, [System.Text.Encoding]::UTF8)
Check 'the default mode only reads' ($updTxt -match "mode = if \(\`$Apply\) \{ 'apply' \} else \{ 'check' \}") 'the script can no longer be trusted to report without writing'
Check 'a local copy ahead of upstream is left alone' ((($updTxt -match 'local ahead') -and ($updTxt -match 'never applied'))) 'nothing stops a downgrade to whatever upstream still has'
Check 'apply refuses to run on a downgrade' ((($updTxt -match '\$shouldApply = ') -and ($updTxt -match "update available\*"))) '-Apply would happily overwrite a newer local copy'
Check 'Force only unlocks the same version' ($updTxt -match '\$allowSame = \$Force') 'Force would also unlock a downgrade'
Check 'only .skills\<name> targets are accepted' ($updTxt -match "parentLeaf -eq '\.skills'") 'the guard would accept a repository as a target'
Check 'a working repository is refused' ($updTxt -match 'Join-Path \$full ''\.git''') '.git inside the target is not treated as "this is the repo, hands off"'
Check 'the release page is consulted too' (($updTxt -match 'releases/latest') -and ($updTxt -match 'zip')) 'a repo-only check cannot see deletions carried by a full-zip snapshot'
Check 'both sources are compared, not trusted' ((($updTxt -match 'Compare-VersionParts') -and ($updTxt -match 'the higher one was used'))) 'one source would silently win'
Check 'every write is proven to stay inside the copy' ($updTxt -match 'function Assert-Inside') 'a manifest entry with .. could write outside the target'
Check 'a failed batch rolls back' (($updTxt -match 'ROLLBACK FAILED') -and ($updTxt -match 'restore\.Add')) 'a half-updated tree is worse than an old one'
Check 'overwritten files are backed up first' ($updTxt -match "'cache\\update'") 'apply would overwrite without a copy to go back to'
Check 'everything is downloaded before anything is written' ($updTxt -match 'fetch everything first') 'a half-downloaded batch could start writing'
Check 'deletion needs -Prune' ((($updTxt -match '\$toPrune = if \(\$Prune\)') -and ($updTxt -match 'only -Prune removes them'))) 'upstream deletions would vanish local files silently'
Check 'a cold start retries instead of calling a good copy unreachable' ($updTxt -match 'function Test-TransientFailure') 'one 25s timeout on a cold handshake reported a working copy as [unreachable]'
Check 'a 4xx is an answer, not something to retry' ($updTxt -match '\$code -ge 400 -and \$code -lt 500') 'asking a 404 three times only delays the same answer by two sleeps'
Check 'a missing release and an unreadable release read differently' ((($updTxt -match 'this repo has published none') -and ($updTxt -match '\[unreadable: \{0\}\]'))) 'both used to print [none], so a 504 looked like "this repo has no release"'
Check 'the release state survives the cache' ((($updTxt -match 'release_state     = ''''') -and ($updTxt -match '\$report\.release_state = \[string\]\$cs\.release_state'))) 'a cached verdict would forget why there was no tag'
Check 'no zip is unpacked' (-not ($updTxt -match 'Expand-Archive|System\.IO\.Compression')) 'per-file fetch is what makes "only the changed files" true'
Check 'an inconsistent upstream is named, not guessed' ($updTxt -match 'upstream is inconsistent') 'a hash mismatch would read as a network problem or a local one'
Check 'the same-version verdict names both causes' (($updTxt -match 'without a version bump') -and ($updTxt -match 'out-of-order upload')) 'the agent would apply -Force when the real problem is a half-finished upload'
$manTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'scripts\install-manifest.ps1'), [System.Text.Encoding]::UTF8)
Check 'the manifest records a hash per file' ($manTxt -match 'sha256') 'bytes alone cannot see a same-size edit'
$manJson = Get-Content -LiteralPath (Join-Path $repo 'assets\install-manifest.json') -Raw -Encoding utf8 | ConvertFrom-Json
$noHash = @($manJson.files | Where-Object { -not $_.sha256 })
Check 'every shipped entry has a hash' ($noHash.Count -eq 0) ("entries without sha256: {0}" -f $noHash.Count)
Check 'the manifest still records sizes' (@($manJson.files | Where-Object { $_.bytes -gt 0 }).Count -eq @($manJson.files).Count) 'bytes were dropped instead of kept'
$skillTxt12 = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL tells agents to check before upgrading' ($skillTxt12 -match 'update\.ps1') 'an agent asked "is there a new version" has no script to run'
Check 'SKILL says a downgrade never happens' ($skillTxt12 -match '永不降级') 'the never-downgrade rule is not written down'
$readmeTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'), [System.Text.Encoding]::UTF8)
Check 'README documents the check command' ($readmeTxt -match 'update\.ps1 -Check') 'users are still told to re-download by hand'
Write-Output '--- 43. asking once a day, saying it once per release ---'
$updTxt2 = [System.IO.File]::ReadAllText($updPath, [System.Text.Encoding]::UTF8)
Check 'the check can be throttled' ($updTxt2 -match '\[int\]\$MaxAgeHours') 'every start would hit the network'
Check 'a young verdict is reused without a request' (($updTxt2 -match 'cached_age_hours') -and ($updTxt2 -match 'no request was made')) 'nothing reuses the stored verdict'
Check 'the cache keeps the exit code' ($updTxt2 -match 'exit \(\[int\]\$cs\.exit_code\)') 'a cached verdict would report success and hide an update'
Check 'apply never reads the cache' ($updTxt2 -match '\$MaxAgeHours -ge 0 -and -not \$Apply') '-Apply would write from a stale file list'
Check 'prompt and skip are recorded' (($updTxt2 -match '\[string\]\$MarkPrompted') -and ($updTxt2 -match '\[string\]\$MarkSkipped')) 'the same release would be announced on every run'
Check 'bookkeeping refuses to mix with a check' ($updTxt2 -match 'bookkeeping only') 'a mark would silently replace a real check'
Check 'the state lives under cache' ($updTxt2 -match "'cache\\update\\state\.json'") 'the verdict would land in the shipped tree'
Check 'an unreachable upstream is not remembered' ($updTxt2 -match 'if \(\$exitNow -ne 3\)') 'one dropped connection would silence a day of checks'
Check 'utc text round-trips unchanged' ($updTxt2 -match 'function Format-UtcText') 'the state file drifts into local date text'
$stateLeak = @($manJson.files | Where-Object { $_.path -like '*state.json*' })
Check 'the state file is not in the manifest' ($stateLeak.Count -eq 0) 'a runtime file could be shipped and diffed'
$skillTxt13 = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL throttles the check to one a day' ($skillTxt13 -match 'MaxAgeHours 24') 'the agent would query upstream on every start'
Check 'SKILL says one prompt per release' (($skillTxt13 -match 'MarkPrompted') -and ($skillTxt13 -match '不再提第二次')) 'the same version would be offered again and again'

Write-Output '--- 44. fillable fields are a three-way choice ---'
# Earlier groups delete their scratch folders, so the fixture folder is made again here.
New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null
function New-FillCfg([string]$name, [hashtable]$fillBlock) {
    $d = [ordered]@{ language = $langOk; genre = $genreOk; ai_work = $false; ai_tool = ''; license = $licOk; expected_lyric_lines = 4
        album_type = '专辑'; album_version = '录音室版'; member_package = 'on' }
    $obj = [ordered]@{
        artist = 'Tester'
        account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
        defaults = $d
        fill = $fillBlock
        release = [ordered]@{ unit = 'single'; name = 'SmokeSingle'; cover = 'cover.jpg'; cover_source = 'user'; release_date = 'auto'; schedule = 'once'; batch_size = 1 }
        tracks = @((New-Track 'Track01' $moodOk $sceneOk $lyrPath))
        notes_template = 'note'
    }
    $fp = Join-Path $cfgDir $name
    Write-JsonFile $fp ($obj | ConvertTo-Json -Depth 8)
    return $fp
}
# A field the form pre-fills by itself is a decision, not a constant: blank means "keep
# what the page shows", ai means "draft one and restate it", custom carries the value.
# Saying nothing at all must stay an error -- otherwise silence silently becomes "default".
$fillBlank = New-FillCfg 'fill-blank.json' @{ song_type = [ordered]@{ mode = 'blank' }; version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'ai' } }
$outBlank = (& (Join-Path $scripts 'check-config.ps1') -Config $fillBlank) -join "`n"
$codeBlank = $LASTEXITCODE
Check 'fill: blank passes and is reported as "keep the form value"' (($codeBlank -eq 0) -and ($outBlank -match 'keep what the form pre-filled')) "exit=$codeBlank"
$fillCustomBad = New-FillCfg 'fill-custom-bad.json' @{ song_type = [ordered]@{ mode = 'custom' }; version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'blank' } }
$outCustomBad = (& (Join-Path $scripts 'check-config.ps1') -Config $fillCustomBad) -join "`n"
$codeCustomBad = $LASTEXITCODE
Check 'fill: custom without a value is an error' (($codeCustomBad -eq 2) -and ($outCustomBad -match 'mode=custom but value is empty')) "exit=$codeCustomBad"
$fillCustom = New-FillCfg 'fill-custom.json' @{ song_type = [ordered]@{ mode = 'custom'; value = 'Original' }; version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'blank' } }
$outCustom = (& (Join-Path $scripts 'check-config.ps1') -Config $fillCustom) -join "`n"
$codeCustom = $LASTEXITCODE
Check 'fill: a custom value reaches the form verbatim' (($codeCustom -eq 0) -and ($outCustom -match 'Original')) "exit=$codeCustom"
$fillNone = New-FillCfg 'fill-none.json' @{}
$outNone = (& (Join-Path $scripts 'check-config.ps1') -Config $fillNone) -join "`n"
$codeNone = $LASTEXITCODE
Check 'fill: a cosmetic field left blank warns instead of blocking' ($outNone -match 'WARN\s+fill\.song_type\s+not answered and nothing assumed') 'a missing cosmetic answer still hard-blocks'
Check 'fill: a timed-out publish time falls back to publishing now' (($outNone -match 'WARN\s+fill\.publish_timing\s+not answered: the prompt timed out, so this runs as 立即发布') -and ($codeNone -eq 0)) "exit=$codeNone"
$ccTxt = [System.IO.File]::ReadAllText((Join-Path $scripts 'check-config.ps1'), [System.Text.Encoding]::UTF8)
Check 'the three fillable fields left the required list' ($ccTxt -match "needDefaults = @\('language', 'genre', 'ai_work', 'license'\)") 'a missing value would still be a hard error'
$dfTxt = [System.IO.File]::ReadAllText((Join-Path $scripts 'diff-form.ps1'), [System.Text.Encoding]::UTF8)
Check 'diff-form skips blank and ai fields' (($dfTxt -match "mode -eq 'custom'") -and ($dfTxt -match '\$want = \$null')) 'a blank field would be reported as a mismatch'
$profTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
Check 'profile offers the three-way choice for fillable fields' (($profTxt -match '"fill"') -and ($profTxt -match 'fill\.song_type') -and ($profTxt -match '"mode": "ai"')) 'the collector has no rule for these three'
$skillFillTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'SKILL.md'), [System.Text.Encoding]::UTF8)
Check 'SKILL forbids defaulting the three fillable fields' (($skillFillTxt -match '\u4E0D\u8BB8\u9ED8\u8BA4') -and ($skillFillTxt -match 'fill')) 'the agent would keep guessing these three'

# The page pre-fills six selection widgets. Each one is a decision the user makes,
# never a value the agent inherits from the page.
$fillSix = New-FillCfg 'fill-six.json' @{
    song_type = [ordered]@{ mode = 'ai' }; version = [ordered]@{ mode = 'blank' }
    publish_timing = [ordered]@{ mode = 'blank' }
}
$outSix = (& (Join-Path $scripts 'check-config.ps1') -Config $fillSix) -join "`n"
$codeSix = $LASTEXITCODE
# Nine questions belong to the profile step, before the first upload. Asking them
# while the form is already open is too late, so an unanswered one blocks the run.
$unanswered = Join-Path $cfgDir 'unanswered.json'
Write-JsonFile $unanswered ([ordered]@{
    artist = 'Tester'
    account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
    defaults = [ordered]@{ language = $langOk; genre = $genreOk; ai_work = $false; ai_tool = ''; license = $licOk; expected_lyric_lines = 4 }
    fill = [ordered]@{ song_type = [ordered]@{ mode = 'ai' }; version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'blank' } }
    release = [ordered]@{ unit = 'single'; name = 'SmokeSingle'; cover = 'cover.jpg'; cover_source = 'user'; release_date = 'auto'; schedule = 'once'; batch_size = 1 }
    tracks = @((New-Track 'Track01' $moodOk $sceneOk $lyrPath))
    notes_template = 'note'
} | ConvertTo-Json -Depth 8)
$outUn = (& (Join-Path $scripts 'check-config.ps1') -Config $unanswered) -join "`n"
$codeUn = $LASTEXITCODE
Check 'fill: an unanswered cosmetic widget no longer blocks (it warns)' ($outUn -match 'WARN\s+fill\.album_type') 'the cosmetic tier was not relaxed'
Check 'fill: a rights question left open (member package) still blocks' (($codeUn -eq 2) -and ($outUn -match 'ERROR\s+fill\.member_package')) "exit=$codeUn"
$assumedCfg = Join-Path $cfgDir 'assumed.json'
Write-JsonFile $assumedCfg ([ordered]@{
    artist = 'Tester'
    account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
    defaults = [ordered]@{ language = $langOk; genre = $genreOk; ai_work = $false; ai_tool = ''; license = $licOk; expected_lyric_lines = 4
        album_type = '专辑'; album_version = '录音室版'; song_type = '原创'; version = '录音室'
        assumed_by_agent = @('song_type', 'version') }
    fill = [ordered]@{ publish_timing = [ordered]@{ mode = 'blank' } }
    release = [ordered]@{ unit = 'single'; name = 'SmokeSingle'; cover = 'cover.jpg'; cover_source = 'user'; release_date = 'auto'; schedule = 'once'; batch_size = 1 }
    tracks = @((New-Track 'Track01' $moodOk $sceneOk $lyrPath))
    notes_template = 'note'
} | ConvertTo-Json -Depth 8)
$outAssumed = (& (Join-Path $scripts 'check-config.ps1') -Config $assumedCfg) -join "`n"
Check 'fill: an agent-assumed value is reported as unconfirmed, not as agreement' (($outAssumed -match 'assumed by the agent after the prompt timed out') -and ($outAssumed -match 'restate it before submit')) 'a timeout was recorded as consent'
Check 'the block says when to ask (before the first upload) and how' (($outNone -match 'before the first upload') -and ($outNone -match '1 ai / 2 custom / 3 blank')) 'the message does not say where the question belongs'
$fillBadSet = New-FillCfg 'fill-badset.json' @{
    song_type = [ordered]@{ mode = 'custom'; value = 'Remix Version' }
    version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'blank' }
}
& (Join-Path $scripts 'check-config.ps1') -Config $fillBadSet | Out-Null
$codeBadSet = $LASTEXITCODE
$outBadSet = (& (Join-Path $scripts 'check-config.ps1') -Config $fillBadSet) -join "`n"
Check 'fill: a value outside the closed set is an error, with the set shown' (($codeBadSet -eq 2) -and ($outBadSet -match 'not in the closed set')) "exit=$codeBadSet"
$fillAliasOk = New-FillCfg 'fill-alias.json' @{
    song_type = [ordered]@{ mode = 'blank' }
    version = [ordered]@{ mode = 'custom'; value = '原版' }
    publish_timing = [ordered]@{ mode = 'blank' }
}
& (Join-Path $scripts 'check-config.ps1') -Config $fillAliasOk | Out-Null
Check 'fill: a registered alias is accepted' ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
$enumAsk = Get-Content -LiteralPath (Join-Path $repo 'assets\platform-enums.json') -Raw -Encoding utf8 | ConvertFrom-Json
Check 'platform-enums lists the six ask-always controls' (@($enumAsk.field_tiers.ask_always).Count -eq 6) ("count=" + @($enumAsk.field_tiers.ask_always).Count)
Check 'platform-enums carries the ask rule as prose' ([bool]$enumAsk.field_tiers.ask_rule) 'no ask_rule'
$profAsk = [System.IO.File]::ReadAllText((Join-Path $repo 'references\profile.md'), [System.Text.Encoding]::UTF8)
Check 'profile makes the six widgets a must-ask' (($profAsk -match '选择框类字段') -and ($profAsk -match 'album_version') -and ($profAsk -match '不动默认')) 'profile still treats page defaults as consent'
Check 'SKILL counts eight invariants now' ($skillFillTxt -match '\u516B\u6761\u4E0D\u53D8\u91CF') 'heading still says seven'

# Language and genre are required but the form pre-fills neither, so the question is
# two-way: "ai" (agent picks and restates) or the user's own value. No third answer.
$lgFile = Join-Path $cfgDir 'lang-ai.json'
Write-JsonFile $lgFile ([ordered]@{
    artist = 'Tester'
    account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
    defaults = [ordered]@{ language = 'ai'; genre = 'ai'; ai_work = $false; ai_tool = ''; license = $licOk; expected_lyric_lines = 4
        album_type = '专辑'; album_version = '录音室版'; member_package = 'on' }
    fill = [ordered]@{ song_type = [ordered]@{ mode = 'blank' }; version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'blank' } }
    release = [ordered]@{ unit = 'single'; name = 'SmokeSingle'; cover = 'cover.jpg'; cover_source = 'user'; release_date = 'auto'; schedule = 'once'; batch_size = 1 }
    tracks = @((New-Track 'Track01' $moodOk $sceneOk $lyrPath))
    notes_template = 'note'
} | ConvertTo-Json -Depth 8)
$outLg = (& (Join-Path $scripts 'check-config.ps1') -Config $lgFile) -join "`n"
$codeLg = $LASTEXITCODE
Check 'language/genre: "ai" is an answer, not a typo' (($codeLg -eq 0) -and ($outLg -match 'ai: the agent picks')) "exit=$codeLg"

# The member package is pre-ticked by the page and asked on its own: ai / on / off.
$mpBase = @{ song_type = [ordered]@{ mode = 'blank' }; version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'blank' } }
$mpOff = New-FillCfg 'mp-off.json' ($mpBase + @{ member_package = [ordered]@{ mode = 'off' } })
$outMpOff = (& (Join-Path $scripts 'check-config.ps1') -Config $mpOff) -join "`n"
$codeMpOff = $LASTEXITCODE
Check 'member package: "off" is a real write, reported as clearing the tick' (($codeMpOff -eq 0) -and ($outMpOff -match 'clear the tick')) "exit=$codeMpOff"
$mpBad = New-FillCfg 'mp-bad.json' ($mpBase + @{ member_package = [ordered]@{ mode = 'maybe' } })
$outMpBad = (& (Join-Path $scripts 'check-config.ps1') -Config $mpBad) -join "`n"
$codeMpBad = $LASTEXITCODE
Check 'member package: an answer outside ai|on|off is an error' (($codeMpBad -eq 2) -and ($outMpBad -match 'unknown answer')) "exit=$codeMpBad"
Check 'member package: never asked blocks the run' ($outUn -match 'fill\.member_package' -and $outUn -match 'pre-ticked box is not a decision') 'a pre-ticked box would pass as consent'
# AI works have no member-package block on the income page, but the question is still
# one of the pre-upload nine: leaving it blank must stay an error, not a silent skip.
$mpAi = Join-Path $cfgDir 'mp-ai-unanswered.json'
$mpAiObj = [ordered]@{
    artist = 'Tester'
    account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
    defaults = [ordered]@{ language = $langOk; genre = $genreOk; ai_work = $true; ai_tool = 'Suno AI'; license = $licOk; expected_lyric_lines = 4
        album_type = '专辑'; album_version = '录音室版' }
    fill = @{ song_type = [ordered]@{ mode = 'blank' }; version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'blank' } }
    release = [ordered]@{ unit = 'single'; name = 'SmokeSingle'; cover = 'cover.jpg'; cover_source = 'user'; release_date = 'auto'; schedule = 'once'; batch_size = 1 }
    tracks = @((New-Track 'Track01' $moodOk $sceneOk $lyrPath))
    notes_template = 'note'
}
Write-JsonFile $mpAi ($mpAiObj | ConvertTo-Json -Depth 8)
$outMpAi = (& (Join-Path $scripts 'check-config.ps1') -Config $mpAi) -join "`n"
$codeMpAi = $LASTEXITCODE
Check 'member package: an AI work is not asked at all (no block on the page)' (($outMpAi -match 'n/a: AI works have no member-package block') -and -not ($outMpAi -match 'not answered: ask it on its own')) 'an AI work was still forced to answer'
$mpAiOn = Join-Path $cfgDir 'mp-ai-on.json'
$mpAiObj2 = [ordered]@{
    artist = 'Tester'
    account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
    defaults = [ordered]@{ language = $langOk; genre = $genreOk; ai_work = $true; ai_tool = 'Suno AI'; license = $licOk; expected_lyric_lines = 4
        album_type = '专辑'; album_version = '录音室版'; member_package = 'on' }
    fill = @{ song_type = [ordered]@{ mode = 'blank' }; version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'blank' } }
    release = [ordered]@{ unit = 'single'; name = 'SmokeSingle'; cover = 'cover.jpg'; cover_source = 'user'; release_date = 'auto'; schedule = 'once'; batch_size = 1 }
    tracks = @((New-Track 'Track01' $moodOk $sceneOk $lyrPath))
    notes_template = 'note'
}
Write-JsonFile $mpAiOn ($mpAiObj2 | ConvertTo-Json -Depth 8)
$outMpAiOn = (& (Join-Path $scripts 'check-config.ps1') -Config $mpAiOn) -join "`n"
Check 'member package: an answer on an AI work is recorded but flagged as inert' ($outMpAiOn -match 'has no effect on an AI work') 'a meaningless answer was reported as if it took effect'
$enumMp = $enumAsk.field_tiers.ask_member_package
Check 'platform-enums carries the member-package question' ((@($enumMp.modes).Count -eq 3) -and (@($enumMp.answers).Count -eq 3)) 'no ai/on/off in platform-enums'
Check 'member package is scoped to original non-AI songs' (([string]$enumMp.note -match '只对原创非AI歌曲问') -and ([string]$enumMp.note -match 'AI 作品')) 'the note does not scope the question to non-AI songs'
# 授权卡面按作品类型分成两套，校验也得跟着走：AI 作品认 AI 那套卡名。
$licAiCfg = New-FillCfg 'license-ai.json' $mpBase
$licAiJson = [System.IO.File]::ReadAllText($licAiCfg, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$licAiJson.defaults.ai_work = $true
$licAiJson.defaults.ai_tool = 'Suno AI'
$licAiJson.defaults.license = '非独家永久授权'
$licAiJson.account.ai_agreement_accepted = $true
Write-JsonFile $licAiCfg ($licAiJson | ConvertTo-Json -Depth 8)
$outLicAi = (& (Join-Path $scripts 'check-config.ps1') -Config $licAiCfg) -join "`n"
Check 'license: the AI card wording passes on an AI work' ($outLicAi -match 'defaults\.license\s+非独家永久授权') 'the AI card set is not consulted'
$licAiBadCfg = New-FillCfg 'license-ai-bad.json' $mpBase
$licAiBadJson = [System.IO.File]::ReadAllText($licAiBadCfg, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$licAiBadJson.defaults.ai_work = $true
$licAiBadJson.defaults.ai_tool = 'Suno AI'
$licAiBadJson.defaults.license = '非独家歌曲授权'
$licAiBadJson.account.ai_agreement_accepted = $true
Write-JsonFile $licAiBadCfg ($licAiBadJson | ConvertTo-Json -Depth 8)
$outLicAiBad = (& (Join-Path $scripts 'check-config.ps1') -Config $licAiBadCfg) -join "`n"
Check 'license: a non-AI card name is flagged on an AI work' ($outLicAiBad -match 'not in the captured list') 'the wrong card set was accepted'
Check 'platform-enums marks language/genre as a two-way question' (@($enumAsk.field_tiers.ask_two_way).Count -eq 2) ("count=" + @($enumAsk.field_tiers.ask_two_way).Count)
$pbTxt = [System.IO.File]::ReadAllText((Join-Path $repo 'references\upload-playbook.md'), [System.Text.Encoding]::UTF8)
Check 'playbook: only the in-site note is a hard requirement' (($pbTxt -match '\u53EA\u6709\u7AD9\u5185\u7B14\u8BB0\u662F\u786C\u5FC5\u586B') -and (-not ($pbTxt -match '\u4E24\u8005\u81F3\u5C11\u586B\u4E00\u4E2A'))) 'the old "at least one of the two" rule still stands'
# The backend mixes three strings that look alike: account nickname, user id, and
# artist name. Only the third is a credit, and some pages show the id instead.
$extractArtist = Join-Path $repo 'scripts\cdp\extract-artist.js'
Check 'extract-artist.js exists' (Test-Path -LiteralPath $extractArtist) 'missing scripts/cdp/extract-artist.js'
$eaTxt = if (Test-Path -LiteralPath $extractArtist) { [System.IO.File]::ReadAllText($extractArtist, [System.Text.Encoding]::UTF8) } else { '' }
Check 'extract-artist reads G_ARTIST_INFO first' ($eaTxt -match 'G_ARTIST_INFO' -and $eaTxt -match 'artistName') 'the extractor would guess from the page text'
Check 'extract-artist flags a numeric name as suspicious' ($eaTxt -match 'suspicious' -and $eaTxt -match '\\d\+') 'a user id would pass as an artist name'
$identDoc = Join-Path $repo 'references\artist-identity.md'
Check 'artist-identity.md documents the three-way mix-up' ((Test-Path -LiteralPath $identDoc) -and ([System.IO.File]::ReadAllText($identDoc, [System.Text.Encoding]::UTF8) -match 'G_ARTIST_INFO')) 'no reference for where the artist name comes from'
$artistIdCfg = Join-Path $cfgDir 'artist-id.json'
Write-JsonFile $artistIdCfg ([ordered]@{
    artist = '52812115'
    account = [ordered]@{ verified = $true; ai_agreement_accepted = $false }
    defaults = [ordered]@{ language = $langOk; genre = $genreOk; ai_work = $false; ai_tool = ''; license = $licOk; expected_lyric_lines = 4
        album_type = '专辑'; album_version = '录音室版'; member_package = 'on' }
    fill = [ordered]@{ song_type = [ordered]@{ mode = 'blank' }; version = [ordered]@{ mode = 'blank' }; publish_timing = [ordered]@{ mode = 'blank' } }
    release = [ordered]@{ unit = 'single'; name = 'SmokeSingle'; cover = 'cover.jpg'; cover_source = 'user'; release_date = 'auto'; schedule = 'once'; batch_size = 1 }
    tracks = @((New-Track 'Track01' $moodOk $sceneOk $lyrPath))
    notes_template = 'note'
} | ConvertTo-Json -Depth 8)
$outAid = (& (Join-Path $scripts 'check-config.ps1') -Config $artistIdCfg) -join "`n"
$codeAid = $LASTEXITCODE
Check 'check-config refuses an id in the artist field' (($codeAid -eq 2) -and ($outAid -match 'looks like a user/artist id')) "exit=$codeAid"
Check 'check-config warns when artist_id is missing' ($outSix -match 'artist_id' -and $outSix -match 'names collide') 'name collisions would go unnoticed'

Write-Output '---'
Write-Output ("RESULT: {0} passed, {1} failed" -f $pass, $fail)
# The docs quote this total, and they have gone stale twice. Comparing after the fact
# (instead of inside a Check) is the only way to compare against the real count without
# the assertion changing the count it asserts on.
$docReadme = Join-Path $repo 'README.md'
if (Test-Path -LiteralPath $docReadme) {
    $docTxt = [System.IO.File]::ReadAllText($docReadme, [System.Text.Encoding]::UTF8)
    $docNum = @([regex]::Matches($docTxt, '逻辑自测，(\d+) 项') | ForEach-Object { $_.Groups[1].Value })
    $total = $pass + $fail
    if ($docNum.Count -eq 1 -and $docNum[0] -ne [string]$total) {
        Write-Output ("STALE: README says {0} checks, this run has {1} -- update README and SKILL.md" -f $docNum[0], $total)
    }
}
if ($fail -gt 0) { exit 1 }
Write-Output 'ALL CHECKS PASSED'
exit 0
