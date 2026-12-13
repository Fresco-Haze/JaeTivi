Set-Location 'C:\dev\JaeTivi'
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\harvest-football.ps1 | Out-Null
git add web/api/streams.json
git diff --cached --quiet
if ($LASTEXITCODE -ne 0) {
    git -c user.name=harvester -c user.email=harvester@local commit -q -m "chore: refresh streams"
    git push -q
}
