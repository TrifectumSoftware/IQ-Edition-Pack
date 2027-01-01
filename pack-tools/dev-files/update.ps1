# Pull the latest NTM IQ Edition Pack into this dev workspace (Windows).
# Player-specific options/configs are preserved.
param([switch]$Force)
$ErrorActionPreference = "Stop"
$Base = Split-Path -Parent $MyInvocation.MyCommand.Path
$Repo = Join-Path $Base "minecraft"
if (-not (Test-Path -LiteralPath (Join-Path $Repo ".git"))) { throw "missing git repo: $Repo" }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "git not found" }

$PlayerPaths = @(
    "options.txt", "optionsshaders.txt", "optionsof.txt", "optionsnf.txt",
    "options_shaders.cfg", "options_skinport.txt",
    "localconfig.cfg", "usernamecache.json", "knownkeys.txt", "settings.rtg", "servers.dat",
    "config/rightproperguiscale.cfg",
    "config/angelica-options.json", "config/angelica.cfg",
    "config/angelica-compat.cfg", "config/angelica-modules.cfg",
    "config/InGameInfoXML.cfg", "config/InGameInfoXML",
    "config/NEI/client.cfg", "config/NEI/guidfilters.cfg", "config/NEI/guicraftablesblacklist.cfg",
    "config/Schematica.cfg", "config/betterquesting/questbook.cfg",
    "journeymap/config"
)
$Backup = Join-Path $Base ".dev-update-player-backup"
if (Test-Path -LiteralPath $Backup) { Remove-Item -LiteralPath $Backup -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Force -Path $Backup | Out-Null

function Copy-RelPath([string]$SrcRoot, [string]$DstRoot, [string]$Rel) {
    $src = Join-Path $SrcRoot ($Rel -replace '/', '\')
    if (-not (Test-Path -LiteralPath $src)) { return }
    $dst = Join-Path $DstRoot ($Rel -replace '/', '\')
    $parent = Split-Path -Parent $dst
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    try {
        if (Test-Path -LiteralPath $src -PathType Container) {
            if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force -ErrorAction SilentlyContinue }
            Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force -ErrorAction SilentlyContinue
        } else {
            Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction SilentlyContinue
        }
    } catch { }
}

function Test-PackContentPath([string]$Rel) {
    return ($Rel -like "config/betterquesting/*" -or $Rel -like "config/hbmConfig/*" -or $Rel -like "config/hbmRecipes/*" -or $Rel -like "config/mod-director/*" -or $Rel -like "config/txloader/*")
}

function Snapshot-PlayerFiles {
    foreach ($rel in $PlayerPaths) { Copy-RelPath $Repo $Backup $rel }
    foreach ($rel in @(& git -C $Repo diff --name-only HEAD -- config journeymap serverutilities 2>$null)) {
        if (-not $rel) { continue }
        if (Test-PackContentPath $rel) { continue }
        Copy-RelPath $Repo $Backup $rel
    }
}

function Restore-PlayerFiles {
    if (-not (Test-Path -LiteralPath $Backup -PathType Container)) { return }
    foreach ($rel in $PlayerPaths) {
        $src = Join-Path $Backup ($rel -replace '/', '\')
        if (-not (Test-Path -LiteralPath $src)) { continue }
        Copy-RelPath $Backup $Repo $rel
    }
    Get-ChildItem -LiteralPath $Backup -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
        $rel = $_.FullName.Substring($Backup.Length).TrimStart('\', '/') -replace '\\', '/'
        if (Test-PackContentPath $rel) { return }
        Copy-RelPath $Backup $Repo $rel
    }
}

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
Snapshot-PlayerFiles
if ($Force) {
    $status = (& git -C $Repo status --porcelain | Out-String).Trim()
    if ($status) {
        & git -C $Repo diff | Out-File -Encoding utf8 (Join-Path $Base ".dev-update-local.patch")
        Write-Host "Backed up local tracked changes to .dev-update-local.patch"
    }
    & git -C $Repo reset --hard $newSha
    if ($LASTEXITCODE -ne 0) { throw "git reset failed" }
    Restore-PlayerFiles
    $desc = (& git -C $Repo log -1 --format="%h %s" | Out-String).Trim()
    Write-Host "Reset workspace to latest: $desc (player options/configs preserved)"
} else {
    & git -C $Repo merge --ff-only $newSha
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Local changes conflict with the update. Re-run with -Force (preserves player options/configs and saves a patch backup) or commit/stash your changes." -ForegroundColor Red
        exit 1
    }
    Restore-PlayerFiles
    $desc = (& git -C $Repo log -1 --format="%h %s" | Out-String).Trim()
    Write-Host "Updated workspace to: $desc (player options/configs preserved)"
}
