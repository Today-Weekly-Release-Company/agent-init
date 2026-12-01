$ErrorActionPreference = 'Stop'

$projectDir = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("codex-init-test-{0}" -f [guid]::NewGuid().ToString('N'))
$codexDir = Join-Path $testRoot '.codex'
$stubDir = Join-Path $testRoot 'bin'
$originalCodexHome = $env:CODEX_HOME
$originalPath = $env:PATH
$originalReviewData = $env:CODEX_INIT_TEST_REVIEW_DATA
$utf8 = [System.Text.UTF8Encoding]::new($false)
$isNativeWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT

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
    [System.IO.File]::WriteAllText($agentsPath, ($originalAgents -replace "`r?`n", "`r`n"), $utf8)

    & (Join-Path $projectDir 'scripts/sync-agents.ps1') | Out-Null
    $firstSync = [System.IO.File]::ReadAllText($agentsPath)
    & (Join-Path $projectDir 'scripts/sync-agents.ps1') | Out-Null
    $secondSync = [System.IO.File]::ReadAllText($agentsPath)
    if ($firstSync -ne $secondSync -or
        [regex]::IsMatch($secondSync, '(?<!\r)\n') -or
        [regex]::Matches($secondSync, '(?m)^<!-- AI_DEV_KIT_START -->\r?$').Count -ne 1 -or
        -not $secondSync.Contains('# 用户已有规则') -or
        -not $secondSync.Contains('保留其他工具托管内容') -or
        -not $secondSync.Contains('# codex-init 全局开发规则') -or
        -not (Test-Path -LiteralPath "$agentsPath.ai-dev-kit.bak")) {
        throw '全局 AGENTS.md 同步未通过幂等与保留检查。'
    }

    if ($isNativeWindows) {
        [System.IO.File]::WriteAllText((Join-Path $stubDir 'rtk.cmd'), "@echo off`r`nexit /b 0`r`n", $utf8)
    } else {
        $path = Join-Path $stubDir 'rtk'
        [System.IO.File]::WriteAllText($path, "#!/bin/sh`nexit 0`n", $utf8)
        & chmod +x $path
    }

    & (Join-Path $projectDir 'scripts/verify.ps1')

    $reviewHome = Join-Path $testRoot 'review tools'
    $reviewLocal = Join-Path $reviewHome 'local'
    $reviewData = Join-Path $reviewHome 'review data'
    $reviewSkills = Join-Path $reviewHome '.agents/skills'
    $existingSkill = Join-Path $reviewSkills 'plannotator-review/SKILL.md'
    [IO.Directory]::CreateDirectory((Split-Path -Parent $existingSkill)) | Out-Null
    [IO.File]::WriteAllText($existingSkill, '个人技能', $utf8)
    $hooksPath = Join-Path $codexDir 'hooks.json'
    [IO.File]::WriteAllText($hooksPath, '{"Stop":"plannotator plan"}', $utf8)
    $env:CODEX_INIT_TEST_REVIEW_DATA = $reviewData
    $reviewFixture = @{
        Codex = '0.199.0'; Downloads = [Collections.Generic.List[string]]::new(); ReleaseChecks = 0
        Tag = 'v0.40.1'; Prerelease = $false; BadChecksum = $false; BadDownload = $false
    }
    foreach ($fixtureVersion in '0.40.1', '0.40.2', '0.40.3') {
        $reviewAsset = Join-Path $testRoot "fixture-v$fixtureVersion.exe"
        $reviewHelp = if ($fixtureVersion -eq '0.40.3') { '--json' } else { '--gate --json --patch-file' }
        if ($isNativeWindows) {
            $source = Join-Path $testRoot 'PlannotatorFixture.cs'
            $program = @'
using System;
class PlannotatorFixture {
    static int Main(string[] args) {
        switch (args[0]) {
            case "--version": Console.WriteLine("plannotator __VERSION__"); break;
            case "annotate": Console.WriteLine("--gate --json --result-file"); break;
            case "review": Console.WriteLine("__REVIEW_HELP__"); break;
            case "data-dir": Console.WriteLine(Environment.GetEnvironmentVariable("CODEX_INIT_TEST_REVIEW_DATA")); break;
            default: return 1;
        }
        return 0;
    }
}
'@
            [IO.File]::WriteAllText($source, $program.Replace('__VERSION__', $fixtureVersion).Replace('__REVIEW_HELP__', $reviewHelp), $utf8)
            $compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework/v4.0.30319/csc.exe'
            & $compiler /nologo /target:exe "/out:$reviewAsset" $source
            if ($LASTEXITCODE -ne 0) { throw '无法编译 Windows Plannotator 测试程序。' }
        } else {
            $program = @'
#!/bin/sh
case "$1" in
    --version) printf 'plannotator __VERSION__\n' ;;
    annotate) printf '%s\n' '--gate --json --result-file' ;;
    review) printf '%s\n' '__REVIEW_HELP__' ;;
    data-dir) printf '%s\n' "$CODEX_INIT_TEST_REVIEW_DATA" ;;
    *) exit 1 ;;
esac
'@
            [IO.File]::WriteAllText($reviewAsset, $program.Replace('__VERSION__', $fixtureVersion).Replace('__REVIEW_HELP__', $reviewHelp), $utf8)
            & chmod +x $reviewAsset
        }
    }

    & {
        function Get-Command {
            param($Name, $CommandType)
            switch ($Name) {
                'codex' { [PSCustomObject]@{ Source = 'Invoke-FixtureCodex' } }
                default { Microsoft.PowerShell.Core\Get-Command @PSBoundParameters -ErrorAction SilentlyContinue }
            }
        }
        function Invoke-FixtureCodex {
            $global:LASTEXITCODE = 0
            switch ($args[0]) {
                '--version' { 'codex-cli ' + $reviewFixture.Codex }
                '--help' { '  update  Update Codex' }
                'update' { $reviewFixture.Codex = '0.200.0' }
                default { throw 'Unexpected Codex arguments' }
            }
        }
        function Invoke-RestMethod {
            param([switch]$UseBasicParsing, $TimeoutSec, $Uri)
            switch ($Uri) {
                'https://releases.openai.com/codex/channels/latest' { [PSCustomObject]@{ tag_name = 'rust-v0.200.0' } }
                'https://api.github.com/repos/backnotprop/plannotator/releases/latest' {
                    $reviewFixture.ReleaseChecks++
                    [PSCustomObject]@{ tag_name = $reviewFixture.Tag; draft = $false; prerelease = $reviewFixture.Prerelease }
                }
                default { throw "Unexpected release URL $Uri" }
            }
        }
        function Invoke-WebRequest {
            param([switch]$UseBasicParsing, $TimeoutSec, $Uri, $OutFile)
            $reviewFixture.Downloads.Add($Uri)
            $tag = [regex]::Match($Uri, '/releases/download/(v0\.40\.[123])/').Groups[1].Value
            $reviewAsset = Join-Path $testRoot "fixture-$tag.exe"
            if ($tag -and $Uri -match '/plannotator-win32-(?:arm64|x64)\.exe$') {
                if ($reviewFixture.BadDownload) { throw 'Fixture download interrupted' }
                [IO.File]::Copy($reviewAsset, $OutFile)
                return
            }
            $content = switch -Regex ($Uri) {
                '/releases/download/v0\.40\.[123]/plannotator-win32-(?:arm64|x64)\.exe\.sha256$' {
                    if ($reviewFixture.BadChecksum) { '0' * 64 } else {
                        (Get-FileHash -LiteralPath $reviewAsset -Algorithm SHA256).Hash
                    }
                }
                '/apps/skills/core/plannotator[^/]*(?:/SKILL\.md|/agents/openai\.yaml)$' { 'official fixture skill' }
                default { throw "Unexpected download URL $Uri" }
            }
            [IO.File]::WriteAllText($OutFile, $content, $utf8)
        }

        $originalArchitecture = $env:PROCESSOR_ARCHITECTURE
        $originalTranslatedArchitecture = $env:PROCESSOR_ARCHITEW6432
        try {
            $env:PROCESSOR_ARCHITECTURE = 'AMD64'
            $env:PROCESSOR_ARCHITEW6432 = 'ARM64'
            $reviewScript = Join-Path $projectDir 'scripts/sync-review-tools.ps1'
            $reviewFixture.BadChecksum = $true
            $caught = $false
            try { & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-Null } catch {
                if ($_.Exception.Message -notlike '*校验和不匹配*') { throw }
                $caught = $true
            }
            if (-not $caught -or (Test-Path -LiteralPath (Join-Path $reviewLocal 'plannotator/plannotator.exe'))) {
                throw '校验和错误时不得安装 Plannotator。'
            }
            $reviewFixture.BadChecksum = $false
            $output = & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-String
            $installed = Join-Path $reviewLocal 'plannotator/plannotator.exe'
            if ((& $installed --version) -ne 'plannotator 0.40.1' -or
                $reviewFixture.Downloads -notcontains 'https://github.com/backnotprop/plannotator/releases/download/v0.40.1/plannotator-win32-arm64.exe') {
                throw '未安装对应 Windows ARM64 的官方稳定版。'
            }
            if ($output -notmatch '旧计划 Hook' -or $reviewFixture.Codex -ne '0.200.0' -or
                [IO.File]::ReadAllText($existingSkill) -ne '个人技能' -or [IO.File]::ReadAllText($hooksPath) -ne '{"Stop":"plannotator plan"}') {
                throw '审阅工具初始化未保留现有配置或未更新 Codex CLI。'
            }
            $guide = Join-Path $reviewData 'guide-instructions.md'
            if ([IO.File]::ReadAllText($guide) -notmatch '简体中文' -or
                -not (Test-Path -LiteralPath (Join-Path $reviewSkills 'plannotator-annotate/agents/openai.yaml'))) {
                throw '未初始化中文导览或共享技能。'
            }
            [IO.File]::WriteAllText($guide, '个人导览', $utf8)
            $reviewFixture.Downloads.Clear()
            $reviewFixture.ReleaseChecks = 0
            & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-Null
            if ($reviewFixture.ReleaseChecks -ne 1 -or $reviewFixture.Downloads.Count -ne 0 -or [IO.File]::ReadAllText($guide) -ne '个人导览') {
                throw '重跑应复用工具并保留个人导览。'
            }
            $env:PROCESSOR_ARCHITEW6432 = $null
            $reviewFixture.Tag = 'v0.40.2'
            if ($isNativeWindows) {
                $inUse = [IO.File]::Open($installed, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
                try { $output = & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal 3>&1 | Out-String }
                finally { $inUse.Dispose() }
                if ((& $installed --version) -ne 'plannotator 0.40.1' -or -not $output.Contains('保留当前版本')) {
                    throw 'Windows 上正在使用的版本无法替换时，应保留该版本并报告原因。'
                }
            }
            & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-Null
            if ((& $installed --version) -ne 'plannotator 0.40.2' -or [IO.File]::ReadAllText($guide) -ne '个人导览' -or
                [IO.File]::ReadAllText($existingSkill) -ne '个人技能' -or [IO.File]::ReadAllText($hooksPath) -ne '{"Stop":"plannotator plan"}' -or
                $reviewFixture.Downloads -notcontains 'https://github.com/backnotprop/plannotator/releases/download/v0.40.2/plannotator-win32-x64.exe') {
                throw '重跑应更新受管 Plannotator 并保留个人配置。'
            }

            $reviewFixture.Tag = 'v0.40.1'
            & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-Null
            if ((& $installed --version) -ne 'plannotator 0.40.2') { throw '官方稳定标签回退时应保留已有较新版本。' }

            $reviewFixture.Tag = 'v0.40.3'
            foreach ($failure in @(
                @{ Setting = 'BadDownload'; Message = '无法下载 Plannotator v0.40.3' }
                @{ Setting = 'BadChecksum'; Message = '官方校验和不匹配' }
                @{ Setting = 'Prerelease'; Message = '未返回有效的 Plannotator 稳定版本' }
                @{ Setting = $null; Message = '候选程序未通过版本或审阅能力验证' }
            )) {
                if ($failure.Setting) { $reviewFixture[$failure.Setting] = $true }
                $output = & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal 3>&1 | Out-String
                if ((& $installed --version) -ne 'plannotator 0.40.2' -or -not $output.Contains($failure.Message) -or
                    -not $output.Contains('保留当前版本') -or [IO.File]::ReadAllText($guide) -ne '个人导览') {
                    throw "更新失败时应报告原因并保留版本及导览。$output"
                }
                if ($failure.Setting) { $reviewFixture[$failure.Setting] = $false }
            }

            $reviewFixture.ReleaseChecks = 0
            $manualAsset = Join-Path $testRoot 'fixture-v0.40.1.exe'
            $externalExtensions = if ($isNativeWindows) { '.cmd', '.bat' } else { '.exe' }
            foreach ($extension in $externalExtensions) {
                $externalBinary = Join-Path $stubDir "plannotator$extension"
                if ($isNativeWindows) {
                    [IO.File]::WriteAllText($externalBinary, "@echo off`r`n`"$manualAsset`" %*`r`n", $utf8)
                } else {
                    [IO.File]::Copy($manualAsset, $externalBinary)
                }
                & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-Null
                if ((& $externalBinary --version) -ne 'plannotator 0.40.1' -or $reviewFixture.ReleaseChecks -ne 0) {
                    throw "PATH 上的 $extension 入口应继续由原渠道管理。"
                }
                [IO.File]::Delete($externalBinary)
            }
            [IO.File]::Copy($manualAsset, $installed, $true)
            & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-Null
            if ((& $installed --version) -ne 'plannotator 0.40.1' -or $reviewFixture.ReleaseChecks -ne 0) {
                throw '应保留在相同安装位置手动替换且已无法确证来源的 Plannotator。'
            }
        } finally {
            $env:PROCESSOR_ARCHITECTURE = $originalArchitecture
            $env:PROCESSOR_ARCHITEW6432 = $originalTranslatedArchitecture
        }
    }

    $brokenDir = Join-Path $testRoot 'broken'
    [System.IO.Directory]::CreateDirectory($brokenDir) | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $brokenDir 'AGENTS.md'), "<!-- AI_DEV_KIT_END -->`n<!-- AI_DEV_KIT_START -->`n", $utf8)
    $env:CODEX_HOME = $brokenDir
    $rejected = $false
    try { & (Join-Path $projectDir 'scripts/sync-agents.ps1') | Out-Null } catch { $rejected = $true }
    if (-not $rejected) { throw 'sync-agents.ps1 应拒绝顺序错误的标记。' }

    $env:CODEX_HOME = $codexDir
    [System.IO.File]::WriteAllText((Join-Path $codexDir 'AGENTS.override.md'), '覆盖规则', $utf8)
    $rejected = $false
    try { & (Join-Path $projectDir 'scripts/verify.ps1') | Out-Null } catch { $rejected = $true }
    if (-not $rejected) { throw 'verify.ps1 应在全局规则被 override 遮蔽时失败。' }

    Write-Output 'scripts_test.ps1: passed'
} finally {
    $env:CODEX_HOME = $originalCodexHome
    $env:PATH = $originalPath
    $env:CODEX_INIT_TEST_REVIEW_DATA = $originalReviewData
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
