-- Startup options resolve through personal Lua specs without starting a CLI or loading optional integrations.
local t = dofile("tests/helper.lua")
local tmp = vim.fn.tempname() .. " startup knobs"
vim.fn.mkdir(tmp, "p")
local output = tmp .. "/report.json"
local probe = tmp .. "/probe.lua"
vim.fn.writefile({
  "vim.wait(120, function() return false end)",
  "local s = require('agent_workbench.state')",
  "local report = { key = s.key_setting(), auto = s.key.auto, calls = _G.key_calls or 0, agents = s.agent_names(), notes = _G.notes, sessions = require('agent_workbench').sessions(), companion = package.loaded.codecompanion ~= nil, claude = package.loaded.claudecode ~= nil }",
  "vim.fn.writefile({vim.json.encode(report)}, " .. string.format("%q", output) .. ")",
  "vim.cmd('cquit 0')",
}, probe)

for _, case in ipairs({
  { name = "default configuration has no implicit HTTP profile", spec = "return {}", expected = nil, setting = "auto" },
  { name = "opts.key_profile pins an explicit profile", spec = [[
    return { { "agent-workbench.nvim", opts = function(_, opts)
      opts.key_profile = "work"
      table.insert(opts.providers, { name = "openai", label = "OpenAI", api = { adapter = "openai", api_key = "sk-literal" } })
      table.insert(opts.providers, { name = "work", label = "Work", api = { name = "work", adapter = "openai", api_key = function() _G.key_calls = (_G.key_calls or 0) + 1; return "sk-work" end } })
    end } }
  ]], expected = "work", setting = "work" },
  { name = "function api_key is not invoked during auto startup", spec = [[
    return { { "agent-workbench.nvim", opts = function(_, opts)
      table.insert(opts.providers, { name = "fn_key", label = "Keychain", api = { adapter = "openai", api_key = function() _G.key_calls = (_G.key_calls or 0) + 1; return "sk-lazy" end } })
    end } }
  ]], expected = "openai", setting = "auto" },
  { name = "invalid opts.key_profile falls back to auto with warning", spec = [[
    return { { "agent-workbench.nvim", opts = function(_, opts)
      opts.key_profile = "unknown-profile"
      table.insert(opts.providers, { name = "openai", label = "OpenAI", api = { adapter = "openai", api_key = "sk-literal" } })
    end } }
  ]], expected = "openai", setting = "auto", warning = true },
}) do
  vim.fn.delete(output)
  local host = tmp .. "/host"
  vim.fn.delete(host, "rf")
  vim.fn.mkdir(host .. "/lua/plugins", "p")
  t.install_starter(host)
  vim.fn.writefile(vim.split(case.spec, "\n", { plain = true }), host .. "/lua/plugins/init.lua")
  local pre = "_G.notes = {}; vim.notify = function(message) table.insert(_G.notes, tostring(message)) end"
  local env = vim.fn.environ()
  env.TILLERVIM_TEST_ROOT, env.NVIM = t.root, nil
  local result = vim.system({ vim.v.progpath, "--headless", "-u", host .. "/init.lua", "-i", "NONE",
    "--cmd", "lua " .. pre, "-c", "luafile " .. vim.fn.fnameescape(probe),
  }, { text = true, env = env, clear_env = true, cwd = t.root }):wait(15000)
  t.eq(result.code, 0, case.name .. ": startup succeeds " .. (result.stderr or ""))
  if vim.fn.filereadable(output) == 1 then
    local report = vim.json.decode(table.concat(vim.fn.readfile(output), "\n"))
    t.eq(report.key, case.setting, case.name .. ": profile setting")
    t.eq(report.calls, 0, case.name .. ": startup never executes api_key functions")
    t.eq(report.agents, { "codex" }, case.name .. ": native backend stays Codex only")
    t.ok(#report.sessions == 0 and not report.companion and not report.claude, case.name .. ": nothing starts")
    if case.warning then t.ok(#report.notes >= 1, case.name .. ": one actionable warning is available") end
  end
end

-- Panel position propagates symmetrically to edgy (AI + DAP), CodeCompanion,
-- which-key, and native backend requests; invalid values fail validation.
local panel_probe = tmp .. "/panel_probe.lua"
vim.fn.writefile({
  "vim.wait(120, function() return false end)",
  "local agent = require('agent_workbench')",
  "require('lazy').load({ plugins = { 'edgy.nvim', 'codecompanion.nvim', 'which-key.nvim' } })",
  "vim.wait(1000, function() return require('which-key.config').loaded end)",
  "local docked = {}",
  "for edge, edgebar in pairs(require('edgy.config').layout) do",
  "  for _, view in ipairs(edgebar.views or {}) do docked[view.ft] = edge end",
  "end",
  "local cc_win = require('codecompanion.config').display.chat.window",
  "local codex_opts = require('agent_workbench.backend.codex')._terminal_opts(vim.fn.getcwd())",
  "local report = {",
  "  panel = agent.options().panel,",
  "  docked = docked,",
  "  edgy_left = require('edgy.config').options.left.size,",
  "  edgy_right = require('edgy.config').options.right.size,",
  "  cc_pos = cc_win.position,",
  "  cc_width = cc_win.width,",
  "  wk_col = require('which-key.config').options.win.col,",
  "  codex_pos = codex_opts.position,",
  "}",
  "vim.fn.writefile({ vim.json.encode(report) }, " .. string.format("%q", output) .. ")",
  "vim.cmd('cquit 0')",
}, panel_probe)

for _, case in ipairs({
  {
    name = "default panel.position keeps AI right, DAP left and which-key bottom-left",
    spec = "return {}",
    position = "right", width = 90, ai_edge = "right", dap_edge = "left",
    edgy_left = 40, edgy_right = 90, wk_col = 0,
  },
  {
    name = "panel.position = left moves AI left, DAP right and which-key bottom-right",
    spec = [[
      return { { "agent-workbench.nvim", opts = { panel = { position = "left", width = 75 } } } }
    ]],
    position = "left", width = 75, ai_edge = "left", dap_edge = "right",
    edgy_left = 75, edgy_right = 40, wk_col = -1,
  },
}) do
  vim.fn.delete(output)
  local host = tmp .. "/host"
  vim.fn.delete(host, "rf")
  vim.fn.mkdir(host .. "/lua/plugins", "p")
  t.install_starter(host)
  vim.fn.writefile(vim.split(case.spec, "\n", { plain = true }), host .. "/lua/plugins/init.lua")
  local env = vim.fn.environ()
  env.TILLERVIM_TEST_ROOT, env.NVIM = t.root, nil
  local result = vim.system({ vim.v.progpath, "--headless", "-u", host .. "/init.lua", "-i", "NONE",
    "-c", "luafile " .. vim.fn.fnameescape(panel_probe),
  }, { text = true, env = env, clear_env = true, cwd = t.root }):wait(15000)
  t.eq(result.code, 0, case.name .. ": host succeeds " .. (result.stderr or ""))
  if vim.fn.filereadable(output) == 1 then
    local report = vim.json.decode(table.concat(vim.fn.readfile(output), "\n"))
    t.eq(report.panel, { width = case.width, position = case.position }, case.name .. ": effective panel options")
    t.eq(report.docked.agent_terminal, case.ai_edge, case.name .. ": edgy docks agent_terminal on " .. case.ai_edge)
    t.eq(report.docked.codecompanion, case.ai_edge, case.name .. ": edgy docks codecompanion on " .. case.ai_edge)
    for _, ft in ipairs({ "dapui_scopes", "dapui_breakpoints", "dapui_stacks", "dapui_watches" }) do
      t.eq(report.docked[ft], case.dap_edge, case.name .. ": edgy docks " .. ft .. " on " .. case.dap_edge)
    end
    t.eq(report.edgy_left, case.edgy_left, case.name .. ": edgy left edgebar width")
    t.eq(report.edgy_right, case.edgy_right, case.name .. ": edgy right edgebar width")
    t.eq(report.cc_pos, case.position, case.name .. ": CodeCompanion window position")
    t.eq(report.cc_width, case.width, case.name .. ": CodeCompanion window width")
    t.eq(report.wk_col, case.wk_col, case.name .. ": which-key avoids the AI sidebar")
    t.eq(report.codex_pos, case.position, case.name .. ": native backend passes panel position")
  end
end

-- Invalid panel.position fails setup validation explicitly.
local invalid_result = vim.system({ vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE",
  "--cmd", "set rtp+=" .. vim.fn.fnameescape(t.root .. "/local-plugin/agent-workbench.nvim"),
  "-c", 'lua local ok, err = pcall(require("agent_workbench").setup, { panel = { position = "top" } }); assert(not ok and tostring(err):find("agent_workbench.panel.position", 1, true), tostring(err)); vim.cmd("cquit 0")',
}, { text = true }):wait(10000)
t.eq(invalid_result.code, 0, "invalid panel.position fails validation: " .. (invalid_result.stderr or ""))

vim.fn.delete(tmp, "rf")
t.done()
