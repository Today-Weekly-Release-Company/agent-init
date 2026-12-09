param([ValidateSet('codex', 'claude', 'universal')][string]$Target)

$ErrorActionPreference = 'Stop'
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    throw 'install.ps1 适用于 Windows 原生 PowerShell。macOS、Linux 和 WSL 请运行 install.sh。'
}
if ($args.Count -ne 0) { throw '用法：install.ps1 [-Target codex|claude|universal]' }

. (Join-Path $PSScriptRoot 'scripts/install-powershell.ps1')
if (-not (Test-AgentInitPowerShellVersion ($PSVersionTable.PSVersion.ToString()))) {
    $pwsh = Initialize-AgentInitPowerShell
    $forward = if ($Target) { '-Target', $Target } else { @() }
    & $pwsh -NoLogo -NoProfile -File $PSCommandPath @forward
    exit $LASTEXITCODE
}
$pwshOnPath = Get-AgentInitPwshOnPath
if (-not $pwshOnPath -or -not (Test-AgentInitPwsh $pwshOnPath.Path)) {
    Register-AgentInitPowerShellPath (Get-Process -Id $PID).Path
}
if (-not $Target) {
    Write-Host '请选择全局初始化目标：'
    Write-Host '  1. Codex'
    Write-Host '  2. Claude Code'
    Write-Host '  3. Universal（Grok Build、OpenCode、Gemini 等）'
    $Target = switch (Read-Host '输入序号') {
        '1' { 'codex' }
        '2' { 'claude' }
        '3' { 'universal' }
        default { throw '请输入 1、2 或 3。' }
    }
}
$Target = $Target.ToLowerInvariant()
. (Join-Path $PSScriptRoot 'scripts/target.ps1')
. (Join-Path $PSScriptRoot 'scripts/host-tools.ps1')
$rulesTargets = @(Get-AgentInitRuleTargets $Target)
foreach ($entry in $rulesTargets) {
    & (Join-Path $PSScriptRoot 'scripts/sync-agents.ps1') $entry -Validate
}

$previousPath = $env:PATH
try {
    Write-Output '==> 准备客户端 CLI、RTK 和 Plannotator'
    Update-AgentInitPath
    $cli = Get-AgentInitCli $Target
    if (-not (Find-AgentInitCommand $cli)) {
        $url = if ($cli -eq 'codex') { 'https://chatgpt.com/codex/install.ps1' } else { 'https://claude.ai/install.ps1' }
        $previousCodexMode = $env:CODEX_NON_INTERACTIVE
        try {
            if ($cli -eq 'codex') { $env:CODEX_NON_INTERACTIVE = '1' }
            Invoke-AgentInitInstaller $url
        } finally {
            $env:CODEX_NON_INTERACTIVE = $previousCodexMode
        }
        Update-AgentInitPath
    }
    Confirm-AgentInitCli $cli

    if (Find-AgentInitCommand rtk) { Confirm-AgentInitRtk }
    $winget = Find-AgentInitCommand winget
    if (-not $winget) { throw '缺少 winget。请按 INSTALL.md 的 Windows 指引准备 RTK。' }
    & $winget.Path install --id rtk-ai.rtk --exact --source winget --accept-package-agreements --accept-source-agreements
    # WinGet returns UPDATE_NOT_APPLICABLE when the installed version is current.
    if ($LASTEXITCODE -notin @(0, 0x8A15002B)) { throw "RTK 官方安装失败（退出码 $LASTEXITCODE）。" }
    Update-AgentInitPath
    $preparedPath = $env:PATH
    $wingetLinks = Join-Path $env:LOCALAPPDATA 'Microsoft/WinGet/Links'
    if (Test-Path -LiteralPath (Join-Path $wingetLinks 'rtk.exe') -PathType Leaf) {
        $env:PATH = $wingetLinks + [IO.Path]::PathSeparator + $env:PATH
    }
    Confirm-AgentInitRtk
    Invoke-AgentInitRtk $Target
    Invoke-AgentInitRtk $Target -Check
    $preparedRtk = Find-AgentInitCommand rtk
    $installedRtkVersion = (& $preparedRtk.Path --version | Out-String).Trim()
    $env:PATH = $preparedPath
    & (Join-Path $PSScriptRoot 'scripts/sync-review-tools.ps1') -Target $Target
    Update-AgentInitPath

    Write-Output '==> 同步全局规则并验证'
    foreach ($entry in $rulesTargets) {
        & (Join-Path $PSScriptRoot 'scripts/sync-agents.ps1') $entry
        & (Join-Path $PSScriptRoot 'scripts/sync-agents.ps1') $entry -Check
    }
} finally {
    $env:PATH = $previousPath
}

Write-Output '全局安装完成，工具和规则已通过安装验证。'
try {
    $currentRtk = Find-AgentInitCommand rtk
    $ready = (Test-AgentInitPwsh (Get-AgentInitPwshOnPath).Path) -and (Find-AgentInitCommand $cli) -and (Find-AgentInitCommand plannotator) -and $currentRtk -and
        (& $currentRtk.Path --version | Out-String).Trim() -eq $installedRtkVersion
} catch {
    $ready = $false
}
if (-not $ready) {
    Write-Output "当前 PATH 尚未解析到所需工具或 RTK 版本。请核对工具目录和 PATH 顺序，重开终端或客户端后运行 scripts/verify.ps1 $Target。"
}
if ($Target -eq 'universal') {
    Write-Output "请按所用客户端说明接入 $(Join-Path $HOME '.agents/AGENTS.md')。Codex 兜底已配置。"
}
Write-Output '请开启新客户端会话加载规则，并按需登录审阅引擎。'
