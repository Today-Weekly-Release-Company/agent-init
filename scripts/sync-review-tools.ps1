param(
    [string]$UserHome = $HOME,
    [string]$LocalData = $env:LOCALAPPDATA
)

$ErrorActionPreference = 'Stop'
$plannotatorRelease = 'https://github.com/backnotprop/plannotator/releases'
$skillVersion = 'v0.29.3'
$codexBin = if ($env:CODEX_INSTALL_DIR) { $env:CODEX_INSTALL_DIR } else { Join-Path $LocalData 'Programs/OpenAI/Codex/bin' }
if (-not [IO.Path]::IsPathRooted($codexBin)) { $codexBin = Join-Path $UserHome $codexBin }
$plannotatorBin = Join-Path $LocalData 'plannotator'
$plannotatorDestination = Join-Path $plannotatorBin 'plannotator.exe'
$plannotatorReceipt = Join-Path $plannotatorBin '.plannotator.codex-init'
$previousPath = $env:PATH
$previousUpdateCheck = $env:PLANNOTATOR_UPDATE_CHECK
$previousCodexRelease = $env:CODEX_RELEASE
$previousCodexInteractive = $env:CODEX_NON_INTERACTIVE
$env:PATH = @($previousPath, $codexBin, $plannotatorBin, (Join-Path $UserHome '.local/bin')) -join [IO.Path]::PathSeparator
$env:PLANNOTATOR_UPDATE_CHECK = '0'
$env:CODEX_RELEASE = 'latest'
$env:CODEX_NON_INTERACTIVE = '1'

function Get-CodexVersion {
    $application = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $application) { return $null }
    $line = (& $application.Source --version | Out-String).Trim()
    $parsed = [regex]::Match($line, '^codex-cli (\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.+-]+)?)$')
    if ($LASTEXITCODE -ne 0 -or -not $parsed.Success) {
        throw "无法识别 $($application.Source) 的 Codex CLI 版本。"
    }
    [PSCustomObject]@{ Path = $application.Source; Version = $parsed.Groups[1].Value }
}

function Test-CurrentCodex($Current, [version]$Latest) {
    if (-not $Current) { return $false }
    $core, $prerelease = ($Current.Version -split '\+', 2)[0] -split '-', 2
    $installed = [version]$core
    return ($installed -gt $Latest -or ($installed -eq $Latest -and -not $prerelease))
}

function Install-CodexCli([string]$Latest) {
    $script = Join-Path $temporary 'codex-install.ps1'
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -Uri 'https://chatgpt.com/codex/install.ps1' -OutFile $script
    & ([scriptblock]::Create([IO.File]::ReadAllText($script))) -Release $Latest
}

function Sync-CodexCli {
    $current = Get-CodexVersion
    $release = Invoke-RestMethod -UseBasicParsing -TimeoutSec 30 -Uri 'https://releases.openai.com/codex/channels/latest'
    $parsed = [regex]::Match([string]$release.tag_name, '^rust-v(\d+\.\d+\.\d+)$')
    if (-not $parsed.Success) { throw '官方渠道未返回有效的 Codex CLI 稳定版本。' }
    $latest = $parsed.Groups[1].Value
    if (-not (Test-CurrentCodex $current $latest)) {
        if ($current) {
            $helpText = & $current.Path --help | Out-String
            if ($LASTEXITCODE -eq 0 -and $helpText -match '(?m)^\s+update\s+') {
                & $current.Path update
                if ($LASTEXITCODE -ne 0) { throw 'Codex CLI 更新失败。' }
            } elseif ($current.Path -match '[/\\]packages[/\\]standalone[/\\]releases[/\\]' -or
                (Split-Path -Parent $current.Path) -eq $codexBin) {
                Install-CodexCli $latest
            } else {
                $prefix = Split-Path -Parent $current.Path
                if (-not (Test-Path -LiteralPath (Join-Path $prefix 'node_modules/@openai/codex/bin/codex.js') -PathType Leaf)) {
                    throw "无法识别旧版 Codex CLI 的安装来源 $($current.Path)，请按原方式升级到 $latest。"
                }
                & npm.cmd install -g --prefix $prefix '@openai/codex@latest'
                if ($LASTEXITCODE -ne 0) { throw 'npm 更新 Codex CLI 失败。' }
            }
        } else {
            Install-CodexCli $latest
        }
        $current = Get-CodexVersion
        if (-not (Test-CurrentCodex $current $latest)) { throw "更新后未找到 $latest 或更新的 Codex CLI，请检查 PATH。" }
    }
    Write-Output "Codex CLI $($current.Version)（稳定版 $latest）"
}

function Get-Plannotator {
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        return Get-Command 'plannotator.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    return Get-Command 'plannotator' -CommandType Application -All -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -match '^(?:[A-Za-z]:[\\/]|[\\]{2})' -and
            [IO.Path]::GetExtension($_.Path) -in @('.exe', '.cmd', '.bat') } |
        Select-Object -First 1
}

function Test-Plannotator([string]$Executable, [string]$ExpectedVersion) {
    $versionLine = (& $Executable --version | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $versionLine -notmatch '^plannotator\s+\S+') { return $false }
    if ($ExpectedVersion -and $versionLine -cne "plannotator $($ExpectedVersion.Substring(1))") { return $false }
    $annotateHelp = & $Executable annotate --help | Out-String
    if ($LASTEXITCODE -ne 0) { return $false }
    $reviewHelp = & $Executable review --help | Out-String
    if ($LASTEXITCODE -ne 0) { return $false }
    foreach ($flag in '--gate', '--json', '--result-file') { if (-not $annotateHelp.Contains($flag)) { return $false } }
    foreach ($flag in '--gate', '--json', '--patch-file') { if (-not $reviewHelp.Contains($flag)) { return $false } }
    return $true
}

function Get-LatestPlannotator {
    $release = Invoke-RestMethod -UseBasicParsing -TimeoutSec 30 -Uri 'https://api.github.com/repos/backnotprop/plannotator/releases/latest'
    if ($release.draft -ne $false -or $release.prerelease -ne $false -or [string]$release.tag_name -cnotmatch '^v[0-9]+\.[0-9]+\.[0-9]+$') {
        throw '官方渠道未返回有效的 Plannotator 稳定版本。'
    }
    return [string]$release.tag_name
}

function Get-PlannotatorReceipt {
    $item = Get-Item -LiteralPath $plannotatorReceipt -Force -ErrorAction SilentlyContinue
    if (-not $item -or $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return }
    $lines = [IO.File]::ReadAllLines($plannotatorReceipt)
    if ($lines.Count -gt 0 -and $lines[0] -ceq 'codex-init/plannotator-v1') { return $lines }
}

function Get-ManagedPlannotatorHash {
    try {
        $item = Get-Item -LiteralPath $plannotatorDestination -Force -ErrorAction SilentlyContinue
        if (-not $item -or $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return }
        $receipt = Get-PlannotatorReceipt
        if (-not $receipt) { return }
        $digest = (Get-FileHash -LiteralPath $plannotatorDestination -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($receipt -ccontains $digest) { return $digest }
    } catch { return }
}

function Test-CurrentPlannotator([string]$Executable, [string]$Latest) {
    $line = (& $Executable --version | Out-String).Trim()
    $parsed = [regex]::Match($line, '^plannotator ([0-9]+\.[0-9]+\.[0-9]+)$')
    return ($LASTEXITCODE -eq 0 -and $parsed.Success -and [version]$parsed.Groups[1].Value -ge [version]$Latest.Substring(1))
}

function Publish-PlannotatorFile([string]$Source, [string]$Destination, [switch]$Replace) {
    if (-not $Replace) {
        [IO.File]::Move($Source, $Destination)
        return
    }
    $backup = Join-Path $plannotatorBin ('.plannotator-rollback-' + [guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::Replace($Source, $Destination, $backup)
    } catch {
        if ([IO.File]::Exists($backup)) {
            try { [IO.File]::Move($backup, $Destination) }
            catch { throw "无法自动恢复 $Destination。原文件保留在 $backup。$($_.Exception.Message)" }
        }
        throw
    }
    try { [IO.File]::Delete($backup) }
    catch { Write-Warning "已替换 $Destination，无法清理备份 $backup。" }
}

function Install-Plannotator([string]$Version, [string]$PreviousHash) {
    $processor = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $arch = switch ($processor) { 'ARM64' { 'arm64' }; 'AMD64' { 'x64' }; default { throw 'Plannotator 不支持当前 Windows 架构。' } }
    $asset = "$plannotatorRelease/download/$Version/plannotator-win32-$arch.exe"
    $binaryStage = Join-Path $plannotatorBin ('.plannotator-' + [guid]::NewGuid().ToString('N'))
    try {
        [IO.Directory]::CreateDirectory($binaryStage) | Out-Null
        $candidate = Join-Path $binaryStage 'plannotator.exe'
        $checksum = Join-Path $binaryStage 'plannotator.sha256'
        $ProgressPreference = 'SilentlyContinue'
        try {
            Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 -Uri $asset -OutFile $candidate
            Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri "$asset.sha256" -OutFile $checksum
        } catch { throw "无法下载 Plannotator $Version 二进制或校验和。$($_.Exception.Message)" }
        $expected = [regex]::Match([IO.File]::ReadAllText($checksum), '^\s*([0-9a-fA-F]{64})(?:\s|$)').Groups[1].Value
        if (-not $expected) { throw 'Plannotator 官方校验和格式无效。' }
        if ($expected -ne (Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash) { throw 'Plannotator 官方校验和不匹配。' }
        try {
            if (-not (Test-Plannotator $candidate $Version)) { throw '版本或审阅参数不符。' }
            Get-PlannotatorDataDirectory $candidate | Out-Null
        } catch { throw "Plannotator $Version 候选程序未通过版本或审阅能力验证。$($_.Exception.Message)" }
        if ($PreviousHash -and (Get-ManagedPlannotatorHash) -ne $PreviousHash) { throw '安装文件已变更，请重跑并检查安装来源。' }
        if (-not $PreviousHash -and (Get-Item -LiteralPath $plannotatorDestination -Force -ErrorAction SilentlyContinue)) {
            throw "无法安装 $plannotatorDestination，请检查同名文件和权限。"
        }

        $candidateReceipt = Join-Path $binaryStage ([IO.Path]::GetFileName($plannotatorReceipt))
        $receipt = @('codex-init/plannotator-v1', $expected.ToLowerInvariant())
        # 先登记两个校验和。中断时，原程序和新程序都能按实际文件校验接续。
        if ($PreviousHash) { [IO.File]::WriteAllLines($candidateReceipt, [string[]]($receipt + $PreviousHash)) }
        else { [IO.File]::WriteAllLines($candidateReceipt, [string[]]$receipt) }
        Publish-PlannotatorFile $candidateReceipt $plannotatorReceipt -Replace:([bool](Get-PlannotatorReceipt))

        if ($PreviousHash) {
            Publish-PlannotatorFile $candidate $plannotatorDestination -Replace
            try {
                [IO.File]::WriteAllLines($candidateReceipt, [string[]]$receipt)
                Publish-PlannotatorFile $candidateReceipt $plannotatorReceipt -Replace
            } catch { Write-Warning '已更新 Plannotator，安装回执保留上一版本的校验和。' }
            Write-Output "Plannotator 已更新到 $Version。"
        } else {
            Publish-PlannotatorFile $candidate $plannotatorDestination
            Write-Output "已安装 $Version。"
        }
    } finally {
        if ([IO.Directory]::Exists($binaryStage)) { [IO.Directory]::Delete($binaryStage, $true) }
    }
}

function Add-PlannotatorUserPath {
    $userPath = [Environment]::GetEnvironmentVariable('PATH', 'User')
    $entries = @($userPath -split ';' | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_.Trim('"').TrimEnd('\', '/')) })
    if ($entries -notcontains $plannotatorBin) {
        $added = if ($userPath) { $userPath.TrimEnd(';') + ';' + $plannotatorBin } else { $plannotatorBin }
        [Environment]::SetEnvironmentVariable('PATH', $added, 'User')
    }
}

function Get-PlannotatorDataDirectory([string]$Executable) {
    $dataDirectory = (& $Executable data-dir | Out-String).Trim()
    $absolute = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $dataDirectory -match '^(?:[A-Za-z]:[\\/]|[\\/]{2})'
    } else { $dataDirectory.StartsWith('/') }
    if ($LASTEXITCODE -ne 0 -or -not $absolute) {
        throw 'Plannotator data-dir 未返回绝对路径。'
    }
    return $dataDirectory
}

function Add-PlannotatorSettings([string]$Executable) {
    $dataDirectory = Get-PlannotatorDataDirectory $Executable
    [IO.Directory]::CreateDirectory($dataDirectory) | Out-Null
    $guide = Join-Path $dataDirectory 'guide-instructions.md'
    if (-not (Test-Path -LiteralPath $guide)) {
        [IO.File]::Copy((Join-Path $PSScriptRoot '../templates/plannotator/guide-instructions.md'), $guide)
    }

    $skills = Join-Path $UserHome '.agents/skills'
    [IO.Directory]::CreateDirectory($skills) | Out-Null
    foreach ($name in 'plannotator', 'plannotator-annotate', 'plannotator-last', 'plannotator-review') {
        $destination = Join-Path $skills $name
        if (Test-Path -LiteralPath $destination) { continue }
        $skillTemporary = Join-Path $skills ('.codex-init-' + [guid]::NewGuid().ToString('N'))
        try {
            [IO.Directory]::CreateDirectory((Join-Path $skillTemporary 'agents')) | Out-Null
            $source = "https://raw.githubusercontent.com/backnotprop/plannotator/$skillVersion/apps/skills/core/$name"
            Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -Uri "$source/SKILL.md" -OutFile (Join-Path $skillTemporary 'SKILL.md')
            Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -Uri "$source/agents/openai.yaml" -OutFile (Join-Path $skillTemporary 'agents/openai.yaml')
            [IO.Directory]::Move($skillTemporary, $destination)
        } finally {
            if ([IO.Directory]::Exists($skillTemporary)) { [IO.Directory]::Delete($skillTemporary, $true) }
        }
    }

    $configDirectory = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $UserHome '.codex' }
    foreach ($name in 'hooks.json', 'config.toml') {
        $file = Join-Path $configDirectory $name
        if ((Test-Path -LiteralPath $file -PathType Leaf) -and (Select-String -Quiet -LiteralPath $file -Pattern 'plannotator')) {
            Write-Output "保留已有 Plannotator 配置，请核对是否仍启用旧计划 Hook：$file"
        }
    }
}

$lock = Join-Path $UserHome '.codex-init-review-tools.lock'
$locked = $false
$temporary = Join-Path ([IO.Path]::GetTempPath()) ('codex-init-review-tools-' + [guid]::NewGuid().ToString('N'))
Push-Location -LiteralPath $UserHome
try {
    try {
        New-Item -ItemType Directory -Path $lock -ErrorAction Stop | Out-Null
    } catch {
        throw "已有审阅工具初始化任务或遗留锁 $lock。"
    }
    $locked = $true
    [IO.Directory]::CreateDirectory($temporary) | Out-Null
    Sync-CodexCli
    $application = Get-Plannotator
    $managed = -not $application
    if (-not $application) {
        Install-Plannotator (Get-LatestPlannotator)
        $application = Get-Plannotator
    } elseif ([IO.Path]::GetFullPath($application.Source) -eq [IO.Path]::GetFullPath($plannotatorDestination)) {
        $previousHash = Get-ManagedPlannotatorHash
        if ($previousHash) {
            $managed = $true
            try {
                $latest = Get-LatestPlannotator
                if (-not (Test-CurrentPlannotator $application.Source $latest)) {
                    Install-Plannotator $latest $previousHash
                }
            } catch {
                $failure = $_.Exception.Message
                if ((Get-ManagedPlannotatorHash) -eq $previousHash) { Write-Warning "Plannotator 更新失败，保留当前版本。$failure" }
                else { Write-Warning "Plannotator 更新失败。$failure" }
            }
        }
    }
    if (-not $application -or -not (Test-Plannotator $application.Source)) {
        throw '现有 Plannotator 缺少所需参数，请按原安装方式更新。'
    }
    & $application.Source --version
    if ($managed -and [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT -and $LocalData -eq $env:LOCALAPPDATA -and
        $application.Source -eq $plannotatorDestination) {
        Add-PlannotatorUserPath
    }
    Add-PlannotatorSettings $application.Source
} finally {
    if ([IO.Directory]::Exists($temporary)) { [IO.Directory]::Delete($temporary, $true) }
    if ($locked) { [IO.Directory]::Delete($lock) }
    Pop-Location
    $env:PATH = $previousPath
    $env:PLANNOTATOR_UPDATE_CHECK = $previousUpdateCheck
    $env:CODEX_RELEASE = $previousCodexRelease
    $env:CODEX_NON_INTERACTIVE = $previousCodexInteractive
}
