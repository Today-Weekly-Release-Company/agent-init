function Find-AgentInitCommand([string]$Name) {
    Get-Command $Name -CommandType Application -All -ErrorAction SilentlyContinue |
        Where-Object { [IO.Path]::GetExtension($_.Path) -in @('.exe', '.cmd', '.bat') } |
        Select-Object -First 1
}

function Update-AgentInitPath {
    $env:PATH = (@(
        $env:PATH
        [Environment]::GetEnvironmentVariable('Path', 'User')
        [Environment]::GetEnvironmentVariable('Path', 'Machine')
        (Join-Path $HOME '.local/bin')
        $env:CODEX_INSTALL_DIR
        $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Programs/OpenAI/Codex/bin' })
        $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'plannotator' })
    ) | Where-Object { $_ }) -join [IO.Path]::PathSeparator
}

function Invoke-AgentInitInstaller([string]$Url, [string[]]$InstallerArguments = @()) {
    $installer = Join-Path ([IO.Path]::GetTempPath()) "agent-init-$([guid]::NewGuid().ToString('N')).ps1"
    try {
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 -Uri $Url -OutFile $installer
        $shell = (Get-Process -Id $PID).Path
        & $shell -NoLogo -NoProfile -NonInteractive -File $installer @InstallerArguments
        if ($LASTEXITCODE -ne 0) { throw "官方安装器执行失败（退出码 $LASTEXITCODE）：$Url" }
    } finally {
        [IO.File]::Delete($installer)
    }
}

function Get-AgentInitCli([string]$Target) {
    if ($Target -eq 'claude') { 'claude' } else { 'codex' }
}

function Confirm-AgentInitCli([string]$Cli) {
    $command = Find-AgentInitCommand $Cli
    if (-not $command) { throw "当前 PATH 找不到 $Cli，请按 INSTALL.md 安装或重新打开客户端。" }
    $version = (& $command.Path --version | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or ($Cli -eq 'codex' -and $version -notmatch '^codex-cli \d') -or
        ($Cli -eq 'claude' -and $version -notmatch '^\d.* \(Claude Code\)')) {
        throw "检测到不兼容的 $Cli ($($command.Path))，请按官方安装说明修复。"
    }
    Write-Output "PASS  $version ($($command.Path))，登录由使用者完成。"
}

function Confirm-AgentInitRtk {
    $command = Find-AgentInitCommand rtk
    if (-not $command) { throw '当前 PATH 找不到 RTK，请按 INSTALL.md 安装或重新打开客户端。' }
    $version = (& $command.Path --version | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $version -notmatch '^rtk \d') {
        throw "检测到不兼容的 Rust Token Killer：$($command.Path)。"
    }
    $helpText = & $command.Path gain --help | Out-String
    if ($LASTEXITCODE -ne 0 -or -not $helpText.Contains('Usage: rtk gain')) {
        throw "检测到不兼容的 Rust Token Killer：$($command.Path)。"
    }
    Write-Output "PASS  $version ($($command.Path))"
}

function Invoke-AgentInitRtk([string]$Target, [switch]$Check) {
    $rtk = Find-AgentInitCommand rtk
    Push-Location -LiteralPath $HOME
    try {
        if ($Check) {
            if ($Target -eq 'claude') {
                $status = & $rtk.Path init --global --show | Out-String
                $registered = $status -cmatch '(?m)^\[ok\] Hook: rtk hook claude \(native binary command\)\r?$' -and
                    $status -cnotmatch '(?m)^\[(warn|--)\] settings\.json:'
            } else {
                $status = & $rtk.Path init --global --codex --show | Out-String
                $registered = $status.Contains('[ok] Global hook:')
            }
            if ($LASTEXITCODE -ne 0 -or -not $registered) {
                throw "RTK 尚未在 $Target 完成全局 Hook 初始化，请重跑全局安装。"
            }
        } else {
            if ($Target -eq 'claude') {
                & $rtk.Path init --global --auto-patch --no-trust-filters
            } else {
                & $rtk.Path init --global --codex --no-trust-filters
            }
            if ($LASTEXITCODE -ne 0) { throw 'RTK 官方初始化失败，请检查上述错误并重试。' }
        }
    } finally {
        Pop-Location
    }
}
