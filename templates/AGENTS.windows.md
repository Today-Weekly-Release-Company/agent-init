## Windows Shell

仅适用于 Windows 原生环境。WSL 按 Linux 环境处理。

- Windows 终端命令使用 PowerShell 7.7.1 或更高的稳定版（`pwsh.exe`），采用原生语法、路径和环境变量（`$env:NAME`）。复杂操作前用 `$PSVersionTable.PSVersion` 和 `(Get-Process -Id $PID).Path` 核对当前 Shell。
- Git 直接调用原生 `git`。需要用 RTK 时先确认该 PowerShell 环境能找到它。
- Shell 版本不符时先切换到符合要求的 `pwsh.exe`。依赖缺失时说明原因，Windows 原生命令不自动回退到 Bash、Git Bash 或 WSL。
