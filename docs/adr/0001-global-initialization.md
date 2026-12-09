# 以开放格式交付全局规则和技能

agent-init 维护当前用户的全局开发环境，业务仓库内的规则和研发工作流由项目工具独立交付。Codex 和 Claude Code 使用各自的全局规则入口，Universal 使用共享的 AGENTS.md 和 Agent Skills，客户端按自己的发现能力接入。团队规则增量写入托管区块，Universal 同时准备 Codex 的 CLI 和全局入口作为导览兜底。RTK 集成由官方初始化管理，Plannotator 通过官方最小模式安装，并使用实际可执行文件的数据目录补齐中文 Guide。
