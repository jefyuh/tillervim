local t = dofile("tests/helper.lua")
local tmp = vim.fn.tempname() .. " starter host"
local config = tmp .. "/personal config"
vim.fn.mkdir(config, "p")
tmp = assert(vim.uv.fs_realpath(tmp))
config = tmp .. "/personal config"
t.install_starter(config)
local minimal = vim.system({ vim.v.progpath, "--headless", "-u", config .. "/init.lua", "-i", "NONE", "-n", "-c", [[lua
  assert(vim.v.errmsg == "", vim.v.errmsg)
  assert(vim.fn.exists(":TillerSync") == 2 and not package.loaded["tillervim.sync"])
  local synced = false
  package.loaded["tillervim.sync"] = { run = function() synced = true end }
  vim.cmd.TillerSync()
  assert(synced)
  assert(#require("tillervim.languages") == 12 and #require("agent_workbench").backends() == 2)
  assert(#require("lazy.core.config").spec.notifs == 0)
  vim.cmd("cquit 0")
]], "-c", "cquit 1" }, { cwd = tmp, env = { XDG_CONFIG_HOME = tmp .. "/unrelated" }, text = true }):wait(20000)
t.eq(minimal.code, 0, "single-file starter loads defaults and exposes lazy sync: " .. minimal.stderr)
vim.fn.mkdir(config .. "/lua/config", "p")
vim.fn.mkdir(config .. "/lua/plugins", "p")
vim.fn.writefile({ 'vim.opt.tabstop = 3' }, config .. "/lua/config/options.lua")
vim.fn.writefile({
  'vim.keymap.del("n", "<leader>qq")',
  'vim.keymap.set("n", "<leader>qz", "<cmd>qa<cr>", { desc = "Quit all" })',
}, config .. "/lua/config/keymaps.lua")
local probe = tmp .. "/probe.lua"
vim.fn.writefile({
  'assert(vim.v.errmsg == "", vim.v.errmsg)',
  'assert(#require("lazy.core.config").spec.notifs == 0, "empty plugin directory should be optional")',
  'local expected = ' .. vim.inspect(config),
  'assert(vim.fn.stdpath("config") ~= expected)',
  'assert(require("tillervim.util.cwd").config_root() == expected, "config root: " .. require("tillervim.util.cwd").config_root() .. " expected: " .. expected)',
  'assert(require("lazy.core.config").options.lockfile == expected .. "/lazy-lock.json")',
  'assert(vim.o.tabstop == 3)',
  'assert(vim.fn.maparg("<leader>qq", "n") == "")',
  'assert(vim.fn.maparg("<leader>qz", "n") ~= "")',
  'assert(vim.fn.exists(":AI") == 2)',
  'assert(#require("agent_workbench").sessions() == 0)',
  'assert(package.loaded["tillervim.health"] == nil)',
  'assert(package.loaded["agent_workbench.backend.codex"] == nil)',
  'io.stdout:write("STARTER_HOST_OK\\n")',
  'vim.cmd("cquit 0")',
}, probe)
local result = vim.system({ vim.v.progpath, "--headless", "-u", config .. "/init.lua", "-i", "NONE", "-n",
  "-c", "luafile " .. vim.fn.fnameescape(probe), "-c", "cquit 1" }, {
  cwd = tmp, env = { XDG_CONFIG_HOME = tmp .. "/unrelated" }, text = true,
}):wait(20000)
t.eq(result.code, 0, "shipped starter loads a separate personal repo offline\n" .. (result.stderr or ""))
t.ok((result.stdout or ""):find("STARTER_HOST_OK", 1, true), "starter preserves user paths, options and keys without starting an Agent")
vim.fn.delete(tmp, "rf")
t.done()
