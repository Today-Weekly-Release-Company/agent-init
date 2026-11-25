$ErrorActionPreference = 'Stop'

$projectDir = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("codex-init-test-{0}" -f [guid]::NewGuid().ToString('N'))
$codexDir = Join-Path $testRoot '.codex'
$stubDir = Join-Path $testRoot 'bin'
$originalCodexHome = $env:CODEX_HOME
$originalPath = $env:PATH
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

    $reviewHome = Join-Path $testRoot '审阅工具'
    $reviewLocal = Join-Path $reviewHome 'local'
    $reviewData = Join-Path $reviewHome '数据'
    $reviewSkills = Join-Path $reviewHome '.agents/skills'
    $existingSkill = Join-Path $reviewSkills 'plannotator-review/SKILL.md'
    [IO.Directory]::CreateDirectory((Split-Path -Parent $existingSkill)) | Out-Null
    [IO.File]::WriteAllText($existingSkill, '个人技能', $utf8)
    $hooksPath = Join-Path $codexDir 'hooks.json'
    [IO.File]::WriteAllText($hooksPath, '{"Stop":"plannotator plan"}', $utf8)
    $reviewFixture = @{ Codex = '0.199.0'; Downloads = [Collections.Generic.List[string]]::new(); Plannotator = $false; BadChecksum = $false }

    & {
        function Get-Command {
            param($Name, $CommandType)
            switch ($Name) {
                'codex' { [PSCustomObject]@{ Source = 'Invoke-FixtureCodex' } }
                'plannotator.exe' {
                    if ($reviewFixture.Plannotator -or [IO.File]::Exists((Join-Path $reviewLocal 'plannotator/plannotator.exe'))) {
                        [PSCustomObject]@{ Source = 'Invoke-FixturePlannotator' }
                    }
                }
                default { Microsoft.PowerShell.Core\Get-Command @PSBoundParameters }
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
        function Invoke-FixturePlannotator {
            $global:LASTEXITCODE = 0
            switch ($args[0]) {
                '--version' { 'plannotator 0.29.3' }
                'annotate' { '--gate --json --result-file' }
                'review' { '--gate --json --patch-file' }
                'data-dir' { $reviewData }
                default { throw 'Unexpected Plannotator arguments' }
            }
        }
        function Invoke-RestMethod {
            param([switch]$UseBasicParsing, $TimeoutSec, $Uri)
            if ($Uri -ne 'https://releases.openai.com/codex/channels/latest') { throw "Unexpected release URL $Uri" }
            [PSCustomObject]@{ tag_name = 'rust-v0.200.0' }
        }
        function Invoke-WebRequest {
            param([switch]$UseBasicParsing, $TimeoutSec, $Uri, $OutFile)
            $reviewFixture.Downloads.Add($Uri)
            $content = switch -Regex ($Uri) {
                '/releases/download/v0\.29\.3/plannotator-win32-(?:arm64|x64)\.exe$' { 'fixture binary' }
                '/releases/download/v0\.29\.3/plannotator-win32-(?:arm64|x64)\.exe\.sha256$' {
                    if ($reviewFixture.BadChecksum) { '0' * 64 } else {
                        (Get-FileHash -LiteralPath (Join-Path (Split-Path -Parent $OutFile) 'plannotator.exe') -Algorithm SHA256).Hash
                    }
                }
                '/v0\.29\.3/apps/skills/core/plannotator[^/]*(?:/SKILL\.md|/agents/openai\.yaml)$' { 'official fixture skill' }
                default { throw "Unexpected download URL $Uri" }
            }
            [IO.File]::WriteAllText($OutFile, $content, $utf8)
        }

        $originalArchitecture = $env:PROCESSOR_ARCHITECTURE
        try {
            $env:PROCESSOR_ARCHITECTURE = 'AMD64'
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
            & $reviewScript -UserHome $reviewHome -LocalData $reviewLocal | Out-Null
            if ($reviewFixture.Downloads.Count -ne 0 -or [IO.File]::ReadAllText($guide) -ne '个人导览') {
                throw '重跑应复用工具并保留个人导览。'
            }
        } finally { $env:PROCESSOR_ARCHITECTURE = $originalArchitecture }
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
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
