# agent-init

agent-init 为当前用户准备 Agent CLI、全局开发规则、RTK、Plannotator 和中文导览。运行安装器后选择 Codex、Claude Code 或 Universal。

## 安装

macOS、Linux 和 WSL

```sh
git clone https://github.com/Today-Weekly-Release-Company/agent-init.git
cd agent-init
./install.sh
```

Windows 原生 PowerShell 或命令提示符

```powershell
git clone https://github.com/Today-Weekly-Release-Company/agent-init.git
cd agent-init
.\install.ps1
```

命令提示符中运行 `install.cmd`。入口会准备 PowerShell 7.7.1 或更高的稳定版，再使用 `pwsh.exe` 完成初始化。遇到执行策略或依赖问题，请查看 [安装手册](INSTALL.md)。已有克隆可按手册更新后重跑。

| 安装目标 | 全局开发规则 | 导览兜底 CLI |
| --- | --- | --- |
| Codex | `~/.codex/AGENTS.md` | `codex` |
| Claude Code | `~/.claude/CLAUDE.md` | `claude` |
| Universal | `~/.agents/AGENTS.md` 和 Codex 全局规则 | `codex` |

表中使用默认路径。客户端配置目录的覆盖方式见 [安装手册](INSTALL.md#全局文件与生效方式)。

Universal 沿用 [AGENTS.md 格式](https://agents.md/) 和 [Agent Skills 共享目录约定](https://agentskills.io/client-implementation/adding-skills-support#where-to-scan)。技能发现取决于客户端扫描的目录，开发规则通过客户端支持的全局规则入口导入。

## 更新与配置保护

再次运行安装器可更新同一目标。团队规则写入托管区块，变化时留存备份。RTK 的 Hook 由官方初始化管理。Plannotator 使用官方最小安装，导览指令仅在目标文件缺失时填充。

## Plannotator 个人配置

### 修改 Guided Review 的默认指令

Guided Review 会把代码差异整理成分段导览。可以手动编辑 Plannotator 数据目录下的 `guide-instructions.md`，调整导览语言、篇幅和需要重点讲解的内容。agent-init 在这个文件缺失时提供[中文默认模板](templates/plannotator/guide-instructions.md)，日常调整直接改本机的文件。 [官方导览说明](https://docs.plannotator.ai/open-source/workflows/agent-reviews#choose-a-review-job) · [官方指令读取规则](https://github.com/backnotprop/plannotator/blob/v0.29.3/packages/shared/guide-instructions-store.ts#L13-L30)

**Windows 原生 PowerShell**

```powershell
$guidePath = Join-Path (plannotator data-dir) 'guide-instructions.md'
notepad.exe $guidePath
```

**macOS、Linux 和 WSL**

```sh
printf '%s\n' "$(plannotator data-dir)/guide-instructions.md"
```

用常用的文本编辑器打开上面打印的路径。将文件保存为 UTF-8，再用团队 Skill 打开当前版本的固定 Diff。在 **Agents → Guided Review** 选择已登录的本机引擎，生成该版的代码导览。

可以从这样的指令开始：

```markdown
- 用简体中文写导览，代码标识符和文件路径保留原样。
- 开头用三句话说明改动原因、用户可见的影响和已做的验证。
- 涉及权限或数据迁移时，单列影响范围和需要人工核对的事项。
```

### 其他个人设置

- **差异显示**可在审阅页的 Settings 中调整，比如并排或统一显示、字体大小和换行。想持久配置运行选项时，编辑 `plannotator data-dir` 下的 `config.json`。 [官方配置说明和 JSON 示例](https://docs.plannotator.ai/open-source/reference/configuration)
- **反馈措辞**可以用 `config.json` 的 `prompts` 自定义。它影响批准或请求修改后发回给 Agent 的文字。 [官方反馈模板与变量示例](https://docs.plannotator.ai/open-source/reference/custom-feedback)

## Playwright 浏览器自动化

Playwright 技能仅在需要浏览器自动化时按需安装和使用，例如测试前端页面。需要让 Agent 复用当前 Chrome 登录态时，按下面的步骤接入。

1. 用 Node.js 20 或更新版本安装 CLI，并确认能运行。

   ```sh
   npm install -g @playwright/cli@latest
   playwright-cli --version
   ```

2. 按实际使用的客户端安装 [团队 Playwright 技能](.agents/skills/playwright-cli)。这一步需要 Node.js 22.20.0 或更新版本。Windows 原生 PowerShell 可使用 `npm.cmd`、`npx.cmd` 和 `playwright-cli.cmd`。

   **Codex**，安装到 `~/.agents/skills/`。

   ```sh
   npx --yes skills@1.7.6 add https://github.com/Today-Weekly-Release-Company/agent-init/tree/main/.agents/skills/playwright-cli --skill playwright-cli -a codex -g -y
   ```

   **Claude Code**，复制到 `~/.claude/skills/`。

   ```sh
   npx --yes skills@1.7.6 add https://github.com/Today-Weekly-Release-Company/agent-init/tree/main/.agents/skills/playwright-cli --skill playwright-cli -a claude-code --copy -g -y
   ```

   **Universal**。所用客户端支持读取 `~/.agents/skills/` 时，可安装到这个共享目录。其他客户端请按对应文档选择 `-a` 的目标，例如 Cursor 使用 `-a cursor`。 [Skills CLI 支持的客户端](https://github.com/vercel-labs/skills/blob/main/docs/agents.md)

   ```sh
   npx --yes skills@1.7.6 add https://github.com/Today-Weekly-Release-Company/agent-init/tree/main/.agents/skills/playwright-cli --skill playwright-cli -a universal -g -y
   ```

   也可用 `playwright-cli install --skills=agents --global` 安装官方技能。团队技能默认通过扩展连接现有 Chrome，浏览器产物放在项目的 `.playwright-cli/`。 [官方 CLI 与技能说明](https://github.com/microsoft/playwright-cli#installing-skills)

3. 在日常使用的 Chrome 配置中安装 [Playwright Extension](https://chromewebstore.google.com/detail/playwright-extension/mmlmfjhmonkocbjadbfplnigmagldckm)，保持该窗口打开，重新启动 Agent。
4. 首次连接时，在浏览器中确认允许连接。然后点击 Chrome 工具栏的 Playwright 扩展图标，从扩展页面复制你当前 Chrome 配置生成的 `PLAYWRIGHT_MCP_EXTENSION_TOKEN` 值。 [官方扩展认证说明](https://github.com/microsoft/playwright/blob/main/packages/extension/README.md#using-your-unique-authentication-token)

   ```sh
   playwright-cli attach --extension=chrome
   playwright-cli goto https://example.com
   ```

### 保存扩展 token

token 随个人 Chrome 配置生成。请保存在自己的电脑上，仓库、项目配置和聊天中只使用占位符。

**Windows 原生 PowerShell 7**

使用当前 Windows 账号的用户环境变量（`User` 作用域，在 `HKCU:\Environment`）。下面的命令会遮盖输入，同时让当前 PowerShell 立即可用。完整退出并重开 Agent，使新进程继承用户变量。 [微软环境变量说明](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_environment_variables#use-the-systemenvironment-methods)

```powershell
$playwrightToken = Read-Host '粘贴当前 Chrome 配置的 Playwright token' -MaskInput
if ($playwrightToken) {
    [Environment]::SetEnvironmentVariable('PLAYWRIGHT_MCP_EXTENSION_TOKEN', $playwrightToken, 'User')
    $env:PLAYWRIGHT_MCP_EXTENSION_TOKEN = $playwrightToken
}
Remove-Variable playwrightToken
```

在 Agent 实际执行命令的 PowerShell 中检查是否已加载，命令只打印状态。

```powershell
if ($env:PLAYWRIGHT_MCP_EXTENSION_TOKEN) { 'token 已加载' } else { 'token 未加载' }
```

**macOS**

- **zsh** 是 macOS 终端的默认 Shell。在 `~/.zshenv` 中写入下面的 `export`。 [Apple 终端指南](https://support.apple.com/en-us/guide/terminal/trml113/mac)
- **Bash** 在 `~/.bash_profile`（登录 Shell）或 `~/.bashrc`（交互式非登录 Shell）中写入同一条 `export`。 [Bash 启动文件](https://www.gnu.org/software/bash/manual/bash.html#Bash-Startup-Files)

```sh
export PLAYWRIGHT_MCP_EXTENSION_TOKEN='替换为你的 token'
```

**fish** 在 `~/.config/fish/config.fish` 中写入以下命令。 [fish 配置文件](https://fishshell.com/docs/current/language.html#configuration-files)

```fish
set -gx PLAYWRIGHT_MCP_EXTENSION_TOKEN '替换为你的 token'
```

重开 Agent 后，在它实际执行命令的环境中检查变量。尤其是从 Dock 或 Finder 启动桌面 Agent 时，以这里的检查结果为准。该命令只输出加载状态。 [Apple Shell 环境说明](https://developer.apple.com/library/archive/documentation/OpenSource/Conceptual/ShellScripting/CommandLInePrimer/CommandLine.html)

```sh
sh -c 'test -n "$PLAYWRIGHT_MCP_EXTENSION_TOKEN" && echo "token 已加载" || echo "token 未加载"'
```

如果变量未加载，可以从已配置的终端启动 Agent CLI，或者在 Chrome 扩展中手动确认连接。

从 Agent 再执行一次扩展连接，并确认可以打开测试页面，即可验证它能使用现有 Chrome 配置。

## 项目开发

全局初始化和业务仓库内的研发技能是独立流程。业务仓库如需项目级工作流，可单独使用 [ai-dev-kit](https://github.com/Today-Weekly-Release-Company/ai-dev-kit)。本仓库贡献者请阅读 [开发约定](AGENTS.md)。
