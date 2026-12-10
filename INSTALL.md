# agent-init 安装执行手册

本文档供 Codex 或其他具备终端能力的 AI Agent 执行。根据用户当前环境安装或增量更新套件，并保留已有配置。

支持 macOS、Linux、Windows 原生 PowerShell 和 WSL。先判断 Codex 的实际运行环境：Windows 原生使用 `.ps1`；WSL 使用 `.sh`。两者默认的 Codex 主目录分别是 `%USERPROFILE%\.codex` 和 WSL 用户目录下的 `~/.codex`，应配置与目标 Codex 会话相同的环境。

## 目标状态

完成后应满足：

1. 全局 Codex `AGENTS.md` 包含本仓库维护的规则区块；
2. Rust Token Killer 可执行，`rtk gain` 返回正常；
3. 用户已有的 `AGENTS.md`、MCP 和 Shell 配置保持有效。

## 执行原则

- 先检查，再安装；已经可用的工具直接复用。
- 使用工具官方安装命令和配置入口，优先沿用当前环境的版本管理器。
- 全局文件只修改明确声明的托管区块。
- 涉及覆盖冲突、移除同名工具、修改 Shell 启动文件或授权时，先向用户说明具体影响并取得确认。
- 每一步完成后立即验证，失败时保留错误信息并停止相关后续步骤。

## 更新已有安装

已有克隆的 `origin` 若仍使用更名前的地址，在仓库根目录运行 `git remote set-url origin https://github.com/Today-Weekly-Release-Company/agent-init.git`。

先获取本仓库最新版本，再根据新版手册检查本地状态。复用已可用的工具和现有配置，补齐适用于当前环境的新组件。完整安装或单独运行审阅工具入口时，按稳定版策略检查 Codex CLI。RTK 的版本升级单独处理。

已有克隆位于干净的 `main`、没有独立的本地提交，且 `origin` 指向本仓库时，在仓库根目录执行以下命令，适用于 macOS 和 Windows。

```bash
git pull --ff-only origin main
```

其他情况或无法快进时，按 [准备仓库](#1-准备仓库) 使用新的临时克隆。更新后重新阅读 `INSTALL.md`，执行本次需要的步骤。

如果只更新全局规则，运行对应平台的 [规则同步](#3-同步全局-agentsmd) 和 [验证](#5-验证) 脚本。同步脚本只应用本仓库的托管区块，输出 `UPDATED` 或 `UNCHANGED`。同步有变化时，新建 Codex 会话以加载更新后的规则。 [Codex 规则加载说明](https://developers.openai.com/codex/guides/agents-md)

## 1. 准备仓库

首次安装时可使用现有的官方克隆。更新已有安装时，按上一节获取最新版本。需要临时克隆时，先创建临时目录，再执行以下命令。

```bash
git clone --depth 1 https://github.com/Today-Weekly-Release-Company/agent-init.git
cd agent-init
```

安装或更新完成后清理本次创建的临时克隆目录。用户主动选择的长期目录予以保留。

## 2. 检查当前环境

收集以下信息并据此决定安装路径：

macOS、Linux、WSL：

```bash
uname -s
uname -m
printf '%s\n' "$SHELL"
command -v rtk && rtk --version
command -v rtk && rtk gain
```

Windows 原生 PowerShell：

```powershell
$PSVersionTable.PSVersion
Get-Command rtk -ErrorAction SilentlyContinue
rtk gain
```

单个命令缺失时记录结果并继续检查其余项目；检查 Windows 当前的 PowerShell 执行策略和可用的 `winget`。

同时检查：

- Codex 主目录中的 `AGENTS.md`、`AGENTS.override.md` 和 `config.toml`；
- `CODEX_HOME` 环境变量；
- 当前 Shell 的 PATH 配置。发现同一工具有多份安装时，记录当前实际使用的安装路径和版本。
- `codex --version`、`plannotator --version` 和 `plannotator data-dir`。已安装 Plannotator 时核对文档与 Diff 审阅参数。

向用户简短说明即将新增或更新的内容，再进入写操作。

## 3. 同步全局 AGENTS.md

执行仓库提供的原子脚本：

```bash
./scripts/sync-agents.sh
```

Windows 原生 PowerShell：

```powershell
.\scripts\sync-agents.ps1
```

为兼容已有安装，脚本沿用以下托管标记：

```text
<!-- AI_DEV_KIT_START -->
<!-- AI_DEV_KIT_END -->
```

脚本会保留标记外内容，并在发生变更前生成 `AGENTS.md.ai-dev-kit.bak`。遇到单边缺失、重复或顺序错误的标记时，先检查文件并征求用户处理意见。若存在非空的 `AGENTS.override.md`，Codex 将优先读取它；需先和用户确定全局规则的生效方式。

## 4. 安装 RTK

先运行 `rtk gain` 判断现有 `rtk` 是否为 Rust Token Killer。

- `rtk gain` 成功：保留当前安装；
- 找不到 `rtk`：使用官方安装器；
- `rtk` 存在且 `rtk gain` 失败：说明存在同名工具冲突，取得用户确认后再处理。

macOS/Linux 官方安装命令：

```bash
curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh | sh
```

Windows 原生 PowerShell 使用官方 winget 包：

```powershell
winget install --id rtk-ai.rtk --exact
```

安装后如当前终端尚未识别 `rtk`，重新打开 PowerShell 再继续。WSL 沿用 Linux 安装命令。

确认 `rtk` 所在目录已经进入 PATH。可用 `rtk init --global --codex --show` 查看全局集成状态。已有可用的集成直接复用，需要新增或修复集成时运行以下命令。

```bash
rtk init --global --codex
```

运行 `rtk --version` 和 `rtk gain`，确认当前工具可用并记录版本。

PATH 缺失时，根据当前 Shell 配置方式选择修复方法，展示变更并取得用户确认。Windows 优先由 winget 管理 PATH。

### 机器级审阅工具

全局规则和 RTK 同步后，运行当前平台的审阅工具入口。完整安装脚本也会执行这一段。

```sh
sh ./scripts/sync-review-tools.sh
```

```powershell
.\scripts\sync-review-tools.ps1
```

- **Codex CLI。** 从 OpenAI 官方渠道核对稳定版。已有版本满足要求时直接复用。缺失时安装官方独立版。旧版优先执行 `codex update`，较早版本沿已识别的原安装方式更新。来源不明确时报告路径及所需版本。Windows 原生环境的官方独立版默认将命令放在 `%LOCALAPPDATA%\Programs\OpenAI\Codex\bin`，设置 `CODEX_INSTALL_DIR` 时使用指定目录。 [官方 Windows 安装脚本](https://releases.openai.com/codex/install.ps1)
- **Plannotator。** 首次安装从 GitHub 获取官方最新稳定版，校验对应平台资产的 SHA-256，并验证版本及 `annotate --gate --json --result-file`、`review --patch-file --gate --json` 能力。重跑时，只会升级位于原安装目录且 SHA-256 与 `.plannotator.codex-init` 安装回执一致的程序。同版或更新版直接复用，下载、校验或候选程序验证失败时保留当前可用版本并报告原因。Homebrew、手动安装以及缺少有效回执的旧安装继续按各自的渠道管理。
- 新装后确保本机 Codex 的 `PATH` 能找到 CLI。macOS、Linux 和 WSL 的默认位置是 `~/.local/bin`，Windows 默认是 `%LOCALAPPDATA%\plannotator`。Windows 安装时将该目录补入用户 PATH。
- **个人配置。**
  - 中文 Guided Review 指令保存在 `plannotator data-dir` 返回的目录下，文件名为 `guide-instructions.md`。Windows 原生环境的默认路径为 `%USERPROFILE%\.plannotator\guide-instructions.md`，实际位置以命令输出为准。仅在文件缺失时写入。 [官方数据目录说明](https://docs.plannotator.ai/open-source/reference/configuration#where-settings-live)
  - 共享技能目录在 Windows 原生环境为 `%USERPROFILE%\.agents\skills\`，在 macOS、Linux 和 WSL 为 `~/.agents/skills/`。缺失的 `plannotator`、`plannotator-annotate`、`plannotator-last`、`plannotator-review` 继续从官方 `v0.29.3` 技能模板补齐，这组模板独立于 CLI 的升级。 [官方技能模板](https://github.com/backnotprop/plannotator/tree/v0.29.3/apps/skills/core)
  - 保留同名个人技能、导览、Hook 和 MCP 配置。发现旧 Plannotator 配置时报告位置，由用户决定如何处理。
- **复验。** 重新打开发起审阅的 Codex 或终端，核对 `plannotator --version`、`plannotator data-dir` 和 `codex --version`。使用「问 Agent」时运行 `codex login` 完成首次登录。初始化异常中断后若有遗留锁，先确认相关安装进程已退出，再清理空锁目录并重跑。Windows 原生环境的锁目录为 `%USERPROFILE%\.codex-init-review-tools.lock`，macOS、Linux 和 WSL 为 `~/.codex-init-review-tools.lock`。

每个项目的 Spec、Design 和最终代码审阅由 ai-dev-kit 项目同步接入。 [ai-dev-kit](https://github.com/Today-Weekly-Release-Company/ai-dev-kit) · [Codex CLI 官方说明](https://learn.chatgpt.com/docs/codex/cli#install-codex) · [Plannotator 官方最新稳定版](https://github.com/backnotprop/plannotator/releases/latest)

## 5. 验证

执行只读验证脚本：

```bash
./scripts/verify.sh
```

Windows 原生 PowerShell：

```powershell
.\scripts\verify.ps1
```

如果 Windows 执行策略阻止仓库中的 `.ps1` 文件运行，先检查组织策略。个人设备可在用户确认后参考 [Microsoft 执行策略说明](https://learn.microsoft.com/powershell/module/microsoft.powershell.security/set-executionpolicy)选择合适的作用范围；保持限制时，由 AI 按本节逐项执行只读验证命令。

所有项目均显示 `PASS` 后，提醒用户重启 Codex 或新建会话。完整安装同时核对机器级审阅工具的输出。

## 6. 结果报告

向用户报告：

- RTK 的实际版本；
- Codex CLI 和 Plannotator 的实际版本、已有设置的复用及补齐结果；
- 已复用、新增或更新的组件和配置，以及实际验证结果；
- 全局 `AGENTS.md` 的位置和备份位置（有备份时）；
- 发生过的冲突、用户确认和保留事项；
- 需要用户执行的最后动作，例如重启 Codex。

## 无人值守路径

仓库根目录提供 `install.sh`（macOS/Linux/WSL）和 `install.ps1`（Windows 原生）。两者只覆盖标准环境；发现版本、PATH 或同名工具冲突时，回到本文档的 AI 执行流程。
