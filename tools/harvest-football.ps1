#Requires -Version 5.1
<#
.SYNOPSIS
  Harvest live football fixtures and gooz stream IDs from mybuffstreams.plus.

.EXAMPLE
  .\tools\harvest-football.ps1 -Dry
  .\tools\harvest-football.ps1
#>
[CmdletBinding()]
param(
    [string[]] $Listing = @('https://mybuffstreams.plus/soccer-live-streams'),
    [int]      $DelayMs = 400,
    [string]   $Out     = 'web\api\streams.json',
    [switch]   $Dry
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'

# /{competition}/{home}-{away}/{matchId}  -- host and quotes optional
$LinkRe    = 'href=["''](?:https://mybuffstreams\.plus)?/([a-z0-9-]+)/([a-z0-9-]+)/(\d+)["'']'
$StreamRes = @(
    'new-stream-embed/(\d+)'
    "changeStream\(\s*'(\d+)'"
    'changeStream\(\s*"(\d+)"'
    'stream-btn-(\d+)'
)

function Get-Page {
    param([string] $Url, [int] $Attempt = 0)
    try {
        $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 20 -Headers @{
            'User-Agent' = $UA
            'Accept'     = 'text/html,application/xhtml+xml'
            'Referer'    = 'https://mybuffstreams.plus/'
        }
        return $r.Content
    }
    catch {
        if ($Attempt -lt 2) {
            Start-Sleep -Milliseconds (700 * ($Attempt + 1))
            return Get-Page -Url $Url -Attempt ($Attempt + 1)
        }
        throw
    }
}

function ConvertTo-Pretty {
    param([string] $Slug)
    $acr = @('fc','cf','sc','ac','ud','sv','ss','as','us','afc','psv','vfl','vfb','tsg','fsv','cd','ca','sd','rc','cs','bk','if','ff','acf','ssc')
    $low = @('del','de','la','le','los','las','el','di','da','van','von','and','of','the','y','e')
    ($Slug -split '-' | ForEach-Object {
        if ($acr -contains $_) { $_.ToUpper() }
        elseif ($low -contains $_) { $_ }
        elseif ($_.Length -eq 1) { $_.ToUpper() }
        else { $_.Substring(0,1).ToUpper() + $_.Substring(1) }
    }) -join ' '
}

$CompNames = @{
    'uefa-champions-league'  = 'UEFA Champions League'
    'uefa-europa-league'     = 'UEFA Europa League'
    'uefa-conference-league' = 'UEFA Conference League'
    'premier-league'         = 'Premier League'
    'la-liga'                = 'La Liga'
    'serie-a'                = 'Serie A'
    'bundesliga'             = 'Bundesliga'
    'ligue-1'                = 'Ligue 1'
}

function ConvertTo-Clean {
    param([string] $s)
    if (-not $s) { return $s }
    return [System.Net.WebUtility]::HtmlDecode($s).Trim()
}

function Get-StreamIds {
    param([string] $Html)
    $ids = New-Object System.Collections.Generic.HashSet[string]
    foreach ($re in $StreamRes) {
        foreach ($m in [regex]::Matches($Html, $re, 'IgnoreCase')) {
            [void]$ids.Add($m.Groups[1].Value)
        }
    }
    return @($ids)
}

# ---- harvest listings ----
$events = [ordered]@{}

foreach ($url in $Listing) {
    try {
        $html = Get-Page -Url $url
        $n = 0
        foreach ($m in [regex]::Matches($html, $LinkRe, 'IgnoreCase')) {
            $comp = $m.Groups[1].Value
            $slug = $m.Groups[2].Value
            $id   = $m.Groups[3].Value
            if ($events.Contains($id)) { continue }
            $events[$id] = [pscustomobject]@{
                id              = $id
                sport           = 'football'
                competition     = $comp
                competitionName = $(if ($CompNames.ContainsKey($comp)) { $CompNames[$comp] } else { ConvertTo-Pretty $comp })
                slug            = $slug
                title           = ConvertTo-Pretty $slug
                homeBadge       = $null
                awayBadge       = $null
                home            = $null
                away            = $null
                page            = "https://mybuffstreams.plus/$comp/$slug/$id"
                status          = $null
                score           = $null
                startsAt        = $null
                streams         = @()
                playlist        = @()
            }
            $n++
        }
        Write-Host ("listing {0} -> {1} fixtures" -f $url, $n) -ForegroundColor Cyan
        if ($n -gt 0) {
            $first = $events.Values | Select-Object -First 1
            Write-Host ("  first: {0}  {1}" -f $first.id, $first.page) -ForegroundColor DarkGray
        }
    }
    catch {
        Write-Warning ("listing failed {0}: {1}" -f $url, $_.Exception.Message)
    }
}

if ($events.Count -eq 0) {
    Write-Host 'no fixtures found' -ForegroundColor Red
    exit 2
}

# ---- fetch match pages ----
$all = @($events.Values)
Write-Host ("fetching {0} match pages" -f $all.Count) -ForegroundColor Cyan

$i = 0
foreach ($e in $all) {
    $i++
    Write-Progress -Activity 'Harvesting streams' -Status $e.id -PercentComplete (($i / $all.Count) * 100)
    try {
        $html = Get-Page -Url $e.page

        # team names come from the page, not the slug
        $teams = [regex]::Matches($html, 'class="event-team">[\s\S]{0,300}?<h5>([^<]+)</h5>')
        if ($teams.Count -eq 2) {
            $e.home  = ConvertTo-Clean $teams[0].Groups[1].Value
            $e.away  = ConvertTo-Clean $teams[1].Groups[1].Value
            $e.title = "$($e.home) vs $($e.away)"
        }

        $badges = [regex]::Matches($html, 'class="event-team">[\s\S]{0,300}?<img[^>]*src="([^"]+)"')
        if ($badges.Count -eq 2) {
            $e.homeBadge = $badges[0].Groups[1].Value
            $e.awayBadge = $badges[1].Groups[1].Value
        }

        $sm = [regex]::Match($html, 'class="event-status">([^<]{1,20})<')
        if ($sm.Success) { $e.status = ConvertTo-Clean $sm.Groups[1].Value }

        $scores = [regex]::Matches($html, 'class="score">(\d+)<')
        if ($scores.Count -eq 2) { $e.score = "$($scores[0].Groups[1].Value)-$($scores[1].Groups[1].Value)" }

        $cd = [regex]::Match($html, 'countDownDate\s*=\s*(\d+)')
        if ($cd.Success) {
            $e.startsAt = ([datetime]'1970-01-01T00:00:00Z').AddSeconds([int64]$cd.Groups[1].Value).ToString('o')
        }

        $e.streams  = @(Get-StreamIds -Html $html)
        $e.playlist = @($e.streams | ForEach-Object { "https://chatgpt.hereisman.net/playlist/$_/load-playlist-multi" })

        Write-Host ("  {0} {1} -> {2} stream(s)" -f $e.id, $e.title, $e.streams.Count)
    }
    catch {
        Write-Host ("  {0} FAILED: {1}" -f $e.id, $_.Exception.Message) -ForegroundColor Yellow
    }
    Start-Sleep -Milliseconds $DelayMs
}
Write-Progress -Activity 'Harvesting streams' -Completed

# ---- carry forward prior stream ids on failure ----
$prior = @{}
if (Test-Path $Out) {
    try {
        $old = Get-Content $Out -Raw | ConvertFrom-Json
        foreach ($o in $old.events) { $prior[$o.id] = $o }
    } catch {}
}
foreach ($e in $all) {
    if ($e.streams.Count -eq 0 -and $prior.ContainsKey($e.id) -and $prior[$e.id].streams.Count -gt 0) {
        $e.streams  = @($prior[$e.id].streams)
        $e.playlist = @($prior[$e.id].playlist)
    }
}

$cutoff = (Get-Date).AddHours(-3)
$all = @($all | Where-Object {
    $_.streams.Count -gt 0 -or -not $_.startsAt -or ([datetime]$_.startsAt) -gt $cutoff
})

$live = @($all | Where-Object { $_.streams.Count -gt 0 })

$payload = [pscustomobject]@{
    generated = (Get-Date).ToUniversalTime().ToString('o')
    source    = 'mybuffstreams.plus'
    count     = $live.Count
    events    = @($all | Sort-Object -Property @{ Expression = { $_.streams.Count }; Descending = $true })
}

if ($Dry) {
    $payload | ConvertTo-Json -Depth 6
}
else {
    $dir = Split-Path -Parent $Out
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    $payload | ConvertTo-Json -Depth 6 | Set-Content -Path $Out -Encoding UTF8
    Write-Host ("wrote {0} ({1} with streams, {2} total)" -f $Out, $live.Count, $all.Count) -ForegroundColor Green
}

if ($live.Count -eq 0) { Write-Host "no streams yet (pre-kickoff?)" -ForegroundColor Yellow; exit 0 } else { exit 0 }






