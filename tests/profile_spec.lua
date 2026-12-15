-- Exercise the pre-install command and a real personal host together.
local t = dofile("tests/helper.lua")
local root = vim.fn.tempname() .. " personal"
vim.fn.mkdir(root, "p")
local function run(argv, opts) return vim.system(argv, vim.tbl_extend("force", { text = true }, opts or {})):wait(45000) end
local function setup(...)
  local argv = { t.root .. "/bin/tillervim", "--config", root, "setup" }
  return run(vim.list_extend(argv, { ... }))
end
local function write(file, data) vim.fn.writefile(vim.split(data, "\n", { plain = true }), root .. "/" .. file) end
t.install_starter(root)
vim.fn.mkdir(root .. "/lua/plugins", "p")
write("lua/plugins/init.lua", [[return {
  { "agent-workbench.nvim", opts = { terminal = { provider = vim.env.TILLERVIM_TEST_TERMINAL } } },
}]])
local foreign = root .. "/other/nvim/lua/plugins"
vim.fn.mkdir(foreign, "p")
vim.fn.writefile({ 'error("loaded the unrelated default profile")' }, foreign .. "/init.lua")
local agent_path = root .. "/lua/plugins/agent.lua"
t.ok(setup("--ai", "unknown").code ~= 0 and not vim.uv.fs_stat(agent_path), "invalid initial choice writes no agent file")
t.ok(setup("--ai", "claude,claude").code ~= 0, "duplicate transport rejected")
local r = setup("--theme", "default", "--explorer", "tree", "--languages", "yaml", "--ai",
  "claude,antigravity,kimi,opencode,claude-acp,antigravity-acp,kimi-acp,opencode-acp,copilot-acp,vibe-acp")
t.eq(r.code, 0, "setup before any personal plugins load: " .. r.stderr)
local path = root .. "/tillervim.json"
local language_path = root .. "/lua/config/languages.lua"
t.ok(not vim.uv.fs_stat(path), "setup generates Lua only")
t.eq(dofile(language_path), { "yaml" }, "language choices are editable Lua")
local generated = vim.fn.readfile(agent_path)
t.ok(setup("--ai", "codex").code ~= 0, "setup refuses to overwrite an existing spec")
t.eq(vim.fn.readfile(agent_path), generated, "existing agent file preserved")
t.ok(setup("--languages", "go").code ~= 0, "wizard refuses to replace existing language choices")
t.eq(dofile(language_path), { "yaml" }, "invalid setup preserves prior choices")
for _, exe in ipairs({ "claude", "claude-agent-acp", "agy", "kimi", "opencode" }) do
  write(exe, "#!/bin/sh\nexec cat")
  vim.fn.setfperm(root .. "/" .. exe, "rwx------")
end
write("probe.lua", [[
local a = require("agent_workbench")
local plugins = require("lazy.core.config").plugins
assert(not plugins["nvim-jdtls"] and not plugins["oil.nvim"] and not plugins["solarized-osaka.nvim"])
assert(not plugins["nvim-dap-python"])
local values = require("lazy.core.plugin").values
local lsp = values(plugins["nvim-lspconfig"], "opts", false)
assert(lsp.servers.yamlls and not lsp.servers.vtsls and lsp.tools.prettier)
assert(Snacks.config.explorer.enabled)
assert(vim.fn.maparg("-", "n", false, true).desc == "Parent directory (tree)")
require("lazy").load({ plugins = { "codecompanion.nvim", "bufferline.nvim", "incline.nvim" } })
for adapter, argv in pairs({ claude_code = { "claude-agent-acp" }, antigravity = { "agy", "acp" }, kimi_cli = { "kimi", "acp" }, opencode = { "opencode", "acp" },
    copilot_acp = { "copilot", "--acp", "--stdio" }, mistral_vibe = { "vibe-acp" } }) do
  local resolved = require("codecompanion.adapters.acp").resolve(adapter)
  assert(vim.deep_equal(resolved.commands.default, argv), adapter .. ": " .. vim.inspect(resolved))
end
assert(#a.backends() == 10 and #a.sessions() == 0)
assert(require("codecompanion.config").interactions.chat.adapter == "claude_code")
assert(vim.fn.exists(":CodeCompanionHistory") == 2)
assert(vim.fn.maparg("<leader>ao", "n") ~= "")
assert(require("agent_workbench.state").providers[1].cli_api_key == "ANTHROPIC_API_KEY")
assert(not plugins["claudecode.nvim"], "Claude TUI uses the shared terminal registry")
for _, kind in ipairs({ "claude", "antigravity", "kimi", "opencode" }) do
  local session, err = a.open(kind)
  assert(session and session.alive, vim.inspect(err))
  local cmd = vim.b[session.buf].agent_workbench.cmd
  if kind == "antigravity" and a.options().native.antigravity.wrap_tmux and vim.fn.executable("tmux") == 1 then
    assert(vim.tbl_contains(cmd, "tmux") and vim.tbl_contains(cmd, "agy"), vim.inspect(cmd))
  else
    assert(cmd[1] == (kind == "antigravity" and "agy" or kind), vim.inspect(cmd))
  end
  assert(a.send_context(kind, { text = "draft" }))
  assert(a.hide(kind))
  assert(a.show(kind).buf == session.buf)
end
assert(#a.sessions() == 4)
for _, kind in ipairs({ "claude", "antigravity", "kimi", "opencode" }) do assert(a.stop(kind)) end
assert(#a.sessions() == 0)
assert(vim.v.errmsg == "", vim.v.errmsg)
]])
for _, provider in ipairs({ "native", "snacks" }) do
  local result = run({ vim.v.progpath, "--headless", "-i", "NONE", "-u", root .. "/init.lua", "-c",
    "lua local ok, err = pcall(dofile, vim.g.tillervim_config_root .. '/probe.lua'); if not ok then print(err); vim.cmd('cquit 1') end", "+qa!" },
    { env = { TILLERVIM_TEST_ROOT = t.root, XDG_CONFIG_HOME = root .. "/other", TILLERVIM_TEST_TERMINAL = provider, PATH = root .. ":" .. vim.env.PATH } })
  t.eq(result.code, 0, provider .. " selected modules, ACP commands and independent PTYs: " .. result.stderr)
end
vim.fn.delete(agent_path)
vim.fn.delete(language_path)
t.eq(setup("--languages", "none", "--ai", "none", "--completion", "off").code, 0, "empty profile saved")
local minimal = run({ vim.v.progpath, "--headless", "-i", "NONE", "-u", root .. "/init.lua", "-c",
  [[lua local p = require("lazy.core.config").plugins; if p["minuet-ai.nvim"] or p["codecompanion.nvim"] or p["nvim-jdtls"] or #require("agent_workbench").backends() > 0 or vim.fn.maparg("<leader>ao", "n") ~= "" or vim.v.errmsg ~= "" then vim.cmd("cquit 1") end]], "+qa!" },
  { env = { TILLERVIM_TEST_ROOT = t.root, XDG_CONFIG_HOME = root .. "/other", TILLERVIM_TEST_TERMINAL = "native" } })
t.eq(minimal.code, 0, "empty selections remain empty in an alternate personal host: " .. minimal.stderr)
write("lua/plugins/agent.lua", [[return { "agent-workbench.nvim", opts = function(_, opts)
  opts.providers = {
    { name = "openai", api = { api_key = function() error("early key lookup") end } },
    { name = "anthropic", api = { api_key = "$SPEC_TEST_KEY" } },
  }
end }]])
local personal = vim.fn.readfile(agent_path)
t.eq(setup("--defaults").code, 0, "rerunning setup leaves personal Lua alone")
t.eq(vim.fn.readfile(agent_path), personal, "personal Lua preserved byte for byte")
local http = run({ vim.v.progpath, "--headless", "-i", "NONE", "-u", root .. "/init.lua", "-c", [[lua
  local agent = require("agent_workbench")
  local ids = vim.tbl_map(function(entry) return entry.id end, agent.backends())
  if not vim.deep_equal(ids, { "api:openai", "api:anthropic" }) or not agent.options().integrations.companion
    or package.loaded.codecompanion or vim.fn.maparg("<leader>ao", "n") == "" or vim.v.errmsg ~= "" then vim.cmd("cquit 1") end
]], "+qa!" }, { env = { TILLERVIM_TEST_ROOT = t.root, XDG_CONFIG_HOME = root .. "/other", TILLERVIM_TEST_TERMINAL = "native" } })
t.eq(http.code, 0, "HTTP alone enables lazy Companion without reading keys: " .. http.stderr)
write("tillervim.json", [[{"languages":["python","go"],"ai":["claude-acp","kimi","claude"]}]])
t.ok(setup("--defaults").code ~= 0, "legacy choices require manual merge with existing personal spec")
vim.fn.delete(agent_path)
vim.fn.delete(language_path)
local migration = setup("--defaults")
t.eq(migration.code, 0, "legacy JSON migrates when no personal spec exists: " .. migration.stderr)
local migrated = dofile(agent_path).opts
t.eq(migrated.providers, { { name = "claude", tui = true, acp = true }, { name = "kimi", tui = true } }, "migration preserves provider order and parts")
t.eq(dofile(language_path), { "go", "python" }, "legacy languages migrate in import order")
t.ok(vim.uv.fs_stat(path) ~= nil, "migration leaves the original file for review")
vim.fn.delete(path)
-- The official login flow is represented by an offline executable. No provider
-- ever receives a prompt or an HTTP request during this spec.
write("codex", [=[#!/bin/sh
base=$(dirname "$0")
echo "$*" >> "$base/login-calls"
case "$*" in
  "login status") test -f "$base/signed-in" ;;
  "login") touch "$base/signed-in" ;;
  *) exit 3 ;;
esac]=])
vim.fn.setfperm(root .. "/codex", "rwx------")
local login = run({ t.root .. "/bin/tillervim", "--config", root, "setup", "--login" },
  { env = { PATH = root .. ":" .. vim.env.PATH } })
t.eq(login.code, 0, "opt-in CLI login completes")
t.eq(vim.fn.readfile(root .. "/login-calls"), { "login status", "login", "login status" }, "check, login and verify")
vim.fn.delete(agent_path)
t.ok(setup("--ai", "openai").code ~= 0, "HTTP providers are configured in personal Lua opts, not profile presets")
vim.fn.delete(root, "rf")
t.done()
