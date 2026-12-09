function Get-AgentInitPaths([string]$Target, [string]$UserHome = $HOME) {
    switch -CaseSensitive ($Target) {
        'codex' {
            $directory = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $UserHome '.codex' }
            $fileName = 'AGENTS.md'
        }
        'claude' {
            $directory = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $UserHome '.claude' }
            $fileName = 'CLAUDE.md'
        }
        'universal' {
            $directory = Join-Path $UserHome '.agents'
            $fileName = 'AGENTS.md'
        }
        default { throw '请选择 codex、claude 或 universal。' }
    }
    $absolute = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $directory -match '^(?:[A-Za-z]:[\\/]|[\\/]{2})'
    } else { $directory.StartsWith('/') }
    if (-not $absolute) { throw "全局配置目录必须是绝对路径：$directory" }

    [PSCustomObject]@{
        Directory = $directory
        Rules = Join-Path $directory $fileName
    }
}

function Get-AgentInitRuleTargets([string]$Target, [string]$UserHome = $HOME) {
    $selected = Get-AgentInitPaths $Target $UserHome
    if ($Target -ne 'universal') { return $Target }
    $codex = Get-AgentInitPaths codex $UserHome
    'codex'
    if ([IO.Path]::GetFullPath($selected.Rules) -ne [IO.Path]::GetFullPath($codex.Rules)) { 'universal' }
}
