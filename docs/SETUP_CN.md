# 初始化与个人配置

将 [init.lua](../starter/init.lua) 放到新的 Neovim 配置目录即可启动，默认配置无需运行向导。需要自定义时，在**发行版仓库根目录**运行以下命令：

```sh
./bin/tillervim setup
./bin/tillervim sync
./bin/tillervim doctor
```

命令默认操作 `~/.config/nvim`，遵循 `XDG_CONFIG_HOME` 和 `NVIM_APPNAME`。在子命令前加 `--config /path/to/personal` 可指定其他目录。进入 Neovim 后直接用 `:TillerSync` 安装缺失依赖，用 `:checkhealth tillervim` 检查实际配置。

**setup** 只为非默认选择生成 Lua 文件，不执行或覆盖已有的个人 Lua。回车接受默认值，列表用逗号分隔，输入 `none` 清空。后续修改直接编辑对应文件。例如：

```sh
./bin/tillervim setup --theme tokyonight --explorer tree \
  --languages go,python --completion off \
  --ai codex,antigravity,kimi,opencode,antigravity-acp,kimi-acp,opencode-acp
```

**sync** 通过个人 `init.lua` 使用实际生效的 lazy.nvim 配置，安装缺少的插件和 Mason 包，检查所选解析器能否加载，以及 CodeDiff 原生库是否可用。系统前置或安装目标失败时返回非零，可以修复后重跑。禁用模块会取消其安装请求，已安装的软件留在机器上。插件升级与个人 lockfile 由 lazy.nvim 管理。

**doctor** 在不加载个人 Lua 的情况下检查宿主、SDK、可执行文件及 Codex 登录状态。缺少核心依赖时退出码为非零。用 `:AI info` 查看实际启用的入口和会话。

## 向导选项

| 字段 | 可用值和效果 |
| --- | --- |
| `theme` | `solarized-osaka`、`tokyonight`、`catppuccin`、`gruvbox`、`kanagawa`、`rose-pine`、`nightfox`、`everforest`、`onedark`、`nord`、`dracula`、`material`。只引入选中的主题。内置 `default` 无需下载。 |
| `explorer` | `oil` 允许像编辑文本一样批量重命名、移动文件；`tree` 使用 Snacks Explorer 展开目录。两者接管目录参数、`:edit 目录`、dashboard 的 Browse files、`-` 和 `;o`。Oil 的 `;o` 打开浮窗，tree 的 `;o` 打开侧栏。 |
| `languages` | `bash,c,dart,frontend,go,java,json,python,rust,tex,typescript,yaml` 的子集。每个模块一起提供相应的插件、语言服务、格式化、调试和运行器。Lua 属于基础编辑器；临时查看其他文件仍可按需获得语法解析器。 |
| `completion` | `local` 启用可选本地 Minuet 灰字，使用已有的 llama-server 和模型；`off` 跳过 Minuet。普通代码补全独立。 |

默认启用 Solarized Osaka、Oil、全部语言模块、本地灰字和 Codex 终端及 ACP 入口。只创建需要修改的文件，修改后重启，新增依赖再运行 `:TillerSync`。示例见[个人配置](../README_CN.md#个人配置)。

选中 Tokyo Night 后，个人插件 spec 可以返回 `{ { "folke/tokyonight.nvim", opts = { style = "moon" } } }`。Everforest 和 Nord 的上游选项使用 `vim.g`，可在对应 spec 的 `init` 里设置。

- `lua/config/languages.lua`：`return { "go", "python" }` 只导入两个语言模块。`return {}` 关闭可选模块，省略文件则全部启用。
- `lua/plugins/explorer.lua`：`return { import = "tillervim.extras.tree" }` 将 Oil 换成 Snacks 文件树。
- `lua/plugins/completion.lua`：`return { "milanglacier/minuet-ai.nvim", enabled = false }` 关闭灰字补全。
- `lua/plugins/colorscheme.lua`：用原生插件 spec 配置其他主题，并禁用 `craftzdog/solarized-osaka.nvim`。可由向导生成。

## AI 终端和聊天

向导和 `setup --ai` 只在 `lua/plugins/agent.lua` 不存在时生成它。下表中的选项仅用于初始化，之后直接修改该文件的 `opts.providers` 并重启 Neovim。菜单按终端、ACP、HTTP 分组，组内按列表顺序排列。`opts.providers = {}` 关闭所有入口，不配置时默认启用 Codex 终端和 ACP。

**旧版迁移：** 先备份个人配置，合并新版 starter 的两个启动文件，保留个人覆盖。运行时不再读取 `tillervim.json`。在新版发行版仓库运行 `./bin/tillervim --config /path/to/personal setup --defaults`，将旧选择转换成 Lua。遇到冲突时请手动合并；若已有 `agent.lua`，先合并旧 `ai` 入口并从 JSON 删除该字段。检查生成结果后，再移除个人目录里的旧 JSON、`bootstrap.lua`、`configure.lua`、`profile.lua` 和 `bin/tillervim`。

| 产品 | 原生 TUI 选项及命令 | CodeCompanion ACP 选项及命令 |
| --- | --- | --- |
| Codex | `codex` → `codex` | `codex-acp` → 独立的 `codex-acp`，ChatGPT 授权 |
| Claude Code | `claude` → `claude` | `claude-acp` → `claude-agent-acp`（CodeCompanion 的 `claude_code` adapter） |
| Antigravity | `antigravity` → `agy` | `antigravity-acp` → `agy acp`，需要支持 ACP 的 CLI 版本 |
| Kimi Code | `kimi` → `kimi` | `kimi-acp` → `kimi acp` |
| OpenCode | `opencode` → `opencode` | `opencode-acp` → `opencode acp` |
| [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/copilot-cli-reference/acp-server) | — | `copilot-acp` → `copilot --acp --stdio` |
| [Mistral Vibe](https://docs.mistral.ai/vibe/code/use-vibe-in-other-ides) | — | `vibe-acp` → `vibe-acp` |

在 `opts.providers` 中加入 `{ name = "claude", tui = true, acp = true }` 即可提供两个 Claude 入口。省略其中一项即可关闭对应入口。
TUI 使用已安装的 Claude CLI 及其登录和配置；ACP 需要独立的
[Claude Agent ACP bridge](https://github.com/agentclientprotocol/claude-agent-acp)
（`npm install -g @agentclientprotocol/claude-agent-acp`），复用其找到的 Claude 登录或服务商凭据。
需要登录时运行 `claude auth login`。TillerVim 不要求这两个入口配置 HTTP API key；
导出的 `ANTHROPIC_API_KEY` 可能改变 Claude 的计费方式，AI 诊断会提示其存在。

Claude 冷启动时，`ar` 使用 `--resume`，`aR` 使用 `--continue`，`am` 选择模型别名。
已有运行会话时只聚焦，不向草稿或审批输入命令；更换模型可在 CLI 内使用 `/model`。
`ai` 通过 Ctrl+G 和内置 `$EDITOR` 编辑实际草稿，`at`/`aT` 阅读 Claude JSONL 历史。
本地 `plugin_dirs` 通过本次进程的 `--plugin-dir` 参数传入。Claude 直接使用共享内嵌终端，
无需 tmux 或 claudecode.nvim，也不启动 IDE 监听器。自动审阅轮次使用 Claude ACP；
原生 Claude TUI 暂无注入式审阅 hook 或 IDE 修改提案接受／拒绝功能。

如需独立 HTTP 聊天和 `<Space>ae` 行内编辑，在个人 `lua/plugins/` 的 `agent-workbench.nvim` `opts.providers` 中显式声明 `api` 项（`api_key` 支持 `"$VAR"`、字面量字符串或 `function() -> string|nil`）。

`<Space>an` 新建并选择入口，`<Space>al` 切换，`<Space>ac` 收起或显示。每种 TUI 拥有独立 PTY，收起后进程继续运行。新 TUI 使用上游默认权限和账号，文件或选区作为草稿粘贴；Antigravity 默认通过会话级 `--settings '{"altScreenMode":"always","pickerGrouping":"grouped"}'` 启用全屏渲染与按工作区分组的 `/resume`，且冷启动按 `<Space>ar` 进入 Antigravity 时会自动打开 `/resume` 历史列表。tmux 是可选增强，发行版默认直接运行 Codex 和 Antigravity；需要帧合成时显式设置相应的 `native.<kind>.wrap_tmux = true`，缺少 tmux 时仍直接运行。Kimi 同样支持启动时选会话，这些 TUI 均支持继续最近会话。原生 Codex 另有提示词编辑器、逐轮快照和历史读取；其他 Agent 的集成式聊天审阅使用 ACP 入口。协议及启动命令见 [Antigravity](https://antigravity.google/docs/cli/acp)、[Kimi Code](https://moonshotai.github.io/kimi-code/en/reference/kimi-acp.html)、[OpenCode](https://opencode.ai/docs/cli/acp/)。

## 依赖、授权与降级

| 谁负责 | 处理方式 |
| --- | --- |
| 用户准备宿主 | 安装 Neovim ≥ 0.12.5、Git、C 编译器。默认搜索需要 ripgrep，构建解析器需要 tree-sitter CLI ≥ 0.26.1。在 macOS 上，setup 可通过已有 Homebrew 安装缺少的这两个核心工具；无人值守时显式加 `--install-core`。fd、Nerd Font、tmux 属于增强项。 |
| 发行版配齐编辑器依赖 | 先选模块，再由 lazy.nvim、Mason 和 Treesitter 准备插件、编辑器工具与解析器。首次下载需要网络；Mason 失败看 `:MasonLog`。 |
| 用户或项目提供 SDK | 根据项目使用已有的 Node/npm、Python、Go、Rust、Flutter、TeX 或 JDK。Java 项目可继续用 17。当前 jdtls 需要另一个 JDK 25+ 运行，优先检查 JAVA_HOME、SDKMAN 和 PATH。只有 17 时保留编辑与语法高亮，语言服务和 Java 调试等待兼容 JDK；准备好后在已保存的 Java 缓冲区执行 `:edit`。 |
| 用户授权 | Agent CLI 已安装时复用它的账号。启用 Codex 时可用 `setup --login` 调起官方登录。Kimi 可执行 `kimi login`，OpenCode 可执行 `opencode auth login`，Antigravity 在 `agy` 里登录。GitHub 用 `gh auth login`。HTTP key 通过个人配置显式声明（`"$VAR"`、字面量或自定义函数读取凭据管理器）。JSON 和诊断均不输出密钥值。 |

检查终端或 GUI 启动的 Neovim 能读到哪些变量，见[环境变量说明](DIAGNOSTICS.md#environment-variables)。检查模型和工具的实际状态，请在对应的 Neovim 进程中执行 `:checkhealth tillervim`。

## 修改选择与排错

- **修改已有选择。** 直接编辑对应 Lua 文件。例如为 Kimi 增加 ACP 时，在 `agent.lua` 中改成 `{ name = "kimi", tui = true, acp = true }`。
- **同步中断。** 先运行 doctor 检查核心工具，再重跑 sync。Mason 安装失败看 `:MasonLog`，解析器加载失败按提示执行 `:TSInstall! 解析器名`。若保存选择后取消了 Codex 授权，可单独重跑 `setup --login`。
