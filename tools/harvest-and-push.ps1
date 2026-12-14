Set-Location 'C:\dev\JaeTivi'
$log = 'tools\harvest.log'
"=== $(Get-Date -Format o) ===" | Add-Content $log

function Get-Sig {
    $j = Get-Content 'web\api\streams.json' -Raw | ConvertFrom-Json
    ($j.events | ForEach-Object { "$($_.id):$($_.streams -join ',')" }) -join '|'
}

$before = Get-Sig
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\harvest-football.ps1 *>> $log
$after = Get-Sig

if ($before -eq $after) {
    'no change' | Add-Content $log
    exit 0
}

git add web/api/streams.json 2>&1 | Add-Content $log
git -c user.name=harvester -c user.email=harvester@local commit -q -m "chore: refresh streams"
git push -q 2>&1 | Add-Content $log
npx --yes wrangler pages deploy web --project-name jaetivi-site --branch my-changes --commit-dirty=true *>> $log
