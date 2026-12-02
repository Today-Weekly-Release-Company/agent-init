# codex-init

codex-init 用于初始化和更新 Codex 开发环境，统一配置团队开发工具与全局 `AGENTS.md` 规则。

## 安装或更新

把这段话发给 Codex。

```text
请按这个仓库的 INSTALL.md 安装或增量更新 codex-init。
https://github.com/Today-Weekly-Release-Company/codex-init
```

已有安装可直接复用。详见 [增量更新步骤](INSTALL.md#更新已有安装)。

## 可选：无人值守安装

macOS、Linux、WSL 可运行：

```bash
git clone https://github.com/Today-Weekly-Release-Company/codex-init.git
cd codex-init
./install.sh
```

Windows 原生 PowerShell 使用对应入口：

```powershell
git clone https://github.com/Today-Weekly-Release-Company/codex-init.git
Set-Location codex-init
.\install.ps1
```

PowerShell 脚本受系统执行策略管理；遇到限制时按 [INSTALL.md](INSTALL.md) 处理。Windows 原生与 WSL 各自拥有独立的 Codex 主目录，安装时以 Codex 实际运行环境为准。

遇到依赖缺失或配置冲突时，使用上面的文本指令交给 Codex 处理。

## 安装内容

- 同步全局 Codex `AGENTS.md` 托管规则；
- 安装并配置 Rust Token Killer（RTK）；
- 安装 Plannotator 官方稳定版、更新受管安装或复用其他渠道的 CLI，同时准备「问 Agent」所需的 Codex CLI 和机器级审阅设置。
- 验证命令与全局配置状态。

## Plannotator 个人配置

### 修改 Guided Review 的默认指令

Guided Review 会把代码差异整理成分段导览。可以手动编辑 Plannotator 数据目录下的 `guide-instructions.md`，调整导览语言、篇幅和需要重点讲解的内容。codex-init 在这个文件缺失时提供[中文默认模板](templates/plannotator/guide-instructions.md)，日常调整直接改本机的文件。 [官方导览说明](https://docs.plannotator.ai/open-source/workflows/agent-reviews#choose-a-review-job) · [官方指令读取规则](https://github.com/backnotprop/plannotator/blob/v0.29.3/packages/shared/guide-instructions-store.ts#L13-L30)

**Windows 原生 PowerShell**

```powershell
$guidePath = Join-Path (plannotator data-dir) 'guide-instructions.md'
notepad.exe $guidePath
```

**macOS、Linux 和 WSL**

```sh
printf '%s\n' "$(plannotator data-dir)/guide-instructions.md"
```

用常用的文本编辑器打开上面打印的路径。将文件保存为 UTF-8，再重新打开代码审阅页，在 **Agents** 中生成一次新的 **Guided Review** 检查效果。

可以从这样的指令开始：

```markdown
- 用简体中文写导览，代码标识符和文件路径保留原样。
- 开头用三句话说明改动原因、用户可见的影响和已做的验证。
- 涉及权限或数据迁移时，单列影响范围和需要人工核对的事项。
```

### 其他个人设置

- **差异显示**可在审阅页的 Settings 中调整，比如并排或统一显示、字体大小和换行。想持久配置运行选项时，编辑 `plannotator data-dir` 下的 `config.json`。 [官方配置说明和 JSON 示例](https://docs.plannotator.ai/open-source/reference/configuration)
- **反馈措辞**可以用 `config.json` 的 `prompts` 自定义。它影响批准或请求修改后发回给 Agent 的文字。 [官方反馈模板与变量示例](https://docs.plannotator.ai/open-source/reference/custom-feedback)

## 仓库结构

```text
.
├── README.md
├── INSTALL.md
├── install.sh
├── install.ps1
├── templates/
│   └── AGENTS.md
├── scripts/
│   ├── sync-agents.sh
│   ├── sync-agents.ps1
│   ├── verify.sh
│   └── verify.ps1
├── tests/
│   ├── scripts_test.sh
│   └── scripts_test.ps1
└── .agents/
    └── skills/
        └── playwright-cli/
```

仓库级共享技能仅保留 `.agents/skills/playwright-cli/`，在 Codex 中打开本仓库后即可使用。
