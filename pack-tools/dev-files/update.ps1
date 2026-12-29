# Pull the latest NTM IQ Edition Pack into this dev workspace (Windows).
param([switch]$Force)
$ErrorActionPreference = "Stop"
$Base = Split-Path -Parent $MyInvocation.MyCommand.Path
$Repo = Join-Path $Base "minecraft"
if (-not (Test-Path -LiteralPath (Join-Path $Repo ".git"))) { throw "missing git repo: $Repo" }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "git not found" }
Write-Host "Fetching origin/main..."
& git -C $Repo fetch origin main
if ($LASTEXITCODE -ne 0) { throw "git fetch failed" }
$newSha = (& git -C $Repo rev-parse FETCH_HEAD | Out-String).Trim()
$oldSha = (& git -C $Repo rev-parse HEAD | Out-String).Trim()
if ($oldSha -eq $newSha) {
    $desc = (& git -C $Repo log -1 --format="%h %s" | Out-String).Trim()
    Write-Host "Already up to date: $desc"
    exit 0
}
if ($Force) {
    $status = (& git -C $Repo status --porcelain | Out-String).Trim()
    if ($status) {
        & git -C $Repo diff | Out-File -Encoding utf8 (Join-Path $Base ".dev-update-local.patch")
        Write-Host "Backed up local tracked changes to .dev-update-local.patch"
    }
    & git -C $Repo reset --hard $newSha
    if ($LASTEXITCODE -ne 0) { throw "git reset failed" }
    $desc = (& git -C $Repo log -1 --format="%h %s" | Out-String).Trim()
    Write-Host "Reset workspace to latest: $desc"
} else {
    & git -C $Repo merge --ff-only $newSha
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Local changes conflict with the update. Re-run with -Force (saves a patch backup) or commit/stash your changes." -ForegroundColor Red
        exit 1
    }
    $desc = (& git -C $Repo log -1 --format="%h %s" | Out-String).Trim()
    Write-Host "Updated workspace to: $desc"
}
