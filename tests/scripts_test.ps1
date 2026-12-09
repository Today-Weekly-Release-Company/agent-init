$ErrorActionPreference = 'Stop'

$projectDir = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("codex-init-test-{0}" -f [guid]::NewGuid().ToString('N'))
$codexDir = Join-Path $testRoot '.codex'
$stubDir = Join-Path $testRoot 'bin'
$originalCodexHome = $env:CODEX_HOME
$originalClaudeHome = $env:CLAUDE_CONFIG_DIR
$originalPath = $env:PATH
$originalUserPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$originalPowerShellVersion = $PSVersionTable.PSVersion
$originalReviewData = $env:CODEX_INIT_TEST_REVIEW_DATA
$utf8 = [System.Text.UTF8Encoding]::new($false)
$originalLocalData = $env:LOCALAPPDATA
$originalReviewAsset = $env:CODEX_INIT_TEST_REVIEW_ASSET
$originalReviewFailure = $env:CODEX_INIT_TEST_REVIEW_FAILURE

try {
    [System.IO.Directory]::CreateDirectory($codexDir) | Out-Null
    [System.IO.Directory]::CreateDirectory($stubDir) | Out-Null
    $env:CODEX_HOME = $codexDir
    $env:PATH = "$stubDir$([System.IO.Path]::PathSeparator)$originalPath"

    $agentsPath = Join-Path $codexDir 'AGENTS.md'
    $originalAgents = @'
# 用户已有规则

<!-- AI_DEV_KIT_START -->
旧内容
<!-- AI_DEV_KIT_END -->

<!-- OTHER_TOOL_START -->
保留其他工具托管内容
<!-- OTHER_TOOL_END -->
'@
    $originalAgents = ([string][char]0xFEFF) + ($originalAgents -replace "`r?`n", "`r`n")
    [IO.File]::WriteAllText($agentsPath, $originalAgents, $utf8)

    & (Join-Path $projectDir 'scripts/sync-agents.ps1') | Out-Null
    $firstSync = $utf8.GetString([IO.File]::ReadAllBytes($agentsPath))
    & (Join-Path $projectDir 'scripts/sync-agents.ps1') | Out-Null
    $secondSync = $utf8.GetString([IO.File]::ReadAllBytes($agentsPath))
    $backups = @(Get-ChildItem -LiteralPath $codexDir -Filter 'AGENTS.md.agent-init.bak.*')
    if ($firstSync -ne $secondSync -or
        [regex]::IsMatch($secondSync, '(?<!\r)\n') -or
        [regex]::Matches($secondSync, '(?m)^<!-- agent-init:start -->\r?$').Count -ne 1 -or
        -not $secondSync.StartsWith(([string][char]0xFEFF) + '# 用户已有规则', [StringComparison]::Ordinal) -or
        $secondSync.Contains('AI_DEV_KIT_START') -or
        -not $secondSync.Contains('保留其他工具托管内容') -or
        -not $secondSync.Contains('# agent-init 全局开发规则') -or
        [regex]::Matches($secondSync, '(?m)^## Windows Shell\r?$').Count -ne 1 -or
        $backups.Count -ne 1 -or
        $utf8.GetString([IO.File]::ReadAllBytes($backups[0].FullName)) -cne $originalAgents) {
        throw '全局 AGENTS.md 同步未通过幂等与保留检查。'
    }

    & (Join-Path $projectDir 'scripts/sync-agents.ps1') -Check
    . (Join-Path $projectDir 'scripts/target.ps1')
    $reviewHome = Join-Path $testRoot 'review tools'
    $reviewLocal = Join-Path $reviewHome 'local'
    $reviewData = Join-Path $reviewHome 'review data'
    $env:LOCALAPPDATA = $reviewLocal
    $env:CODEX_INIT_TEST_REVIEW_DATA = $reviewData
    $env:CODEX_INIT_TEST_REVIEW_ASSET = Join-Path $testRoot 'plannotator-fixture.exe'
    $env:CLAUDE_CONFIG_DIR = Join-Path $testRoot 'claude profile'
    [IO.Directory]::CreateDirectory($reviewHome) | Out-Null
    $reviewFixture = @{ Downloads = 0; DownloadFailure = $false }
    $source = Join-Path $testRoot 'PlannotatorFixture.cs'
    $program = @'
using System;
using System.IO;
using System.Reflection;
class PlannotatorFixture {
    static int Main(string[] args) {
        string name = Path.GetFileNameWithoutExtension(Assembly.GetExecutingAssembly().Location);
        if (name == "pwsh") {
            if (Array.IndexOf(args, "-Command") >= 0) {
                Console.WriteLine("7.7.1");
                return 0;
            }
            int script = Array.IndexOf(args, "-File");
            return script >= 0 && args.Length == script + 4 && args[script + 2] == "-Target" && args[script + 3] == "universal" ? 37 : 8;
        }
        if (name == "rtk") {
            switch (String.Join(" ", args)) {
                case "--version": Console.WriteLine("rtk 1.3.0"); return 0;
                case "gain --help": Console.WriteLine("Usage: rtk gain [OPTIONS]"); return 0;
                case "init --global --auto-patch --no-trust-filters": return 0;
                case "init --global --show":
                    Console.WriteLine("[ok] Hook: rtk hook claude (native binary command)");
                    return 0;
                default: return 1;
            }
        }
        switch (args[0]) {
            case "--version": Console.WriteLine("plannotator 0.40.1"); break;
            case "annotate": Console.WriteLine("--gate --json --result-file"); break;
            case "review": Console.WriteLine("--gate --json --patch-file"); break;
            case "data-dir": Console.WriteLine(Environment.GetEnvironmentVariable("CODEX_INIT_TEST_REVIEW_DATA")); break;
            default: return 1;
        }
        return 0;
    }
}
'@
    [IO.File]::WriteAllText($source, $program, $utf8)
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework/v4.0.30319/csc.exe'
    & $compiler /nologo /target:exe "/out:$env:CODEX_INIT_TEST_REVIEW_ASSET" $source
    if ($LASTEXITCODE -ne 0) { throw '无法编译 Windows Plannotator 测试程序。' }

    $fixturePwsh = Join-Path $stubDir 'pwsh.exe'
    [IO.File]::Copy($env:CODEX_INIT_TEST_REVIEW_ASSET, $fixturePwsh)
    . (Join-Path $projectDir 'scripts/install-powershell.ps1')
    if ((Get-AgentInitPwshOnPath).Path -ne $fixturePwsh -or -not (Test-AgentInitPwsh $fixturePwsh)) {
        throw '测试必须优先解析到临时 pwsh 夹具。'
    }
    $bootstrap = Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
    & $bootstrap -NoLogo -NoProfile -File (Join-Path $projectDir 'install.ps1') -Target universal
    if ($LASTEXITCODE -ne 37) { throw 'Windows PowerShell 5.1 应将安装目标传给 pwsh 并传播子进程退出码。' }

    & {
        . (Join-Path $projectDir 'scripts/install-powershell.ps1')
        foreach ($version in '5.1.0', '7.7.0', '7.7.1-preview.1', '7.8.0-rc.1', '7.8', '99999999999.0.0') {
            if (Test-AgentInitPowerShellVersion $version) { throw "不应接受 PowerShell 版本：$version" }
        }
        foreach ($version in '7.7.1', '7.7.2', '7.8.0', '7.10.0', '8.0.0') {
            if (-not (Test-AgentInitPowerShellVersion $version)) { throw "应复用较新的 PowerShell 稳定版：$version" }
        }
        $installedPrograms = Join-Path $testRoot 'PowerShell package test'
        $installFixture = @{ Urls = @(); Extracts = 0; Failure = '' }
        function Invoke-WebRequest {
            param([switch]$UseBasicParsing, $TimeoutSec, $Uri, $OutFile)
            $installFixture.Urls += $Uri
            if ($installFixture.Failure -eq 'download') { throw '模拟下载失败' }
            [IO.File]::WriteAllText($OutFile, 'fake zip')
        }
        function Get-FileHash {
            param($LiteralPath, $Algorithm)
            $hash = if ($installFixture.Failure -eq 'hash') { '0' * 64 }
                elseif ($LiteralPath -like '*-win-arm64.zip') { 'b0717912547d5ec7c1cf02ab61543fe1034ac6d1e91a4bba96d317cab5b9fe42' }
                else { '8f4c3878c8da9a5a599c23294fd585ab3c4269a4ec140cf18b7904cdca132a48' }
            [PSCustomObject]@{ Hash = $hash }
        }
        function Expand-Archive {
            param($LiteralPath, $DestinationPath)
            $installFixture.Extracts++
            [IO.Directory]::CreateDirectory($DestinationPath) | Out-Null
            [IO.File]::Copy($fixturePwsh, (Join-Path $DestinationPath 'pwsh.exe'))
        }

        foreach ($failure in 'download', 'hash') {
            $installFixture.Failure = $failure
            $caught = $false
            try { $null = Install-AgentInitPowerShell $installedPrograms x64 } catch { $caught = $true }
            if (-not $caught -or $installFixture.Extracts -or @(Get-ChildItem -LiteralPath $installedPrograms -Force).Count -ne 0) {
                throw '下载或校验失败时不得发布 PowerShell 或残留暂存目录。'
            }
        }
        $installFixture.Failure = ''
        $installed = Install-AgentInitPowerShell $installedPrograms arm64
        if ($installed -ne (Install-AgentInitPowerShell $installedPrograms arm64) -or
            $installFixture.Urls.Count -ne 3 -or $installFixture.Urls[-1] -notlike '*-win-arm64.zip' -or $installFixture.Extracts -ne 1) {
            throw '安装应选择 ARM64 资产，重复运行时复用已验证的版本。'
        }
    }

    $hooksPath = Join-Path $codexDir 'hooks.json'
    [IO.File]::WriteAllText($hooksPath, '{"Stop":"plannotator plan"}', $utf8)
    $reviewScript = Join-Path $projectDir 'scripts/sync-review-tools.ps1'
    & {
        function Invoke-WebRequest {
            param([switch]$UseBasicParsing, $TimeoutSec, $Uri, $OutFile)
            $reviewFixture.Downloads++
            if ($Uri -ne 'https://plannotator.ai/install.ps1') { throw "意外的下载地址 $Uri" }
            if ($reviewFixture.DownloadFailure) { throw '模拟下载失败' }
            $upstream = @'
param([switch]$Minimal)
if (-not $Minimal -or $env:CODEX_INIT_TEST_REVIEW_FAILURE) { exit 19 }
$directory = Join-Path $env:LOCALAPPDATA 'plannotator'
[IO.Directory]::CreateDirectory($directory) | Out-Null
[IO.File]::Copy($env:CODEX_INIT_TEST_REVIEW_ASSET, (Join-Path $directory 'plannotator.exe'))
'@
            [IO.File]::WriteAllText($OutFile, $upstream, $utf8)
        }
        $installed = Join-Path $reviewLocal 'plannotator/plannotator.exe'
        $guide = Join-Path $reviewData 'guide-instructions.md'
        $lockPath = Join-Path $reviewHome '.codex-init-review-tools.lock'
        foreach ($failure in 'download', 'installer') {
            $reviewFixture.DownloadFailure = $failure -eq 'download'
            $env:CODEX_INIT_TEST_REVIEW_FAILURE = if ($failure -eq 'installer') { 'yes' } else { $null }
            $caught = $false
            try { & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-Null } catch { $caught = $true }
            if (-not $caught -or (Test-Path -LiteralPath $installed) -or (Test-Path -LiteralPath $lockPath)) {
                throw "官方最小安装失败时应退出并清理锁：$failure"
            }
        }
        $env:CODEX_INIT_TEST_REVIEW_FAILURE = $null
        $output = & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-String
        if ((& $installed --version) -ne 'plannotator 0.40.1' -or -not $output.Contains('可能重复打开计划') -or
            -not [IO.File]::ReadAllText($guide).Contains('概览先给结论，优先用短句。') -or
            (Test-Path -LiteralPath (Join-Path $reviewHome '.agents/skills'))) {
            throw '未按官方最小模式安装或未生成中文 Guide。'
        }
        $originalGuide = "个人导览`r`n"
        [IO.File]::WriteAllText($guide, $originalGuide, $utf8)
        $before = $reviewFixture.Downloads
        $env:PATH = "$stubDir;$([IO.Path]::GetDirectoryName($installed));$originalPath"
        & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal -Target universal | Out-Null
        & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal -Target claude -Check | Out-Null
        if ($reviewFixture.Downloads -ne $before -or [IO.File]::ReadAllText($guide) -cne $originalGuide -or
            [IO.File]::ReadAllText($hooksPath) -cne '{"Stop":"plannotator plan"}') {
            throw '检查或重装破坏了个人 Guide、原有 Hook 或复用规则。'
        }
        [IO.File]::Delete($guide)
        $caught = $false
        try { & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal -Check | Out-Null } catch {
            if ($_.Exception.Message -notlike '*Guide*') { throw }
            $caught = $true
        }
        if (-not $caught -or (Test-Path -LiteralPath $guide)) { throw '只读验证应报告 Guide 缺失。' }
    }

    $targets = @(Get-AgentInitRuleTargets universal $reviewHome)
    if (($targets -join ',') -ne 'codex,universal') { throw 'Universal 应同时配置 Codex 和共享规则。' }
    $env:CODEX_HOME = Join-Path $reviewHome '.agents'
    if ((@(Get-AgentInitRuleTargets universal $reviewHome) -join ',') -ne 'codex') {
        throw '两个规则入口为同一文件时应只写一次。'
    }
    foreach ($target in 'universal', 'claude') {
        foreach ($entry in (Get-AgentInitRuleTargets $target $reviewHome)) {
            & (Join-Path $projectDir 'scripts/sync-agents.ps1') -Target $entry -UserHome $reviewHome -Validate
            & (Join-Path $projectDir 'scripts/sync-agents.ps1') -Target $entry -UserHome $reviewHome | Out-Null
            & (Join-Path $projectDir 'scripts/sync-agents.ps1') -Target $entry -UserHome $reviewHome -Check | Out-Null
        }
    }

    [IO.File]::WriteAllText((Join-Path $reviewData 'guide-instructions.md'), '个人导览', $utf8)
    $rtkCommand = @'
@echo off
if "%~1"=="--version" (echo rtk 1.3.0& exit /b 0)
if "%~1"=="gain" (echo Usage: rtk gain [OPTIONS]& exit /b 0)
if "%~3"=="--show" (
  echo [ok] Hook: rtk hook claude ^(native binary command^)
  if defined CODEX_INIT_TEST_BROKEN_CLAUDE echo [warn] settings.json: PreToolUse hook misses matcher Bash
  exit /b 0
)
if "%~4"=="--show" (echo [ok] Global hook:& exit /b 0)
if "%~4"=="--no-trust-filters" exit /b 0
exit /b 9
'@
    [IO.File]::WriteAllText((Join-Path $stubDir 'rtk.cmd'), ($rtkCommand -replace "\r?\n", "`r`n"), $utf8)
    [IO.File]::WriteAllText((Join-Path $stubDir 'winget.cmd'), "@echo off`r`nexit /b 0`r`n", $utf8)
    foreach ($cli in 'codex', 'claude') {
        $version = if ($cli -eq 'codex') { 'codex-cli 0.200.0' } else { '2.1.100 (Claude Code)' }
        [IO.File]::WriteAllText((Join-Path $stubDir "$cli.cmd"), "@echo off`r`necho $version`r`nexit /b 0`r`n", $utf8)
    }
    # The bootstrap process above was tested separately. Exercise the tool phase with its required version.
    $PSVersionTable.PSVersion = [version]'7.7.1'
    foreach ($target in 'codex', 'claude') {
        $output = & (Join-Path $projectDir 'install.ps1') -Target $target | Out-String
        if (-not $output.Contains('PASS') -or -not $output.Contains('Guide')) { throw "完整 $target 安装没有回读验证。" }
    }

    $savedFixturePath = $env:PATH
    $savedBrokenHook = $env:CODEX_INIT_TEST_BROKEN_CLAUDE
    try {
        $env:CODEX_INIT_TEST_BROKEN_CLAUDE = 'yes'
        $rejected = $false
        try { & (Join-Path $projectDir 'scripts/verify.ps1') claude | Out-Null } catch {
            if ($_.Exception.Message -notlike '*全局 Hook*') { throw }
            $rejected = $true
        }
        if (-not $rejected) { throw '应拒绝原生 Hook 注册缺项。' }
        $env:CODEX_INIT_TEST_BROKEN_CLAUDE = $null

        $wingetLinks = Join-Path $reviewLocal 'Microsoft/WinGet/Links'
        [IO.Directory]::CreateDirectory($wingetLinks) | Out-Null
        [IO.File]::Copy($env:CODEX_INIT_TEST_REVIEW_ASSET, (Join-Path $wingetLinks 'rtk.exe'))
        [IO.File]::Delete((Join-Path $stubDir 'rtk.cmd'))
        $stalePath = "$stubDir;$env:WINDIR\System32"
        $env:PATH = $stalePath
        $output = & (Join-Path $projectDir 'install.ps1') -Target claude | Out-String
        if (-not $output.Contains('全局安装完成，工具和规则已通过安装验证。') -or
            -not $output.Contains('当前 PATH 尚未解析') -or $env:PATH -cne $stalePath) {
            throw '首次安装应使用 WinGet 和 Plannotator 目录完成验证，并提示调用环境更新 PATH。'
        }
        $rejected = $false
        try { & (Join-Path $projectDir 'scripts/verify.ps1') claude | Out-Null } catch {
            if ($_.Exception.Message -notlike '*当前 PATH 找不到 RTK*') { throw }
            $rejected = $true
        }
        if (-not $rejected) { throw '只读验证应拒绝当前 PATH 缺失的工具。' }

        $env:PATH = "$stalePath;$wingetLinks;$(Join-Path $reviewLocal 'plannotator')"
        & (Join-Path $projectDir 'scripts/verify.ps1') claude | Out-Null
    } finally {
        $env:PATH = $savedFixturePath
        $env:CODEX_INIT_TEST_BROKEN_CLAUDE = $savedBrokenHook
    }

    $brokenDir = Join-Path $testRoot 'broken'
    [System.IO.Directory]::CreateDirectory($brokenDir) | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $brokenDir 'AGENTS.md'), "<!-- AI_DEV_KIT_END -->`n<!-- AI_DEV_KIT_START -->`n", $utf8)
    $env:CODEX_HOME = $brokenDir
    $rejected = $false
    try { & (Join-Path $projectDir 'scripts/sync-agents.ps1') | Out-Null } catch { $rejected = $true }
    if (-not $rejected) { throw 'sync-agents.ps1 应拒绝顺序错误的标记。' }

    $conflictingRules = "<!-- agent-init:start -->`n个人内容`n<!-- AI_DEV_KIT_END -->"
    $conflictPath = Join-Path $brokenDir 'AGENTS.md'
    [IO.File]::WriteAllText($conflictPath, $conflictingRules, $utf8)
    $rejected = $false
    try { & (Join-Path $projectDir 'scripts/sync-agents.ps1') | Out-Null } catch { $rejected = $true }
    if (-not $rejected -or [IO.File]::ReadAllText($conflictPath) -cne $conflictingRules) {
        throw 'sync-agents.ps1 应拒绝混用新旧托管标记并保留原文件。'
    }

    $env:CODEX_HOME = $codexDir
    [System.IO.File]::WriteAllText((Join-Path $codexDir 'AGENTS.override.md'), '覆盖规则', $utf8)
    $rejected = $false
    try { & (Join-Path $projectDir 'scripts/verify.ps1') | Out-Null } catch { $rejected = $true }
    if (-not $rejected) { throw 'verify.ps1 应在全局规则被 override 遮蔽时失败。' }

    if ([Environment]::GetEnvironmentVariable('Path', 'User') -cne $originalUserPath) {
        throw '测试夹具不应写入用户 PATH。'
    }
    Write-Output 'scripts_test.ps1: passed'
} finally {
    $env:CODEX_HOME = $originalCodexHome
    $env:CLAUDE_CONFIG_DIR = $originalClaudeHome
    $env:PATH = $originalPath
    $PSVersionTable.PSVersion = $originalPowerShellVersion
    if ([Environment]::GetEnvironmentVariable('Path', 'User') -cne $originalUserPath) {
        [Environment]::SetEnvironmentVariable('Path', $originalUserPath, 'User')
    }
    $env:CODEX_INIT_TEST_REVIEW_DATA = $originalReviewData
    $env:CODEX_INIT_TEST_REVIEW_ASSET = $originalReviewAsset
    $env:CODEX_INIT_TEST_REVIEW_FAILURE = $originalReviewFailure
    $env:LOCALAPPDATA = $originalLocalData
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
