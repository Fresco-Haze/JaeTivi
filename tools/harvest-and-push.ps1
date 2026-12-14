Set-Location 'C:\dev\JaeTivi'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$log = 'tools\harvest.log'
"=== $(Get-Date -Format o) ===" | Add-Content $log -Encoding UTF8

function Get-Sig {
    $j = Get-Content 'web\api\streams.json' -Raw | ConvertFrom-Json
    ($j.events | ForEach-Object { "$($_.id):$($_.streams -join ',')" }) -join '|'
}

$before = Get-Sig
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\harvest-football.ps1 *>&1 | Add-Content $log -Encoding UTF8
$after = Get-Sig

if ($before -eq $after) {
    'no change' | Add-Content $log -Encoding UTF8
    exit 0
}

git add web/api/streams.json 2>&1 | Add-Content $log -Encoding UTF8
git -c user.name=harvester -c user.email=harvester@local commit -q -m "chore: refresh streams"
git push -q 2>&1 | Add-Content $log -Encoding UTF8
npx --yes wrangler pages deploy web --project-name jaetivi-site --branch my-changes --commit-dirty=true *>&1 | Add-Content $log -Encoding UTF8


