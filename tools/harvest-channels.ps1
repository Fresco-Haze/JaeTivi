[CmdletBinding()]
param([string] $Out = 'web\api\channels.json', [int] $Max = 60)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
$srcs = @('uk','us','de','fr','ca','au')
$seen = @{}
$chans = New-Object System.Collections.Generic.List[object]
$wc = New-Object System.Net.WebClient
$wc.Headers.Add('User-Agent', $UA)

foreach ($c in $srcs) {
    try { $text = $wc.DownloadString("https://iptv-org.github.io/iptv/countries/$c.m3u") } catch { continue }
    $lines = $text -split "`n"
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i].Trim()
        if (-not $l.StartsWith('#EXTINF')) { continue }
        $name = ($l -split ',')[-1].Trim()
        if (-not $name -or $seen.ContainsKey($name)) { continue }
        $url = ''
        for ($j = $i + 1; $j -lt [Math]::Min($i + 4, $lines.Count); $j++) {
            $n = $lines[$j].Trim()
            if ($n -and -not $n.StartsWith('#')) { $url = $n; break }
        }
        if ($url -notmatch '^https?://') { continue }
        $logo = [regex]::Match($l, 'tvg-logo="([^"]*)"').Groups[1].Value
        $seen[$name] = $true
        $chans.Add([pscustomobject]@{ name = $name; logo = $logo; url = $url })
    }
}

$ranked = @($chans | Sort-Object { if ($_.name -match 'news|sport|espn|bein|eurosport|sky|24') { 0 } else { 1 } })
$pick = @($ranked | Select-Object -First $Max)
$payload = [pscustomobject]@{ generated = (Get-Date).ToUniversalTime().ToString('o'); count = $pick.Count; channels = $pick }
New-Item -ItemType Directory -Force (Split-Path -Parent $Out) | Out-Null
$payload | ConvertTo-Json -Depth 5 | Set-Content -Path $Out -Encoding UTF8
Write-Host ("wrote {0} channels" -f $pick.Count)
