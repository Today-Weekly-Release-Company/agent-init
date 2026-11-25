param(
    [string]$UserHome = $HOME,
    [string]$LocalData = $env:LOCALAPPDATA
)

$ErrorActionPreference = 'Stop'
$version = 'v0.29.3'
$codexBin = if ($env:CODEX_INSTALL_DIR) { $env:CODEX_INSTALL_DIR } else { Join-Path $LocalData 'Programs/OpenAI/Codex/bin' }
if (-not [IO.Path]::IsPathRooted($codexBin)) { $codexBin = Join-Path $UserHome $codexBin }
$plannotatorBin = Join-Path $LocalData 'plannotator'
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
    return Get-Command plannotator.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
}

function Test-Plannotator([string]$Executable) {
    $versionLine = (& $Executable --version | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $versionLine -notmatch '^plannotator\s+\S+') { return $false }
    $annotateHelp = & $Executable annotate --help | Out-String
    if ($LASTEXITCODE -ne 0) { return $false }
    $reviewHelp = & $Executable review --help | Out-String
    if ($LASTEXITCODE -ne 0) { return $false }
    foreach ($flag in '--gate', '--json', '--result-file') { if (-not $annotateHelp.Contains($flag)) { return $false } }
    foreach ($flag in '--gate', '--json', '--patch-file') { if (-not $reviewHelp.Contains($flag)) { return $false } }
    return $true
}

function Install-Plannotator {
    $processor = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $arch = switch ($processor) { 'ARM64' { 'arm64' }; 'AMD64' { 'x64' }; default { throw 'Plannotator 不支持当前 Windows 架构。' } }
    $asset = "https://github.com/backnotprop/plannotator/releases/download/$version/plannotator-win32-$arch.exe"
    $download = Join-Path $temporary 'plannotator.exe'
    $checksum = Join-Path $temporary 'plannotator.sha256'
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 -Uri $asset -OutFile $download
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri "$asset.sha256" -OutFile $checksum
    $expected = [regex]::Match([IO.File]::ReadAllText($checksum), '^\s*([0-9a-fA-F]{64})(?:\s|$)').Groups[1].Value
    if ($expected -ne (Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash) { throw 'Plannotator 官方校验和不匹配。' }

    [IO.Directory]::CreateDirectory($plannotatorBin) | Out-Null
    $binaryTemporary = Join-Path $plannotatorBin ('.plannotator-' + [guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::Copy($download, $binaryTemporary)
        [IO.File]::Move($binaryTemporary, (Join-Path $plannotatorBin 'plannotator.exe'))
    } finally {
        if ([IO.File]::Exists($binaryTemporary)) { [IO.File]::Delete($binaryTemporary) }
    }
    Write-Output "已安装 $version。"
}

function Add-PlannotatorUserPath {
    $userPath = [Environment]::GetEnvironmentVariable('PATH', 'User')
    $entries = @($userPath -split ';' | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_.Trim('"').TrimEnd('\', '/')) })
    if ($entries -notcontains $plannotatorBin) {
        $added = if ($userPath) { $userPath.TrimEnd(';') + ';' + $plannotatorBin } else { $plannotatorBin }
        [Environment]::SetEnvironmentVariable('PATH', $added, 'User')
    }
}

function Add-PlannotatorSettings([string]$Executable) {
    $dataDirectory = (& $Executable data-dir | Out-String).Trim()
    $absolute = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $dataDirectory -match '^(?:[A-Za-z]:[\\/]|[\\/]{2})'
    } else { $dataDirectory.StartsWith('/') }
    if ($LASTEXITCODE -ne 0 -or -not $absolute) {
        throw 'Plannotator data-dir 未返回绝对路径。'
    }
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
            $source = "https://raw.githubusercontent.com/backnotprop/plannotator/$version/apps/skills/core/$name"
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
    $fresh = -not $application
    if ($fresh) {
        Install-Plannotator
        $application = Get-Plannotator
    }
    if (-not $application -or -not (Test-Plannotator $application.Source)) {
        throw '现有 Plannotator 缺少所需参数，请按原安装方式更新。'
    }
    & $application.Source --version
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT -and $LocalData -eq $env:LOCALAPPDATA -and
        $application.Source -eq (Join-Path $plannotatorBin 'plannotator.exe')) {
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
