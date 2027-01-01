# Launch the NTM IQ Edition Pack dev workspace with PrismLauncher (Windows).
# See README-DEV.md.
$ErrorActionPreference = "Stop"

$Base = Split-Path -Parent $MyInvocation.MyCommand.Path
$InstanceId = "IQ-Edition-Pack"
$PrismRoot = if ($env:DEV_PRISM_ROOT) { $env:DEV_PRISM_ROOT } else { Join-Path $Base ".dev-prism" }
$InstanceDir = Join-Path $PrismRoot "instances\$InstanceId"
$JavaDir = Join-Path $Base ".dev-java"
$PlayerName = if ($env:DEV_USERNAME) { $env:DEV_USERNAME } else { "Dev" }

function Write-Log([string]$Message) {
    Write-Host "[IQ-Dev] $Message"
}

function Sync-LauncherFiles {
    $dev = Join-Path $Base "minecraft\pack-tools\dev-files"
    if (-not (Test-Path -LiteralPath $dev -PathType Container)) { return }
    foreach ($name in @("launch.ps1","launch.sh","launch.bat","update.ps1","update.sh","update.bat","README-DEV.md")) {
        $src = Join-Path $dev $name
        if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { continue }
        $dst = Join-Path $Base $name
        try {
            $need = $true
            if (Test-Path -LiteralPath $dst -PathType Leaf) {
                $need = ((Get-FileHash -Algorithm SHA256 -LiteralPath $src).Hash -ne (Get-FileHash -Algorithm SHA256 -LiteralPath $dst).Hash)
            }
            if ($need) { Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop }
        } catch { }
    }
}

function Write-PatchFile([string]$Path, [string]$Text) {
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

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

function Test-PackContentPath([string]$Rel) {
    return ($Rel -like "config/betterquesting/*" -or $Rel -like "config/hbmConfig/*" -or $Rel -like "config/hbmRecipes/*" -or $Rel -like "config/mod-director/*" -or $Rel -like "config/txloader/*")
}

function Test-PlayerPath([string]$Rel) {
    if ($Rel -in @("options.txt","optionsshaders.txt","optionsof.txt","optionsnf.txt","options_shaders.cfg","options_skinport.txt","localconfig.cfg","usernamecache.json","knownkeys.txt","settings.rtg","servers.dat")) { return $true }
    if ($Rel -in @("config/rightproperguiscale.cfg","config/angelica-options.json","config/angelica.cfg","config/angelica-compat.cfg","config/angelica-modules.cfg","config/InGameInfoXML.cfg","config/NEI/client.cfg","config/NEI/guidfilters.cfg","config/NEI/guicraftablesblacklist.cfg","config/Schematica.cfg","config/betterquesting/questbook.cfg")) { return $true }
    if ($Rel -like "config/InGameInfoXML/*" -or $Rel -like "journeymap/config/*") { return $true }
    return $false
}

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

function Snapshot-PlayerFiles([string]$Repo, [string]$Dest) {
    New-Item -ItemType Directory -Force -Path $Dest | Out-Null
    foreach ($rel in $PlayerPaths) { Copy-RelPath $Repo $Dest $rel }
    foreach ($rel in @(& git -C $Repo diff --name-only HEAD -- config journeymap serverutilities 2>$null)) {
        if (-not $rel) { continue }
        if (Test-PackContentPath $rel) { continue }
        Copy-RelPath $Repo $Dest $rel
    }
}

function Restore-PlayerFiles([string]$Repo, [string]$Backup) {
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

function Get-QuestDiff([string]$Repo, [string]$RevSpec) {
    $paths = @(
        "config/betterquesting/DefaultQuests",
        "config/betterquesting/resources",
        "config/betterquesting/DefaultQuests.json.gz",
        "config/betterquesting/DefaultQuests.json"
    )
    $gitArgs = @("-C", $Repo, "diff", "--binary")
    if ($RevSpec) { $gitArgs += $RevSpec }
    $gitArgs += "--"
    $gitArgs += $paths
    return (& git @gitArgs 2>$null | Out-String)
}

function Repair-PackUpdate {
    $repo = Join-Path $Base "minecraft"
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backup = Join-Path $Base ".dev-update-backups\$stamp"
    $untrackedDir = Join-Path $backup "untracked"
    New-Item -ItemType Directory -Force -Path $untrackedDir | Out-Null
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $diff = (& git -C $repo diff HEAD --binary 2>$null | Out-String)
    [System.IO.File]::WriteAllText((Join-Path $backup "local.patch"), $diff, $utf8)
    $status = (& git -C $repo status --porcelain 2>$null | Out-String)
    [System.IO.File]::WriteAllText((Join-Path $backup "status.txt"), $status, $utf8)
    $oldHead = (& git -C $repo rev-parse HEAD 2>$null | Out-String).Trim()
    if ($oldHead) { $null = & git -C $repo branch -f "update-backup-$stamp" $oldHead 2>&1 }
    $optionsFile = Join-Path $repo "options.txt"
    if (Test-Path -LiteralPath $optionsFile -PathType Leaf) {
        Copy-Item -LiteralPath $optionsFile -Destination (Join-Path $backup "options.txt") -Force
    }
    Snapshot-PlayerFiles $repo (Join-Path $backup "player")
    $untracked = @(& git -C $repo ls-files --others --exclude-standard 2>$null)
    foreach ($rel in $untracked) {
        if (-not $rel) { continue }
        $src = Join-Path $repo $rel
        $dst = Join-Path $untrackedDir $rel
        if (Test-Path -LiteralPath $src -PathType Leaf) {
            $parent = Split-Path -Parent $dst
            if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            try { Copy-Item -LiteralPath $src -Destination $dst -Force } catch { }
        }
    }
    $localQuest = Join-Path $backup "local-quest"
    New-Item -ItemType Directory -Force -Path $localQuest | Out-Null
    foreach ($qname in @("DefaultQuests","resources")) {
        $qsrc = Join-Path (Join-Path $repo "config\betterquesting") $qname
        if (Test-Path -LiteralPath $qsrc -PathType Container) {
            try { Copy-Item -LiteralPath $qsrc -Destination (Join-Path $localQuest $qname) -Recurse -Force } catch { }
        }
    }
    foreach ($qfile in @("DefaultQuests.json.gz","DefaultQuests.json")) {
        $qsrc = Join-Path (Join-Path $repo "config\betterquesting") $qfile
        if (Test-Path -LiteralPath $qsrc -PathType Leaf) {
            try { Copy-Item -LiteralPath $qsrc -Destination (Join-Path $localQuest $qfile) -Force } catch { }
        }
    }
    $mergeBase = (& git -C $repo merge-base HEAD FETCH_HEAD 2>$null | Out-String).Trim()
    if ($mergeBase -and $mergeBase -ne $oldHead) {
        Write-PatchFile (Join-Path $backup "quest-committed.patch") (Get-QuestDiff $repo "$mergeBase..HEAD")
    }
    Write-PatchFile (Join-Path $backup "quest-working.patch") (Get-QuestDiff $repo "")
    $null = & git -C $repo reset --hard --quiet FETCH_HEAD 2>&1
    if ($LASTEXITCODE -ne 0) {
        $null = & git -C $repo clean -fd --quiet 2>&1
        $null = & git -C $repo reset --hard --quiet FETCH_HEAD 2>&1
    }
    if ($LASTEXITCODE -ne 0) { return $false }
    $null = & git -C $repo clean -fd --quiet 2>&1
    foreach ($patchName in @("quest-committed.patch","quest-working.patch")) {
        $patchFile = Join-Path $backup $patchName
        if ((Test-Path -LiteralPath $patchFile -PathType Leaf) -and ((Get-Item -LiteralPath $patchFile).Length -gt 0)) {
            $null = & git -C $repo apply --3way --whitespace=nowarn $patchFile 2>&1
        }
    }
    $conflicts = @(& git -C $repo diff --name-only --diff-filter=U 2>$null)
    foreach ($rel in $conflicts) {
        if (-not $rel) { continue }
        if ($rel -like "config/betterquesting/DefaultQuests*" -or $rel -like "config/betterquesting/resources*") {
            $sub = $rel.Substring("config/betterquesting/".Length).Replace("/", "\")
            $localFile = Join-Path $localQuest $sub
            $dst = Join-Path $repo $rel
            if (Test-Path -LiteralPath $localFile -PathType Leaf) {
                $parent = Split-Path -Parent $dst
                if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
                Copy-Item -LiteralPath $localFile -Destination $dst -Force
                $null = & git -C $repo add -- $rel 2>&1
                $null = & git -C $repo reset -q HEAD -- $rel 2>&1
            }
        }
    }
    $null = & git -C $repo reset -q 2>&1
    foreach ($rel in $untracked) {
        if (-not $rel) { continue }
        $backupFile = Join-Path $untrackedDir $rel
        if (-not (Test-Path -LiteralPath $backupFile -PathType Leaf)) { continue }
        $null = & git -C $repo ls-files --error-unmatch -- $rel 2>$null
        if ($LASTEXITCODE -ne 0) {
            $dst = Join-Path $repo $rel
            $parent = Split-Path -Parent $dst
            if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            try { Copy-Item -LiteralPath $backupFile -Destination $dst -Force } catch { }
        }
    }
    Restore-PlayerFiles $repo (Join-Path $backup "player")
    $backupOptions = Join-Path $backup "options.txt"
    if (Test-Path -LiteralPath $backupOptions -PathType Leaf) {
        try { Copy-Item -LiteralPath $backupOptions -Destination $optionsFile -Force } catch { }
    }
    return $true
}

function Get-PackFile([string]$Url, [string]$Dest) {
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $null = & $curl.Source -fsSL --retry 3 --connect-timeout 20 --max-time 300 -o $Dest $Url 2>$null
        return ($LASTEXITCODE -eq 0)
    }
    try {
        Invoke-WebRequest -Uri $Url -OutFile $Dest -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
        return $true
    } catch {
        return $false
    }
}

function Manual-PackUpdate {
    param([string]$Repo, [string]$OldSha, [string]$NewSha)
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backup = Join-Path $Base ".dev-update-backups\$stamp"
    $untrackedDir = Join-Path $backup "untracked"
    $localQuest = Join-Path $backup "local-quest"
    New-Item -ItemType Directory -Force -Path $untrackedDir | Out-Null
    New-Item -ItemType Directory -Force -Path $localQuest | Out-Null
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $diff = (& git -C $Repo diff HEAD --binary 2>$null | Out-String)
    [System.IO.File]::WriteAllText((Join-Path $backup "local.patch"), $diff, $utf8)
    $status = (& git -C $Repo status --porcelain 2>$null | Out-String)
    [System.IO.File]::WriteAllText((Join-Path $backup "status.txt"), $status, $utf8)
    $oldHead = (& git -C $Repo rev-parse HEAD 2>$null | Out-String).Trim()
    if ($oldHead) { $null = & git -C $Repo branch -f "update-backup-$stamp" $oldHead 2>&1 }
    $optionsFile = Join-Path $Repo "options.txt"
    if (Test-Path -LiteralPath $optionsFile -PathType Leaf) {
        Copy-Item -LiteralPath $optionsFile -Destination (Join-Path $backup "options.txt") -Force
    }
    Snapshot-PlayerFiles $Repo (Join-Path $backup "player")
    $untracked = @(& git -C $Repo ls-files --others --exclude-standard 2>$null)
    foreach ($rel in $untracked) {
        if (-not $rel) { continue }
        $src = Join-Path $Repo $rel
        $dst = Join-Path $untrackedDir $rel
        if (Test-Path -LiteralPath $src -PathType Leaf) {
            $parent = Split-Path -Parent $dst
            if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            try { Copy-Item -LiteralPath $src -Destination $dst -Force } catch { }
        }
    }
    foreach ($qname in @("DefaultQuests","resources")) {
        $qsrc = Join-Path (Join-Path $Repo "config\betterquesting") $qname
        if (Test-Path -LiteralPath $qsrc -PathType Container) {
            try { Copy-Item -LiteralPath $qsrc -Destination (Join-Path $localQuest $qname) -Recurse -Force } catch { }
        }
    }
    foreach ($qfile in @("DefaultQuests.json.gz","DefaultQuests.json")) {
        $qsrc = Join-Path (Join-Path $Repo "config\betterquesting") $qfile
        if (Test-Path -LiteralPath $qsrc -PathType Leaf) {
            try { Copy-Item -LiteralPath $qsrc -Destination (Join-Path $localQuest $qfile) -Force } catch { }
        }
    }
    $questPrefixes = @("config/betterquesting/DefaultQuests", "config/betterquesting/resources")
    $localModified = New-Object 'System.Collections.Generic.HashSet[string]'
    $mb = (& git -C $Repo merge-base HEAD $NewSha 2>$null | Out-String).Trim()
    if ($mb) {
        foreach ($p in @(& git -C $Repo diff --name-only $mb HEAD -- "config/betterquesting/DefaultQuests" "config/betterquesting/resources" "config/betterquesting/DefaultQuests.json.gz" "config/betterquesting/DefaultQuests.json" 2>$null)) {
            if ($p) { $null = $localModified.Add($p) }
        }
    }
    foreach ($p in @(& git -C $Repo diff --name-only HEAD -- "config/betterquesting/DefaultQuests" "config/betterquesting/resources" "config/betterquesting/DefaultQuests.json.gz" "config/betterquesting/DefaultQuests.json" 2>$null)) {
        if ($p) { $null = $localModified.Add($p) }
    }
    foreach ($p in @(& git -C $Repo diff --name-only HEAD -- config journeymap serverutilities options.txt 2>$null)) {
        if ($p) { $null = $localModified.Add($p) }
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $prevProgress = $ProgressPreference
    $ProgressPreference = "SilentlyContinue"
    $diffLines = @(& git -C $Repo diff --name-status --no-renames $OldSha $NewSha 2>$null)
    $failed = $false
    foreach ($line in $diffLines) {
        if (-not $line) { continue }
        $parts = $line -split "`t", 2
        if ($parts.Length -lt 2) { continue }
        $st = $parts[0].Substring(0, 1)
        $rel = $parts[1]
        $isQuest = $false
        foreach ($pref in $questPrefixes) { if ($rel.StartsWith($pref)) { $isQuest = $true } }
        if ($rel -eq "config/betterquesting/DefaultQuests.json.gz" -or $rel -eq "config/betterquesting/DefaultQuests.json") { $isQuest = $true }
        if ($isQuest -and $localModified.Contains($rel)) { continue }
        if (Test-PlayerPath $rel) { continue }
        if ($localModified.Contains($rel)) { continue }
        $dest = Join-Path $Repo $rel
        if ($st -eq "D") {
            if (Test-Path -LiteralPath $dest -PathType Leaf) {
                try { Remove-Item -LiteralPath $dest -Force } catch { }
            }
            continue
        }
        $enc = (($rel -split '/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
        $rawUrl = "https://raw.githubusercontent.com/TrifectumSoftware/IQ-Edition-Pack/$NewSha/$enc"
        $mediaUrl = "https://media.githubusercontent.com/media/TrifectumSoftware/IQ-Edition-Pack/$NewSha/$enc"
        $useLfs = $false
        try {
            $sizeTxt = (& git -C $Repo cat-file -s "${NewSha}:${rel}" 2>$null | Out-String).Trim()
            $blobSize = 0
            if ($sizeTxt -and [int]::TryParse($sizeTxt, [ref]$blobSize) -and $blobSize -lt 300) {
                $blob = (& git -C $Repo cat-file blob "${NewSha}:${rel}" 2>$null | Out-String)
                if ($blob.StartsWith("version https://git-lfs.github.com/spec/v1")) { $useLfs = $true }
            }
        } catch { }
        $url = if ($useLfs) { $mediaUrl } else { $rawUrl }
        $parent = Split-Path -Parent $dest
        if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        $tmp = "$dest.iqupdate"
        try {
            $ok = $false
            for ($attempt = 1; $attempt -le 3 -and -not $ok; $attempt++) {
                if (Get-PackFile $url $tmp) { $ok = $true } else { Start-Sleep -Seconds 2 }
            }
            if (-not $ok) { throw "download failed" }
            $bytes = [System.IO.File]::ReadAllBytes($tmp)
            $isLfs = $false
            if ($bytes.Length -lt 300) {
                $txt = [System.Text.Encoding]::ASCII.GetString($bytes)
                if ($txt.StartsWith("version https://git-lfs.github.com/spec/v1")) { $isLfs = $true }
            }
            if ($isLfs -and -not $useLfs) {
                $ok = $false
                for ($attempt = 1; $attempt -le 3 -and -not $ok; $attempt++) {
                    if (Get-PackFile $mediaUrl $tmp) { $ok = $true } else { Start-Sleep -Seconds 2 }
                }
                if (-not $ok) { throw "download failed" }
            }
            Move-Item -LiteralPath $tmp -Destination $dest -Force
        } catch {
            $failed = $true
            if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        }
    }
    $ProgressPreference = $prevProgress
    if ($failed) { return $false }
    Restore-PlayerFiles $Repo (Join-Path $backup "player")
    $null = & git -C $Repo reset --mixed --quiet $NewSha 2>&1
    return ($LASTEXITCODE -eq 0)
}

function Test-PackLfsPointers([string]$Repo, [string]$OldSha, [string]$NewSha) {
    $paths = @(& git -C $Repo diff --name-only $OldSha $NewSha 2>$null)
    foreach ($rel in $paths) {
        if (-not $rel) { continue }
        $f = Join-Path $Repo $rel
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { continue }
        try {
            if ((Get-Item -LiteralPath $f).Length -ge 300) { continue }
            $t = [System.IO.File]::ReadAllText($f)
            if ($t.StartsWith("version https://git-lfs.github.com/spec/v1")) { return $true }
        } catch { }
    }
    return $false
}

function Update-Pack {
    if ($env:DEV_AUTO_UPDATE -eq "0") { return }
    $repo = Join-Path $Base "minecraft"
    if (-not (Test-Path -LiteralPath (Join-Path $repo ".git"))) { return }
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        Write-Log "git not found; skipping pack auto-update."
        return
    }
    Write-Log "Checking for pack updates from origin/main..."
    # Never let a failed fetch (offline, auth prompt, network) abort the launch.
    $prevEap = $ErrorActionPreference
    $prevPrompt = $env:GIT_TERMINAL_PROMPT
    $ErrorActionPreference = "Continue"
    $env:GIT_TERMINAL_PROMPT = "0"
    try {
        $null = & git -c credential.helper= -c "http.https://github.com/.extraheader=" -C $repo fetch --quiet origin main 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Log "Auto-update check failed (offline or git auth unavailable); continuing with local pack."
            return
        }
        $oldSha = (& git -C $repo rev-parse HEAD 2>$null | Out-String).Trim()
        $newSha = (& git -C $repo rev-parse FETCH_HEAD 2>$null | Out-String).Trim()
        if (-not $newSha -or $oldSha -eq $newSha) {
            $desc = (& git -C $repo log -1 --format="%h %s" 2>$null | Out-String).Trim()
            Write-Log "Pack is up to date ($desc)."
            Sync-LauncherFiles
            return
        }
        $lfsOk = $false
        try {
            $null = & git lfs version 2>$null
            if ($LASTEXITCODE -eq 0) { $lfsOk = $true }
        } catch { }
        if (-not $lfsOk) {
            Write-Log "git-lfs not detected; downloading updated pack files directly..."
            if (Manual-PackUpdate $repo $oldSha $newSha) {
                $desc = (& git -C $repo log -1 --format="%h %s" 2>$null | Out-String).Trim()
                Write-Log "Updated pack to $desc (local quest changes preserved)."
            } else {
                Write-Log "Direct pack update failed; check your network connection and try again."
            }
            Sync-LauncherFiles
            return
        }
        $pbackup = Join-Path $Base ".dev-update-player-tmp"
        if (Test-Path -LiteralPath $pbackup) { Remove-Item -LiteralPath $pbackup -Recurse -Force -ErrorAction SilentlyContinue }
        Snapshot-PlayerFiles $repo $pbackup
        $null = & git -C $repo merge --ff-only --quiet FETCH_HEAD 2>&1
        if ($LASTEXITCODE -eq 0) {
            Restore-PlayerFiles $repo $pbackup
            Remove-Item -LiteralPath $pbackup -Recurse -Force -ErrorAction SilentlyContinue
            $desc = (& git -C $repo log -1 --format="%h %s" 2>$null | Out-String).Trim()
            if (Test-PackLfsPointers $repo $oldSha $newSha) {
                Write-Log "Pack files were checked out as git-lfs pointers; downloading real files directly..."
                if (Manual-PackUpdate $repo $oldSha $newSha) {
                    Write-Log "Updated pack to $desc (local quest changes preserved)."
                } else {
                    Write-Log "Direct pack update failed; check your network connection and try again."
                }
            } else {
                Write-Log "Updated pack to $desc."
            }
        } else {
            Remove-Item -LiteralPath $pbackup -Recurse -Force -ErrorAction SilentlyContinue
            Write-Log "Local changes or commits conflict with the update; backing them up and resetting pack files to latest..."
            if (Repair-PackUpdate) {
                $desc = (& git -C $repo log -1 --format="%h %s" 2>$null | Out-String).Trim()
                if (Test-PackLfsPointers $repo $oldSha $newSha) {
                    Write-Log "Pack files were checked out as git-lfs pointers; downloading real files directly..."
                    if (Manual-PackUpdate $repo $oldSha $newSha) {
                        Write-Log "Updated pack to $desc (local quest changes preserved)."
                    } else {
                        Write-Log "Direct pack update failed; check your network connection and try again."
                    }
                } else {
                    Write-Log "Recovered pack to $desc (worlds and screenshots untouched; backup in .dev-update-backups)."
                }
            } else {
                Write-Log "Automatic update recovery failed; see .dev-update-backups for your local changes."
            }
        }
        Sync-LauncherFiles
    } finally {
        $ErrorActionPreference = $prevEap
        if ($null -eq $prevPrompt) { Remove-Item Env:GIT_TERMINAL_PROMPT -ErrorAction SilentlyContinue } else { $env:GIT_TERMINAL_PROMPT = $prevPrompt }
    }
}

function Find-Prism {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:PRISM_LAUNCHER) { $candidates.Add($env:PRISM_LAUNCHER) }
    $saved = Join-Path $Base ".prism-path.txt"
    if (Test-Path -LiteralPath $saved -PathType Leaf) {
        try {
            $first = Get-Content -LiteralPath $saved -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($first) { $candidates.Add($first.Trim()) }
        } catch { }
    }
    foreach ($name in @("prismlauncher.exe", "PrismLauncher.exe", "prismlauncher", "PrismLauncher")) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) { $candidates.Add($cmd.Source) }
    }
    if ($env:LOCALAPPDATA) {
        $candidates.Add((Join-Path $env:LOCALAPPDATA "Programs\PrismLauncher\prismlauncher.exe"))
        $candidates.Add((Join-Path $env:LOCALAPPDATA "Programs\PrismLauncher\PrismLauncher.exe"))
    }
    if ($env:APPDATA) {
        $candidates.Add((Join-Path $env:APPDATA "PrismLauncher\prismlauncher.exe"))
        $candidates.Add((Join-Path $env:APPDATA "PrismLauncher\PrismLauncher.exe"))
    }
    $exeNames = @("prismlauncher.exe", "PrismLauncher.exe")
    # Registry: App Paths and installed PrismLauncher entries.
    foreach ($key in @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\prismlauncher.exe",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\prismlauncher.exe"
    )) {
        try {
            $val = (Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).'(default)'
            if ($val) { $candidates.Add($val) }
        } catch { }
    }
    foreach ($root in @("HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall", "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall", "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall")) {
        try {
            Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue | ForEach-Object {
                $props = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
                if ($props.DisplayName -like "*Prism*" -and $props.InstallLocation) {
                    foreach ($exe in $exeNames) { $candidates.Add((Join-Path $props.InstallLocation $exe)) }
                }
            }
        } catch { }
    }
    # Common install folders on every fixed drive (e.g. F:\apps\PrismLauncher).
    $driveRoots = @()
    try {
        $driveRoots = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | ForEach-Object { $_.Root })
    } catch { }
    if (-not ($driveRoots | Where-Object { $_ -like "C:*" })) { $driveRoots += "C:\" }
    foreach ($r in $driveRoots) {
        if (-not $r) { continue }
        $base = $r.TrimEnd("\")
        foreach ($sub in @("PrismLauncher", "apps\PrismLauncher", "Apps\PrismLauncher", "Games\PrismLauncher", "Tools\PrismLauncher", "tools\PrismLauncher", "Program Files\PrismLauncher", "Program Files (x86)\PrismLauncher")) {
            foreach ($exe in $exeNames) {
                $candidates.Add((Join-Path (Join-Path $base $sub) $exe))
            }
        }
    }
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) { return $c }
    }
    # Last resort: look for PrismLauncher\prismlauncher.exe / PrismLauncher.exe up to depth 4
    # under common user folders and drive root folders.
    $searchRoots = New-Object System.Collections.Generic.List[string]
    if ($env:USERPROFILE) {
        foreach ($sub in @("Desktop", "Downloads", "Documents", "Apps", "Games", "Programs")) {
            $searchRoots.Add((Join-Path $env:USERPROFILE $sub))
        }
    }
    foreach ($r in $driveRoots) {
        if (-not $r) { continue }
        $searchRoots.Add($r)
    }
    foreach ($sr in $searchRoots) {
        if (-not (Test-Path -LiteralPath $sr -PathType Container)) { continue }
        try {
            $found = Get-ChildItem -LiteralPath $sr -Filter "prismlauncher.exe" -Recurse -Depth 4 -File -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { return $found.FullName }
            $found = Get-ChildItem -LiteralPath $sr -Filter "PrismLauncher.exe" -Recurse -Depth 4 -File -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { return $found.FullName }
        } catch { }
    }
    return $null
}

function Prompt-ForPrism {
    Write-Log "PrismLauncher was not found automatically."
    $chosen = $null
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = "Locate prismlauncher.exe"
        $dlg.Filter = "PrismLauncher (prismlauncher.exe)|prismlauncher.exe|Executables (*.exe)|*.exe"
        $dlg.CheckFileExists = $true
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $chosen = $dlg.FileName
        }
    } catch { }
    if (-not $chosen) {
        try {
            $typed = Read-Host "Enter the full path to prismlauncher.exe (or press Enter to cancel)"
            if ($typed) { $chosen = $typed.Trim().Trim('"') }
        } catch { }
    }
    if ($chosen -and (Test-Path -LiteralPath $chosen -PathType Leaf)) {
        try {
            Set-Content -LiteralPath (Join-Path $Base ".prism-path.txt") -Value $chosen -Encoding ASCII
            Write-Log "Saved PrismLauncher path to .prism-path.txt"
        } catch { }
        return $chosen
    }
    return $null
}

function Get-JavaMajor([string]$Exe) {
    if (-not (Test-Path -LiteralPath $Exe -PathType Leaf)) { return 0 }
    try {
        $out = & $Exe -version 2>&1 | Out-String
    } catch {
        return 0
    }
    if ($out -match 'version "(\d+)') { return [int]$Matches[1] }
    return 0
}

function Find-Java25 {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:JAVA25_HOME) { $candidates.Add((Join-Path $env:JAVA25_HOME "bin\java.exe")) }
    if ($env:JAVA_HOME) { $candidates.Add((Join-Path $env:JAVA_HOME "bin\java.exe")) }
    $cmd = Get-Command java.exe -ErrorAction SilentlyContinue
    if ($cmd) { $candidates.Add($cmd.Source) }
    if (Test-Path -LiteralPath $JavaDir) {
        Get-ChildItem -LiteralPath $JavaDir -Recurse -Filter "java.exe" -ErrorAction SilentlyContinue |
            ForEach-Object { $candidates.Add($_.FullName) }
    }
    $prismBases = @()
    if ($env:APPDATA) { $prismBases += (Join-Path $env:APPDATA "PrismLauncher") }
    if ($env:LOCALAPPDATA) { $prismBases += (Join-Path $env:LOCALAPPDATA "Programs\PrismLauncher") }
    foreach ($pb in $prismBases) {
        $javaRoot = Join-Path $pb "java"
        if (Test-Path -LiteralPath $javaRoot) {
            Get-ChildItem -LiteralPath $javaRoot -Recurse -Filter "java.exe" -ErrorAction SilentlyContinue |
                ForEach-Object { $candidates.Add($_.FullName) }
        }
    }
    foreach ($c in $candidates) {
        if ($c -and (Get-JavaMajor $c) -eq 25) { return $c }
    }
    return $null
}

function Install-Java25 {
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "aarch64" } else { "x64" }
    $url = "https://api.adoptium.net/v3/binary/latest/25/ga/windows/$arch/jre/hotspot/normal/eclipse"
    New-Item -ItemType Directory -Force -Path $JavaDir | Out-Null
    $zip = Join-Path $JavaDir "jre25.zip"
    Write-Log "Java 25 not found; downloading Eclipse Temurin 25 JRE ($arch)..."
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    } catch { }
    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
    $dest = Join-Path $JavaDir "temurin-25"
    if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $dest -Force
    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    $java = Get-ChildItem -LiteralPath $dest -Recurse -Filter "java.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -like "*\bin\java.exe" } | Select-Object -First 1
    if (-not $java) { throw "Downloaded Java archive did not contain bin\java.exe" }
    return $java.FullName
}

function Get-PrismDataDirs {
    $dirs = @()
    if ($env:APPDATA) { $dirs += (Join-Path $env:APPDATA "PrismLauncher") }
    if ($env:LOCALAPPDATA) { $dirs += (Join-Path $env:LOCALAPPDATA "Programs\PrismLauncher") }
    return $dirs
}

function Share-PrismCache([string]$Name) {
    $target = Join-Path $PrismRoot $Name
    if (Test-Path -LiteralPath $target) { return }
    foreach ($base in (Get-PrismDataDirs)) {
        $source = Join-Path $base $Name
        if (Test-Path -LiteralPath $source -PathType Container) {
            try {
                New-Item -ItemType Junction -Path $target -Target $source | Out-Null
                return
            } catch { }
        }
    }
    New-Item -ItemType Directory -Force -Path $target | Out-Null
}

function Write-PrismCfg {
    $cfg = @"
[General]
ApplicationTheme=system
AutomaticJavaDownload=true
AutomaticJavaSwitch=true
ConfigVersion=1.3
IconTheme=flat_white
IgnoreJavaWizard=true
InstanceDir=instances
JavaDir=java
Language=en_US
LastOfflinePlayerName=$PlayerName
PastebinURL=
SelectedInstance=$InstanceId
ShowConsole=false
ShowConsoleOnError=true
SkipModpackUpdatePrompt=true
UseSystemLocale=false
UserAskedAboutAutomaticJavaDownload=true
"@
    Set-Content -LiteralPath (Join-Path $PrismRoot "prismlauncher.cfg") -Value $cfg -Encoding ASCII
}

function Copy-PrismAccounts {
    $target = Join-Path $PrismRoot "accounts.json"
    if ((Test-Path -LiteralPath $target) -and ((Get-Item -LiteralPath $target).Length -gt 0)) { return $true }
    foreach ($base in (Get-PrismDataDirs)) {
        $source = Join-Path $base "accounts.json"
        if ((Test-Path -LiteralPath $source -PathType Leaf) -and ((Get-Item -LiteralPath $source).Length -gt 0)) {
            Copy-Item -LiteralPath $source -Destination $target -Force
            Write-Log "Using existing PrismLauncher account list: $source"
            return $true
        }
    }
    return $false
}

Update-Pack

$Prism = Find-Prism
if (-not $Prism) { $Prism = Prompt-ForPrism }
if (-not $Prism) {
    throw "PrismLauncher not found. Install PrismLauncher, or set PRISM_LAUNCHER to prismlauncher.exe."
}

$JavaExe = Find-Java25
if (-not $JavaExe) { $JavaExe = Install-Java25 }
if (-not $JavaExe) { throw "Unable to locate or install Java 25." }

# Prefer javaw.exe for a windowed Prism launch when available.
$JavaForPrism = $JavaExe
$javaw = Join-Path (Split-Path -Parent $JavaExe) "javaw.exe"
if (Test-Path -LiteralPath $javaw -PathType Leaf) { $JavaForPrism = $javaw }

Write-Log "PrismLauncher: $Prism"
Write-Log "Java 25: $JavaForPrism"

New-Item -ItemType Directory -Force -Path (Join-Path $PrismRoot "instances") | Out-Null
New-Item -ItemType Directory -Force -Path $InstanceDir | Out-Null
Write-PrismCfg
if (-not (Copy-PrismAccounts)) {
    throw "No PrismLauncher Microsoft account found. Open PrismLauncher once, sign in, then run this script again."
}
foreach ($cache in @("assets", "libraries", "meta", "java", "icons", "themes", "translations", "catpacks", "iconthemes")) {
    Share-PrismCache $cache
}

Copy-Item -LiteralPath (Join-Path $Base "instance.cfg") -Destination (Join-Path $InstanceDir "instance.cfg") -Force
Copy-Item -LiteralPath (Join-Path $Base "mmc-pack.json") -Destination (Join-Path $InstanceDir "mmc-pack.json") -Force
if (Test-Path -LiteralPath (Join-Path $Base ".packignore")) {
    Copy-Item -LiteralPath (Join-Path $Base ".packignore") -Destination (Join-Path $InstanceDir ".packignore") -Force
}

foreach ($subdir in @("patches", "libraries")) {
    $dst = Join-Path $InstanceDir $subdir
    if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
    Copy-Item -LiteralPath (Join-Path $Base $subdir) -Destination $dst -Recurse -Force
}

$McLink = Join-Path $InstanceDir "minecraft"
if (Test-Path -LiteralPath $McLink) {
    $item = Get-Item -LiteralPath $McLink -Force
    if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        [System.IO.Directory]::Delete($McLink, $false)
    } else {
        Remove-Item -LiteralPath $McLink -Recurse -Force
    }
}
try {
    New-Item -ItemType Junction -Path $McLink -Target (Join-Path $Base "minecraft") | Out-Null
} catch {
    $mcTarget = Join-Path $Base "minecraft"
    & cmd.exe /c "mklink /J `"$McLink`" `"$mcTarget`"" | Out-Null
    if (-not (Test-Path -LiteralPath $McLink)) { throw "Could not create junction to minecraft workspace." }
}

# Configure Java 25 in the generated instance.cfg (do not modify tracked files).
$cfgPath = Join-Path $InstanceDir "instance.cfg"
$lines = (Get-Content -LiteralPath $cfgPath) | ForEach-Object { $_ }
$newLines = New-Object System.Collections.Generic.List[string]
$inGeneral = $false
$wroteJava = $false
foreach ($line in $lines) {
    if ($line -eq "[General]") {
        $inGeneral = $true
        $newLines.Add($line)
        $newLines.Add("JavaPath=$JavaForPrism")
        # Always force a normal title-screen start, even if an older root
        # instance.cfg lacked these keys entirely.
        $newLines.Add("JoinServerOnLaunch=false")
        $newLines.Add("JoinServerOnLaunchAddress=")
        $newLines.Add("JoinWorldOnLaunch=")
        $wroteJava = $true
        continue
    }
    if ($line -match '^\[') { $inGeneral = $false }
    if ($inGeneral -and $line -match '^JavaPath=') { continue }
    if ($inGeneral -and $line -match '^JoinServerOnLaunch=') { continue }
    if ($inGeneral -and $line -match '^JoinServerOnLaunchAddress=') { continue }
    if ($inGeneral -and $line -match '^JoinWorldOnLaunch=') { continue }
    if ($inGeneral -and $line -match '^AutomaticJava=') {
        $newLines.Add("AutomaticJava=false")
        continue
    }
    $newLines.Add($line)
}
if (-not $wroteJava) { throw "Could not update generated instance.cfg" }
Set-Content -LiteralPath $cfgPath -Value $newLines -Encoding ASCII

Write-Log "Workspace / git repo: $(Join-Path $Base 'minecraft')"
Write-Log "Prism root: $PrismRoot"
Write-Log "Launching as offline player '$PlayerName'..."
& $Prism --dir $PrismRoot --launch $InstanceId --offline $PlayerName
exit $LASTEXITCODE
