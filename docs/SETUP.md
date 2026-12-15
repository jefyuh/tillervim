# Initial setup and personal profiles

Copy [init.lua](../starter/init.lua) into a fresh configuration directory and open Neovim. Defaults require no wizard. For optional customization, run these commands **from the distribution checkout**.

```sh
./bin/tillervim setup
./bin/tillervim sync
./bin/tillervim doctor
```

The command defaults to `~/.config/nvim`, respecting `XDG_CONFIG_HOME` and `NVIM_APPNAME`. Pass `--config /path/to/personal` before the subcommand for another host. Inside Neovim, `:TillerSync` installs missing dependencies and `:checkhealth tillervim` checks the active configuration.

**setup** generates only non-default Lua overrides. It never executes or overwrites personal Lua. Press Enter to accept a default, enter comma-separated IDs to select several, or `none` for an empty list. Edit generated files directly for later changes.

```sh
./bin/tillervim setup --theme tokyonight --explorer tree \
  --languages go,python --completion off \
  --ai codex,antigravity,kimi,opencode,antigravity-acp,kimi-acp,opencode-acp
```

**sync** uses the personal init, installs missing lazy.nvim plugins and Mason tools, and checks that selected parsers and CodeDiff's native library load. Missing prerequisites or failed targets produce a nonzero exit. Fix the reported issue and rerun. Disabled modules stop requesting their packages. Use lazy.nvim for upgrades and lockfile management.

**doctor** inventories host tools, SDKs, CLIs and Codex login without loading personal Lua. Missing core dependencies produce a nonzero exit. Use `:AI info` to list active transports and sessions.

## Wizard options

| Field | Choices |
| --- | --- |
| `theme` | `solarized-osaka`, `tokyonight`, `catppuccin`, `gruvbox`, `kanagawa`, `rose-pine`, `nightfox`, `everforest`, `onedark`, `nord`, `dracula`, `material`, or Neovim's built-in `default`. Only the selected theme enters the plugin spec. |
| `explorer` | `oil` for editable directory listings or `tree` for Snacks Explorer. Directory arguments, editing a directory, dashboard Browse files, `-` and `;o` use your selection. Oil opens `;o` in a float. Tree opens a sidebar. |
| `languages` | Any of `bash,c,dart,frontend,go,java,json,python,rust,tex,typescript,yaml`. Each module contributes its tools, plugins, LSP and runners. Lua is part of the editor core. Browsing an unselected filetype can still install its syntax parser on demand. |
| `completion` | `local` enables Minuet ghost text with a separately provisioned llama-server and model. `off` skips Minuet. Ordinary completion works independently. |

Defaults: Solarized Osaka, Oil, all language modules, local ghost text and Codex terminal/ACP. Create only the overrides you need. Restart after changing choices and run `:TillerSync` for new dependencies. See [personal configuration](../README.md#personal-configuration).

With Tokyo Night selected, a personal plugin spec can return `{ { "folke/tokyonight.nvim", opts = { style = "moon" } } }`. Everforest and Nord read upstream `vim.g` settings in the spec’s `init`.

- `lua/config/languages.lua`: `return { "go", "python" }` selects two modules. `return {}` selects none. Omit the file for all modules.
- `lua/plugins/explorer.lua`: `return { import = "tillervim.extras.tree" }` replaces Oil with Snacks Explorer.
- `lua/plugins/completion.lua`: `return { "milanglacier/minuet-ai.nvim", enabled = false }` disables ghost text.
- `lua/plugins/colorscheme.lua`: use a native theme spec and disable `craftzdog/solarized-osaka.nvim`. The wizard can generate this for you.

## Terminal and chat providers

The wizard and `setup --ai` create `lua/plugins/agent.lua` only if absent. The following IDs are for initial setup only. After that, edit `opts.providers` in this file and restart Neovim. The picker groups terminal, ACP and HTTP entries, preserving provider order within each group. Use `opts.providers = {}` to disable all entries. Without a personal selection, Codex terminal and ACP are enabled.

**Migration:** Back up your configuration. Merge the two starter files with your own, preserving local overrides. Runtime no longer reads `tillervim.json`. Run `./bin/tillervim --config /path/to/personal setup --defaults` from the updated distribution to convert old choices to Lua. Resolve conflicts manually; if `agent.lua` exists, merge the old `ai` entries there and remove the JSON field before retrying. Review the result before removing the old JSON, `bootstrap.lua`, `configure.lua`, `profile.lua` and `bin/tillervim` from your personal directory.

| Product | Native terminal ID and executable | CodeCompanion ACP ID and command |
| --- | --- | --- |
| Codex | `codex` → `codex` | `codex-acp` → separate `codex-acp` bridge with ChatGPT authentication |
| Claude Code | `claude` → `claude` | `claude-acp` → `claude-agent-acp` (CodeCompanion `claude_code` adapter) |
| Antigravity | `antigravity` → `agy` | `antigravity-acp` → `agy acp`, requires an ACP-capable CLI version |
| Kimi Code | `kimi` → `kimi` | `kimi-acp` → `kimi acp` |
| OpenCode | `opencode` → `opencode` | `opencode-acp` → `opencode acp` |
| [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/copilot-cli-reference/acp-server) | — | `copilot-acp` → `copilot --acp --stdio` |
| [Mistral Vibe](https://docs.mistral.ai/vibe/code/use-vibe-in-other-ides) | — | `vibe-acp` → `vibe-acp` |

Add `{ name = "claude", tui = true, acp = true }` to `opts.providers` to offer both Claude transports. Omit either part to disable it.
The TUI uses the installed Claude CLI and its existing login/configuration.
ACP uses the separate [Claude Agent ACP bridge](https://github.com/agentclientprotocol/claude-agent-acp)
(`npm install -g @agentclientprotocol/claude-agent-acp`), which uses the Claude
login or provider credentials it finds. Sign in with `claude auth login` if needed.
No HTTP API key is required by TillerVim for either entry. An exported
`ANTHROPIC_API_KEY` can change Claude's billing and is reported by AI diagnostics.

Claude's `ar` launches `--resume`, `aR` launches `--continue`, and `am` offers
model aliases on a cold start. A running session is only focused; use `/model`
inside it to change models. `ai` opens the CLI's actual draft via Ctrl+G and the
bundled `$EDITOR`; `at`/`aT` read Claude JSONL transcripts. Local `plugin_dirs`
are passed as session-only `--plugin-dir` arguments. Claude uses the shared
embedded terminal provider, with no tmux requirement, claudecode.nvim dependency or IDE listener.
Use Claude ACP for automatic review rounds; the native Claude TUI does not
inject review hooks or implement IDE proposal acceptance.

Declare optional HTTP chat and inline-editing providers explicitly in personal `agent-workbench.nvim` `opts.providers`, setting `api_key` to `"$VAR"`, a literal secret, or `function() -> string|nil`. Diagnostics report availability without exposing secret values.

Use `<Space>an` to start a session, `<Space>al` to switch, and `<Space>ac` to hide or show it. Each native agent keeps its own embedded PTY. Pasted file references and selections remain drafts. The additional CLIs use their own permissions, model selection and session history; Antigravity launches with session-only `--settings '{"altScreenMode":"always","pickerGrouping":"grouped"}'` for full-screen rendering and workspace-grouped `/resume`, and `<Space>ar` opens Antigravity directly into `/resume`. tmux is optional: the distribution runs Codex and Antigravity directly by default. Set the respective `native.<kind>.wrap_tmux = true` to enable frame composition; a missing tmux still uses the direct PTY. Kimi also supports a cold-start session picker, and these native agents can continue their latest session. Codex also integrates the external prompt editor, transcript reader and native round hooks. Choose the ACP transport for integrated chat review with the other agents. [Antigravity ACP](https://antigravity.google/docs/cli/acp) · [Kimi ACP](https://moonshotai.github.io/kimi-code/en/reference/kimi-acp.html) · [OpenCode ACP](https://opencode.ai/docs/cli/acp/)

## Machine dependencies

Provide Neovim 0.12.5+, Git and a C compiler. Full-text search uses ripgrep, and parser builds require tree-sitter CLI 0.26.1+. On macOS, setup can install those two missing packages with an existing Homebrew installation. Pass `--install-core` for unattended installation. fd, a Nerd Font and tmux enhance particular features.

The distribution installs editor-owned plugins, parsers and Mason packages for the selected modules. Provide project SDKs through your normal toolchain manager. A Java 17 project can keep using Java 17 for builds. The pinned jdtls needs JDK 25+ for its own JVM. With only 17 present, editing and highlighting remain available. Install a compatible JDK alongside 17, save and run `:edit` to attach the server. Resolution checks JAVA_HOME, SDKMAN and PATH.

The wizard detects existing agent executables. With Codex selected and installed, `setup --login` can launch the official login flow. Use `kimi login`, `opencode auth login`, or sign in inside `agy` for the other CLIs. GitHub features use an existing `gh auth login`. Use `:MasonLog` for package failures and the [diagnostics guide](DIAGNOSTICS.md) for dependency, environment and runtime details.

## Changing choices and recovering from errors

- **Change an existing choice.** Edit the corresponding Lua override. To add ACP to Kimi, use `{ name = "kimi", tui = true, acp = true }` in `agent.lua`.
- **Resume after an interruption.** Run doctor to check core tools, then retry sync. Inspect `:MasonLog` for a failed Mason install. For a parser that fails to load, follow the reported `:TSInstall! parser-name` command. If you cancelled Codex authorization after saving a profile, rerun `setup --login`.
