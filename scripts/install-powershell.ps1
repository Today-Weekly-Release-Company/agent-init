$agentInitPowerShellVersion = '7.7.1'

function Test-AgentInitPowerShellVersion([string]$Version) {
    $parsed = $null
    return $Version -match '^[0-9]+\.[0-9]+\.[0-9]+$' -and
        [version]::TryParse($Version, [ref]$parsed) -and $parsed -ge [version]$agentInitPowerShellVersion
}

function Test-AgentInitPwsh([string]$Executable) {
    if (-not $Executable -or -not [IO.File]::Exists($Executable)) { return $false }
    try {
        $result = (& $Executable -NoLogo -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()' | Out-String).Trim()
        return $LASTEXITCODE -eq 0 -and (Test-AgentInitPowerShellVersion $result)
    } catch {
        return $false
    }
}

function Get-AgentInitPowerShellArchitecture {
    $nativeArchitecture = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    switch ($nativeArchitecture) {
        'AMD64' { 'x64' }
        'ARM64' { 'arm64' }
        default { throw "PowerShell $agentInitPowerShellVersion 官方 ZIP 不支持当前 Windows 架构：$nativeArchitecture" }
    }
}

function Install-AgentInitPowerShell([string]$Programs, [string]$Architecture) {
    # Published digests for the pinned Microsoft PowerShell release. Update all three together.
    $digests = @{
        x64 = '8f4c3878c8da9a5a599c23294fd585ab3c4269a4ec140cf18b7904cdca132a48'
        arm64 = 'b0717912547d5ec7c1cf02ab61543fe1034ac6d1e91a4bba96d317cab5b9fe42'
    }
    if (-not $digests.ContainsKey($Architecture)) { throw "不支持的 PowerShell 安装包架构：$Architecture" }
    $destination = Join-Path $Programs $agentInitPowerShellVersion
    $installed = Join-Path $destination 'pwsh.exe'
    if (Test-AgentInitPwsh $installed) { return $installed }
    if (Get-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue) {
        throw "已有 PowerShell 目录无法通过版本验证，请检查 $destination。"
    }

    $asset = "PowerShell-$agentInitPowerShellVersion-win-$Architecture.zip"
    $url = "https://github.com/PowerShell/PowerShell/releases/download/v$agentInitPowerShellVersion/$asset"
    $stage = Join-Path $Programs ".agent-init-pwsh-$([guid]::NewGuid().ToString('N'))"
    [IO.Directory]::CreateDirectory($stage) | Out-Null
    try {
        $zip = Join-Path $stage $asset
        $extracted = Join-Path $stage 'extracted'
        Write-Host "正在安装 PowerShell $agentInitPowerShellVersion（$Architecture）。"
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 -Uri $url -OutFile $zip
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $digests[$Architecture]) {
            throw "PowerShell 官方 ZIP 的 SHA-256 校验失败：$asset"
        }
        if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
            Unblock-File -LiteralPath $zip
        }
        Expand-Archive -LiteralPath $zip -DestinationPath $extracted
        if (-not (Test-AgentInitPwsh (Join-Path $extracted 'pwsh.exe'))) {
            throw "PowerShell 安装包无法启动所需版本：$asset"
        }
        try {
            [IO.Directory]::Move($extracted, $destination)
        } catch {
            # Another installer may have published the same release while we downloaded it.
            if (-not (Test-AgentInitPwsh $installed)) { throw }
        }
    } finally {
        [IO.Directory]::Delete($stage, $true)
    }
    return $installed
}

function Get-AgentInitPwshOnPath {
    Get-Command pwsh.exe -CommandType Application -All -ErrorAction SilentlyContinue | Select-Object -First 1
}

function Register-AgentInitPowerShellPath([string]$Executable) {
    $directory = Split-Path -Parent $Executable
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $remaining = $userPath -split ';' | Where-Object {
        $_ -and [Environment]::ExpandEnvironmentVariables($_.Trim('"')).TrimEnd('\', '/') -ne $directory.TrimEnd('\', '/')
    }
    $updated = (@($directory) + @($remaining)) -join ';'
    if ($userPath -cne $updated) {
        [Environment]::SetEnvironmentVariable('Path', $updated, 'User')
    }
    Write-Host "选用 $Executable。重开终端后检查 pwsh.exe；若较旧版本优先，请使用此完整路径。"
}

function Initialize-AgentInitPowerShell {
    $programs = Join-Path $env:LOCALAPPDATA 'Programs/PowerShell'
    $commands = Get-Command pwsh.exe -CommandType Application -All -ErrorAction SilentlyContinue
    $candidates = @(
        $commands | ForEach-Object { $_.Path }
        Join-Path $programs "$agentInitPowerShellVersion/pwsh.exe"
        foreach ($root in $env:ProgramW6432, $env:ProgramFiles) {
            if ($root) { Join-Path $root 'PowerShell/7/pwsh.exe' }
        }
    )
    $selected = $candidates | Select-Object -Unique | Where-Object { Test-AgentInitPwsh $_ } | Select-Object -First 1
    if (-not $selected) {
        $selected = Install-AgentInitPowerShell $programs (Get-AgentInitPowerShellArchitecture)
    }

    if (-not $commands -or @($commands)[0].Path -ne $selected) {
        Register-AgentInitPowerShellPath $selected
    }
    return $selected
}
