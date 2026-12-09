param([string]$Target = 'codex')

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'target.ps1')
. (Join-Path $PSScriptRoot 'host-tools.ps1')
foreach ($entry in (Get-AgentInitRuleTargets $Target)) {
    & (Join-Path $PSScriptRoot 'sync-agents.ps1') $entry -Check
}
if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
    . (Join-Path $PSScriptRoot 'install-powershell.ps1')
    $pwsh = Get-AgentInitPwshOnPath
    if (-not $pwsh -or -not (Test-AgentInitPwsh $pwsh.Path)) {
        throw "当前 PATH 需要 PowerShell $agentInitPowerShellVersion 或更高的稳定版。请核对已安装版本和 PATH 顺序。"
    }
    Write-Output "PASS  PowerShell $($pwsh.Path)"
}
Confirm-AgentInitCli (Get-AgentInitCli $Target)
Confirm-AgentInitRtk
Invoke-AgentInitRtk $Target -Check
& (Join-Path $PSScriptRoot 'sync-review-tools.ps1') -Target $Target -Check
