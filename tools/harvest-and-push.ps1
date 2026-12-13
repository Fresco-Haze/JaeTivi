Set-Location 'C:\dev\JaeTivi'
$log = 'tools\harvest.log'
"=== $(Get-Date -Format o) ===" | Add-Content $log
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\harvest-football.ps1 *>> $log
git add web/api/streams.json 2>&1 | Add-Content $log
git diff --cached --quiet
if ($LASTEXITCODE -ne 0) {
    git -c user.name=harvester -c user.email=harvester@local commit -q -m "chore: refresh streams"
    git push -q 2>&1 | Add-Content $log
    npx wrangler pages deploy web --project-name jaetivi-site --branch my-changes --commit-dirty=true *>> $log
}
