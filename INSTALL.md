# agent-init 安装执行手册

在实际运行编程客户端的用户环境里执行安装。Windows 原生和 WSL 各自使用独立的用户配置和 PATH。直接运行入口时从菜单选择。由项目安装引导调用时传入已选目标。

## 安装或更新

已有克隆的 `origin` 若仍使用更名前的地址，在仓库根目录运行 `git remote set-url origin https://github.com/Today-Weekly-Release-Company/agent-init.git`。

首次安装使用 [README 的克隆和安装命令](README.md#安装)。更新已有克隆时，先检查当前分支、工作区和远端。没有本地改动且可以快进时运行 `git pull --ff-only origin main`，再重跑安装器。保留用户日常使用的克隆和本地提交。

- macOS、Linux、WSL 运行 `./install.sh`。
- Windows 原生运行 `.\install.ps1`，或从命令提示符运行 `install.cmd`。Windows PowerShell 5.1 可以启动安装入口，后续初始化会在 PowerShell 7.7.1 或更高的稳定版中完成。
- Windows 执行策略阻止脚本时，按组织策略处理。个人设备如需调整，先请用户确认允许的作用范围。 [Microsoft 执行策略说明](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_execution_policies)

已经选择目标时，在原入口传参。值可用 `codex`、`claude` 或 `universal`。

```sh
./install.sh --target codex
```

```powershell
.\install.ps1 -Target claude
install.cmd -Target universal
```

## Windows 原生 PowerShell

Windows 安装入口复用 PowerShell 7.7.1 或更高的稳定版。需要补齐时，按系统架构下载微软官方 7.7.1 ZIP，校验发布页中的 SHA-256 后安装到 `%LOCALAPPDATA%\Programs\PowerShell\7.7.1`。入口更新当前用户 PATH，并用选定的 `pwsh.exe` 继续初始化。下载失败、校验失败或系统策略阻止时，安装会报告原因。 [微软安装说明](https://learn.microsoft.com/powershell/scripting/install/install-powershell-on-windows) · [官方发布页](https://github.com/PowerShell/PowerShell/releases/tag/v7.7.1)

Windows 原生安装将 [PowerShell 使用规则](templates/AGENTS.windows.md) 写入所选目标的全局托管区块。重新启动终端和 Agent 后，确认实际执行环境解析到 PowerShell 7.7.1 或更高的稳定版。若已有旧版本排在 PATH 前面，使用安装输出中的完整 `pwsh.exe` 路径启动。WSL 使用 Linux 安装入口。

## 全局文件与生效方式

Windows 路径中的 `~` 代表当前用户的主目录。

| 目标 | 全局规则文件 | 导览兜底 CLI |
| --- | --- | --- |
| Codex | `$CODEX_HOME/AGENTS.md`，默认 `~/.codex/AGENTS.md` | `codex` |
| Claude Code | `$CLAUDE_CONFIG_DIR/CLAUDE.md`，默认 `~/.claude/CLAUDE.md` | `claude` |
| Universal | `~/.agents/AGENTS.md` 和 Codex 全局规则入口 | `codex` |

自定义客户端配置目录使用绝对路径。安装后重开 Codex 或 Claude Code 会话以加载规则。Codex 优先读取非空的 `AGENTS.override.md`。发现这类覆盖文件时，安装器会报告路径，保留用户对全局规则入口的选择。 [Codex 规则加载说明](https://learn.chatgpt.com/docs/agent-configuration/agents-md) · [Claude Code 配置目录](https://code.claude.com/docs/en/claude-directory)

Universal 使用普通的 `AGENTS.md` 承载约束，使用 `SKILL.md` 承载技能。把安装输出给出的全局规则路径接入所用客户端支持的全局规则入口。支持 `~/.agents/skills/` 的客户端可发现共享技能。 [AGENTS.md](https://agents.md/) · [Agent Skills](https://agentskills.io/specification) · [客户端目录约定](https://agentskills.io/client-implementation/adding-skills-support#where-to-scan)

## 增量更新和冲突

- 全局规则以 `<!-- agent-init:start -->` 和 `<!-- agent-init:end -->` 划定托管区块。个人规则写在区块之外。
- 第一次遇到完整的旧 Codex 托管区块时，原位迁移旧标记。已有文件发生变化时创建带唯一后缀的 `*.agent-init.bak.*` 备份，重复运行且内容相同时直接复用。原有 `*.ai-dev-kit.bak` 继续保留。
- 标记残缺、重复、配对混用或顺序错误时，保留原文件并报告冲突。规则入口是链接或不可处理的编码时，先请用户确认实际文件与编码。同步支持 UTF-8、UTF-8 BOM、LF 和 CRLF。
- 遇到遗留锁时，先确认相关安装进程已经退出。规则同步锁在规则文件旁，以 `.agent-init.lock` 结尾，审阅工具锁在用户目录下，沿用 `.codex-init-review-tools.lock`。

## 全局开发工具

### Agent CLI 和 RTK

从实际发起审阅的环境解析 CLI，现有兼容版本直接复用。缺少 Codex 或 Claude Code 时调用对应的原生官方安装器。CLI 通过可执行和版本检查后，由用户登录审阅引擎。 [Codex 安装](https://github.com/openai/codex#installing-and-running-codex-cli) · [Claude Code 安装](https://code.claude.com/docs/en/setup#install-claude-code)

完整初始化从官方渠道准备最新版 RTK，Unix 使用官方安装器，Windows 使用 winget。单独验证时检查本机现有的 RTK。Codex 和 Universal 使用 `rtk init --global --codex`，Claude Code 使用 `rtk init --global --auto-patch`。旧 RTK Hook 由官方初始化迁移，团队规则由托管区块管理。 [RTK 安装说明](https://github.com/rtk-ai/rtk/blob/develop/INSTALL.md) · [RTK 客户端集成](https://github.com/rtk-ai/rtk/blob/develop/docs/guide/getting-started/supported-agents.md)

### Plannotator

- 已有兼容的 CLI 直接复用。缺失时调用官方最小安装模式，Unix 为 `--minimal`，Windows 为 `-Minimal`。官方安装器分发和校验二进制，最小模式只交付 CLI。 [Plannotator 官方安装](https://github.com/backnotprop/plannotator#install)
- 安装与只读验证检查文档和固定 Diff 所需参数，同时使用当前选中的可执行文件查询绝对数据目录。发现同名冲突，按提示的路径检查原安装渠道。若是旧版套件留下的不兼容二进制，核实后移走该程序并重跑安装入口。
- 默认位置为 `~/.local/bin` 或 `%LOCALAPPDATA%\plannotator`。确认实际启动审阅的环境可以从 PATH 找到客户端 CLI、RTK 和 Plannotator。重新打开客户端后可以用下方的只读入口验证。
- 按 `plannotator data-dir` 的结果找到中文 Guide。安装只填充缺失文件，已有 Guide 可编辑。旧 Plannotator 技能和计划 Hook 由原所有者管理，检测到可能重复打开计划的配置时给出文件位置。 [个人配置](README.md#plannotator-个人配置)
- 打开团队工作流交付的固定 Diff，在 **Agents → Guided Review** 选择已登录的本机引擎生成导览。 [官方导览说明](https://docs.plannotator.ai/open-source/workflows/agent-reviews)

## 验证与交付

完整安装使用本次准备好的工具验证 Agent CLI、全局规则、RTK Hook、Plannotator 审阅参数和 Guide。安装完成后如果提示当前 PATH 尚未就绪，请核对工具路径及优先级，重开终端或客户端，在实际发起审阅的环境运行下面的只读验证。选择与安装一致的目标。

```sh
./scripts/verify.sh codex
```

```powershell
.\scripts\verify.ps1 claude
```

验证脚本可接收 `codex`、`claude` 或 `universal`。汇报实际选择、规则和备份路径、工具验证结果，以及用户还需处理的冲突或 Universal 规则接入。
