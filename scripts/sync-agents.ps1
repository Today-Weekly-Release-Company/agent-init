param(
    [string]$Target = 'codex',
    [switch]$Check,
    [switch]$Validate,
    [string]$UserHome = $HOME
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'target.ps1')
$paths = Get-AgentInitPaths $Target $UserHome
$rules = $paths.Rules
$templatePath = Join-Path $PSScriptRoot '../templates/AGENTS.md'
$template = [IO.File]::ReadAllText($templatePath).TrimEnd([char[]]@("`r", "`n"))
if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
    $windowsTemplatePath = Join-Path $PSScriptRoot '../templates/AGENTS.windows.md'
    $template += "`n`n" + [IO.File]::ReadAllText($windowsTemplatePath).TrimEnd([char[]]@("`r", "`n"))
}
$utf8 = [Text.UTF8Encoding]::new($false, $true)

function Get-RulesItem {
    if ($Target -eq 'codex') {
        $override = Join-Path $paths.Directory 'AGENTS.override.md'
        if ([IO.File]::Exists($override) -and [IO.File]::ReadAllText($override).Trim().Length -gt 0) {
            throw "Codex 正在优先读取 $override，请先确认规则入口。"
        }
    }
    $item = Get-Item -LiteralPath $rules -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw "保留已有链接或非普通文件 $rules，请确认实际规则入口。"
    }
    return $item
}

function Merge-Rules([string]$Existing) {
    if ($Existing.Contains([char]0)) { throw "$rules 需要使用 UTF-8 编码，请先确认文件内容。" }

    $bom = if ($Existing.StartsWith([string][char]0xFEFF, [StringComparison]::Ordinal)) { [string][char]0xFEFF } else { '' }
    $body = $Existing.Substring($bom.Length)
    $start = '<!-- agent-init:start -->'
    $end = '<!-- agent-init:end -->'
    $starts = $start
    $ends = $end
    if ($Target -eq 'codex') {
        $starts += '|<!-- AI_DEV_KIT_START -->'
        $ends += '|<!-- AI_DEV_KIT_END -->'
    }
    $startMatches = [regex]::Matches($body, "(?m)^($starts)(?=`r?$)")
    $endMatches = [regex]::Matches($body, "(?m)^($ends)(?=`r?$)")
    if ($startMatches.Count -ne $endMatches.Count -or $startMatches.Count -gt 1) {
        throw "$rules 的托管标记不完整或重复。"
    }

    $newline = if ($body -match '^[^\n]*?\r\n') { "`r`n" } else { "`n" }
    $managed = $start + $newline + ($template -replace "`r?`n", $newline) + $newline + $end
    if ($startMatches.Count -eq 1) {
        $first = $startMatches[0]
        $last = $endMatches[0]
        if ($first.Index -ge $last.Index -or (($first.Value -ceq $start) -ne ($last.Value -ceq $end))) {
            throw "$rules 的托管标记顺序或配对错误。"
        }
        return $bom + $body.Substring(0, $first.Index) + $managed + $body.Substring($last.Index + $last.Length)
    }
    if ($body.Length -eq 0) { return $bom + $managed + $newline }
    $separator = if ($body.EndsWith("`n")) { $newline } else { $newline + $newline }
    return $Existing + $separator + $managed + $newline
}

$item = Get-RulesItem
if ($Validate) {
    if ($item) { $null = Merge-Rules ($utf8.GetString([IO.File]::ReadAllBytes($rules))) }
    return
}
if ($Check) {
    if (-not $item) { throw "缺少全局规则 $rules。" }
    $existing = $utf8.GetString([IO.File]::ReadAllBytes($rules))
    if (-not [string]::Equals($existing, (Merge-Rules $existing), [StringComparison]::Ordinal)) { throw "$rules 的托管规则需要同步。" }
    Write-Output "PASS  全局规则 $rules"
    return
}

[IO.Directory]::CreateDirectory($paths.Directory) | Out-Null
$lockPath = "$rules.agent-init.lock"
try {
    $lock = [IO.File]::Open($lockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
} catch {
    throw "无法创建同步锁 $lockPath，请检查运行中的任务和目录权限。"
}

$temporary = "$rules.agent-init.tmp.$([guid]::NewGuid().ToString('N'))"
try {
    $item = Get-RulesItem
    $existing = if ($item) { $utf8.GetString([IO.File]::ReadAllBytes($rules)) } else { '' }
    $updated = Merge-Rules $existing
    if ([string]::Equals($updated, $existing, [StringComparison]::Ordinal)) {
        Write-Output "UNCHANGED $rules"
        return
    }

    [IO.File]::WriteAllBytes($temporary, $utf8.GetBytes($updated))
    $current = Get-RulesItem
    if ($item) {
        if (-not $current -or -not [string]::Equals($utf8.GetString([IO.File]::ReadAllBytes($rules)), $existing, [StringComparison]::Ordinal)) {
            throw "$rules 在同步期间发生变化，保留当前内容。"
        }
        $backup = "$rules.agent-init.bak.$([guid]::NewGuid().ToString('N'))"
        [IO.File]::Replace($temporary, $rules, $backup)
        Write-Output "BACKUP $backup"
    } else {
        [IO.File]::Move($temporary, $rules)
    }
    Write-Output "UPDATED $rules"
} finally {
    [IO.File]::Delete($temporary)
    $lock.Dispose()
    [IO.File]::Delete($lockPath)
}
