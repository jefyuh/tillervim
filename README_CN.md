# TillerVim

**以 Agent 为核心的 Neovim 配置。你掌舵，Agent 行动。**

[English](README.md) · [使用手册](docs/MANUAL_CN.md) · [问题排查](docs/DIAGNOSTICS.md)

TillerVim 把编辑、原生 Agent、聊天与 Git Review 放进同一个 Neovim 工作环境。
发行版提供默认组合；个人配置独立维护，使用普通 Lua 和 lazy.nvim spec。

## 包含什么

- **原生 Codex**：内嵌终端、恢复会话、选择模型、发送文件与选区、提示词编辑器，以及可选 tmux 渲染。
- **可选聊天入口**：CodeCompanion 的 Codex ACP、OpenAI HTTP。新聊天时明确选择入口；
  每个标签页显示一个 AI 面板，隐藏会话继续存活。
- **Review rounds**：不可变 Git 快照、CodeDiff 基线比较，以及交回所属会话的反馈草稿。
- **编辑能力**：Oil、Snacks、Treesitter、LSP、补全、格式化、调试和分语言运行器。
- **可选本地灰字**：Minuet 与内置 llama-service。只有附着 UI 且打开合适文件时才启动模型，headless 不加载模型。

原生终端支持 Codex、Claude Code、Antigravity、Kimi Code 和 OpenCode。每种终端和 ACP 聊天都能独立选择。主题、Snacks 文件树、语言包、依赖与授权流程见[初始化与个人配置](docs/SETUP_CN.md)。

## 依赖

准备 Neovim **0.12.5+**、Git 和 ripgrep。同步 Treesitter 解析器需要 C 编译器和 tree-sitter CLI **0.26.1+**。Nerd Font 用于显示图标。选择语言模块后，再按项目准备 SDK。

终端、ACP 和 HTTP 入口统一在 `lua/plugins/agent.lua` 的 `opts.providers` 中配置。Codex 使用 `codex` 和 `codex-acp`，Claude Code 使用 `claude` 和 `claude-agent-acp`。旧配置迁移、其他入口的命令与授权方式见[初始化手册](docs/SETUP_CN.md)。

## 安装

先备份已有配置，再把仓库内的 starter 复制到新的配置目录：

```sh
tillervim_source="$(mktemp -d)"
git clone --depth 1 https://github.com/jefyuh/tillervim.git "$tillervim_source"
mkdir -p ~/.config/nvim
cp -R "$tillervim_source/starter/." ~/.config/nvim/
nvim
```

只需 `init.lua` 即可启动。需要自定义时，可以在第一次启动前运行 `"$tillervim_source/bin/tillervim" setup`，或按需添加 Lua 覆盖。进入 Neovim 后用 `:TillerSync` 安装缺失的依赖，用 `:checkhealth tillervim` 诊断。

首次启动时，入口文件将 TillerVim 克隆到 lazy.nvim 管理的目录，再由 TillerVim 安装 lazy.nvim 并加载依赖。个人配置与 `lazy-lock.json` 提交到你自己的仓库；
通过 `:Lazy` 查看和更新依赖。更新发行版不会改写个人文件。

[入口文件](starter/init.lua) 将 Leader 和 localleader 分别设为空格和逗号。
[共享引导模块](lua/tillervim/bootstrap/init.lua) 配置 lazy.nvim，先加载发行版，再导入 `lua/plugins/` 中的个人配置。
迁移时，先用原配置更新 TillerVim，再将个人 Leader 设置合并到新入口文件。检查并迁移自定义设置后即可移除 `lua/config/lazy.lua`。

## 个人配置

```text
~/.config/nvim/
├── init.lua           # 入口、Leader 和启动目录检查
├── lua/config/
│   ├── languages.lua  # 可选语言列表，缺省加载所有语言模块
│   ├── options.lua    # 默认编辑器设置之后应用 vim.opt / vim.g
│   ├── keymaps.lua    # 默认映射之后应用 vim.keymap.set/del
│   └── autocmds.lua   # 个人自动命令
├── lua/plugins/       # 原生 lazy.nvim spec：新增与覆盖
└── lazy-lock.json     # 实际使用的发行版及插件版本
```

个人覆盖按需创建。Options 在 editor-core 默认值之后、其余启动插件之前加载；
autocmds 和 keymaps 在 `User LazyDone` 加载。Starter 记录自身源码目录，所以用
`nvim -u /path/init.lua` 启动时，配置文件导航也会指向实际的个人配置。

第三方插件直接使用它的文档接口。例如 `lua/plugins/oil.lua`：

```lua
return {
  "stevearc/oil.nvim",
  opts = { view_options = { show_hidden = false } },
}
```

合并遵循 lazy.nvim 原有规则：`opts` 表合并，复杂列表修改使用函数，插件快捷键使用 `keys`。
改到另一个键时，应在原来的模式禁用旧键；也可以直接修改继承的映射列表。
下面同时修改 Dial 的 Normal 和 Visual 递增键，并保留回调、expr 参数和只读保护：

```lua
-- lua/plugins/dial.lua
return {
  "monaqa/dial.nvim",
  keys = function(_, keys)
    for _, key in ipairs(keys) do
      if key[1] == "<C-a>" then key[1] = "<M-a>" end
    end
    return keys
  end,
}
```

普通全局映射直接使用 Neovim：

```lua
-- lua/config/keymaps.lua
vim.keymap.del("n", "<leader>qq")
vim.keymap.set("n", "<leader>qq", "<cmd>confirm qa<cr>", { desc = "Quit all" })
```

没有按动作名查询键位的注册表，也没有共享键位配置语言。
Oil、Snacks 和 Aerial 使用各自原生的映射选项；which-key 负责展示，`<leader>?` 读取实际安装的映射。

自有功能包提供自己的选项和可调用 API。例如：

```lua
-- lua/plugins/agent.lua
return {
  "agent-workbench.nvim",
  optional = true, -- Override the bundled package once its distribution is installed.
  opts = function(_, opts)
    opts.panel = { width = 100, position = "left" }
    opts.providers = {
      { name = "codex", tui = true, acp = true },
      { name = "claude", tui = true },
      { name = "openai", api = { api_key = "$NVIM_OPENAI_KEY" } },
    }
  end,
}
```

详细接口见 [Agent Workbench](local-plugin/agent-workbench.nvim/README.md)、
[editor-core](local-plugin/editor-core.nvim/README.md)、
[git-review](local-plugin/git-review.nvim/README.md) 和
[llama-service](local-plugin/llama-service.nvim/README.md)。
个人配置不需要修改安装目录中的私有 `tillervim.config.*` 模块。

## 常用按键

| 前缀或按键 | 用途 |
| --- | --- |
| `;` | 找文件、符号或位置 |
| `,` | 当前文件或视图中的操作 |
| `s` | 管理窗口 |
| `<leader>` | AI、Git、调试、UI、会话等全局领域 |
| `<leader>an` / `al` | 新建 / 切换 AI 聊天 |
| `<leader>ac` / `af` / `az`（`<C-.>`） | 显示隐藏 / 聚焦 / 全屏缩放 AI 聊天 |
| `<leader>ar` / `aR` / `am` | 恢复 / 继续 / 选择原生模型 |
| `<leader>ab` / `as` / `ai` | 添加文件 / 选区 / 编辑提示词 |
| `<leader>aV` / `av` | 开始 Review round / 查看基线之后的变化 |
| Git 视图中的 `,C` | 编写反馈 |
| `<leader>ax` / `ae` | 选择 HTTP key profile / 行内编辑 |
| `<leader><space>` | 打开统一命令面板（平铺检索键位、命令与二级子命令） |
| `<leader>?` | 查看实时按键指南 |

原生 Codex 默认参数为 `--no-alt-screen --yolo`；通过 `agent-workbench.nvim` 的
`opts.native.codex.args` 修改启动策略。HTTP 入口解析显式配置的 `api_key`（`"$VAR"`、字面量或 `function`），Codex ACP 使用
ChatGPT 登录，不改写计费环境变量。

完整编辑、调试和 Review 工作流见[手册](docs/MANUAL_CN.md)。

## 开发

仓库根 `init.lua` 是源码开发和测试入口；用户从 `starter/init.lua` 开始。
发行版模块位于 `lua/tillervim/`，本地功能包按自身源码位置寻找脚本。

```sh
make verify                 # 空白检查、启动和完整测试
make test S="dial user_config"
make health
```

测试顺序执行，使用离线 Agent 替身，不启动真实 AI turn。
个人配置集成测试会启动独立宿主，验证插件原生覆盖、旧映射移除、加载顺序和 profile 改名。
