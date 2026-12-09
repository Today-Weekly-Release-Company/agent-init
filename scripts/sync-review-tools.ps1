param(
    [string]$UserHome = $HOME,
    [string]$LocalData = $env:LOCALAPPDATA,
    [string]$Target = 'codex',
    [switch]$Check
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'target.ps1')
. (Join-Path $PSScriptRoot 'host-tools.ps1')
$null = Get-AgentInitPaths $Target $UserHome
$previousUpdateCheck = $env:PLANNOTATOR_UPDATE_CHECK
$previousPath = $env:PATH
$env:PLANNOTATOR_UPDATE_CHECK = '0'
$lock = $null
$stage = $null
$lockPath = Join-Path $UserHome '.codex-init-review-tools.lock'

try {
    if (-not $Check) {
        try {
            $lock = [IO.File]::Open($lockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        } catch {
            throw "已有审阅工具初始化任务或无法创建锁 $lockPath。"
        }
    }
    $plannotator = Find-AgentInitCommand plannotator
    if (-not $plannotator -and -not $Check) {
        $destination = Join-Path $LocalData 'plannotator/plannotator.exe'
        foreach ($candidate in @($destination, (Join-Path $UserHome '.local/bin/plannotator.exe'), (Join-Path $UserHome '.local/bin/plannotator'))) {
            if (Test-Path -LiteralPath $candidate) {
                throw "检测到 $candidate，请按原安装渠道核对文件及 PATH。"
            }
        }
        Invoke-AgentInitInstaller 'https://plannotator.ai/install.ps1' @('-Minimal')
        $env:PATH += [IO.Path]::PathSeparator + (Split-Path -Parent $destination)
        $plannotator = Find-AgentInitCommand plannotator
    }
    if (-not $plannotator) { throw '当前 PATH 找不到 Plannotator，请检查工具目录或重开客户端。' }
    $exe = $plannotator.Path
    $repair = "$exe 缺少审阅能力。请按原安装渠道修复；旧套件安装可确认并移走该程序后重跑本入口。"
    $version = (& $exe --version | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $version -notmatch '^plannotator\s+\S+') { throw $repair }
    foreach ($surface in 'annotate', 'review') {
        $helpText = & $exe $surface --help | Out-String
        $flags = if ($surface -eq 'annotate') { '--gate', '--json', '--result-file' } else { '--gate', '--json', '--patch-file' }
        if ($LASTEXITCODE -ne 0) { throw $repair }
        foreach ($flag in $flags) { if (-not $helpText.Contains($flag)) { throw $repair } }
    }

    $dataDirectory = (& $exe data-dir | Out-String).TrimEnd([char[]]@([char]13, [char]10))
    if ($LASTEXITCODE -ne 0 -or $dataDirectory -notmatch '^(?:[A-Za-z]:[\\/]|\\\\[^\\])' -or $dataDirectory -match '[\r\n]') {
        throw "$exe data-dir 未返回绝对路径：$dataDirectory"
    }
    $guide = Join-Path $dataDirectory 'guide-instructions.md'
    if (-not $Check -and -not (Get-Item -LiteralPath $guide -Force -ErrorAction SilentlyContinue)) {
        [IO.Directory]::CreateDirectory($dataDirectory) | Out-Null
        $stage = Join-Path $dataDirectory ".agent-init-guide.$([guid]::NewGuid().ToString('N'))"
        [IO.File]::Copy((Join-Path $PSScriptRoot '../templates/plannotator/guide-instructions.md'), $stage)
        try {
            [IO.File]::Move($stage, $guide)
        } catch {
            if (-not [IO.File]::Exists($guide)) { throw "无法写入 Guide $guide ($($_.Exception.Message))" }
        }
    }
    try {
        $reader = [IO.File]::OpenRead($guide)
        $reader.Dispose()
    } catch {
        throw "Guide 缺失或不可读：$guide ($($_.Exception.Message))"
    }
    Write-Output "PASS  $version ($exe)，Guide $guide"

    if (-not $Check) {
        $codexDir = (Get-AgentInitPaths codex $UserHome).Directory
        $claudeDir = (Get-AgentInitPaths claude $UserHome).Directory
        $paths = (Join-Path $codexDir 'hooks.json'), (Join-Path $codexDir 'config.toml'),
            (Join-Path $claudeDir 'settings.json'), (Join-Path $claudeDir 'plugins/installed_plugins.json')
        foreach ($path in $paths) {
            if ((Test-Path -LiteralPath $path -PathType Leaf) -and (Select-String -LiteralPath $path -Pattern 'plannotator' -SimpleMatch -Quiet)) {
                Write-Output "请核对可能重复打开计划的旧 Plannotator 配置：$path"
            }
        }
    }
} finally {
    if ($stage) { [IO.File]::Delete($stage) }
    if ($lock) { $lock.Dispose(); [IO.File]::Delete($lockPath) }
    $env:PLANNOTATOR_UPDATE_CHECK = $previousUpdateCheck
    $env:PATH = $previousPath
}
