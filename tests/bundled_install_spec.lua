local t = dofile("tests/helper.lua")
local tmp = vim.fn.tempname() .. " managed install"
vim.fn.mkdir(tmp, "p")
tmp = assert(vim.uv.fs_realpath(tmp))
local managed, user = tmp .. "/data/nvim/lazy", tmp .. "/personal"
local distro = managed .. "/tillervim"
local source = tmp .. "/source"
local lazy = tmp .. "/lazy.git"
assert(vim.system({ "git", "clone", "--bare", require("lazy.core.config").me, lazy }):wait().code == 0)
assert(vim.system({ "git", "-C", lazy, "branch", "-f", "main", "HEAD" }):wait().code == 0)
assert(vim.system({ "git", "-C", lazy, "symbolic-ref", "HEAD", "refs/heads/main" }):wait().code == 0)
vim.fn.mkdir(managed, "p")
vim.fn.mkdir(source, "p")
assert(vim.system({ "cp", "-R", t.root .. "/lua", t.root .. "/local-plugin", source }, { text = true }):wait().code == 0)
-- Simulate a real lazy.nvim clone on a branch even when the outer checkout is a
-- detached PR head (GitHub Actions) or a linked worktree (.git file).
assert(vim.system({ "git", "-C", source, "init", "-q", "-b", "main" }):wait().code == 0)
assert(vim.system({ "git", "-C", source, "add", "lua", "local-plugin" }):wait().code == 0)
assert(vim.system({
  "git", "-C", source, "-c", "user.name=Spec", "-c", "user.email=spec@example.invalid",
  "commit", "-q", "--no-gpg-sign", "-m", "fixture",
}, { text = true }):wait().code == 0)
assert(vim.system({ "cp", "-R", t.root .. "/starter", user }, { text = true }):wait().code == 0)

-- Reuse external dependencies offline, while putting the distribution and its
-- bundled directories under lazy.nvim's actual managed root. This is the path
-- arrangement a checkout-local host cannot exercise.
local bundled = { ["tillervim"] = true }
local names = { "editor-core.nvim", "agent-workbench.nvim", "git-review.nvim", "llama-service.nvim" }
for _, name in ipairs(names) do bundled[name] = true end
local external = {}
for name, plugin in pairs(require("lazy.core.config").plugins) do
  if not bundled[name] then external[#external + 1] = { name, dir = plugin.dir } end
end
vim.fn.mkdir(user .. "/lua/plugins", "p")
vim.fn.writefile(vim.split("return " .. vim.inspect(external), "\n", { plain = true }), user .. "/lua/plugins/init.lua")
vim.fn.writefile({ 'return { "nvim-treesitter/nvim-treesitter", opts = function() return { ensure_installed = {} } end }' },
  user .. "/lua/plugins/treesitter.lua")
local env = {
  XDG_DATA_HOME = tmp .. "/data", GIT_ALLOW_PROTOCOL = "file", GIT_CONFIG_COUNT = "2",
  GIT_CONFIG_KEY_0 = "url." .. source .. ".insteadOf",
  GIT_CONFIG_VALUE_0 = "https://github.com/jefyuh/tillervim.git",
  GIT_CONFIG_KEY_1 = "url." .. lazy .. ".insteadOf",
  GIT_CONFIG_VALUE_1 = "https://github.com/folke/lazy.nvim.git",
}
local probe = tmp .. "/probe.lua"
vim.fn.writefile({
  'assert(vim.v.errmsg == "", vim.v.errmsg)',
  'local distro = ' .. vim.inspect(distro),
  'assert(require("tillervim").root() == distro)',
  'assert(not require("lazy.core.config").plugins.tillervim._.is_local)',
  'vim.cmd("Lazy! install")',
  'assert(vim.v.errmsg == "", vim.v.errmsg)',
  'local names = ' .. vim.inspect(names),
  'for _, name in ipairs(names) do',
  '  local plugin = require("lazy.core.config").plugins[name]',
  '  assert(plugin.virtual == true, name .. " must be owned by its distribution")',
  '  assert(plugin.dir == distro .. "/local-plugin/" .. name)',
  '  assert(vim.fn.filereadable(plugin.dir .. "/README.md") == 1, name .. " was removed by install")',
  '  assert(vim.fn.filereadable(plugin.dir .. ".cloning") == 0, name .. " was cloned separately")',
  'end',
  'assert(vim.fn.exists(":AI") == 2)',
  'assert(#require("agent_workbench").sessions() == 0)',
  'assert(package.loaded["llama_service"] == nil)',
  'io.stdout:write("MANAGED_INSTALL_OK\\n")',
  'vim.cmd("cquit 0")',
}, probe)
local result = vim.system({ vim.v.progpath, "--headless", "-u", user .. "/init.lua", "-i", "NONE", "-n",
  "-c", "luafile " .. vim.fn.fnameescape(probe), "-c", "cquit 1" }, { cwd = tmp, env = env, text = true }):wait(20000)
t.eq(result.code, 0, "install keeps bundled packages inside a managed distribution\n" .. (result.stderr or ""))
t.ok((result.stdout or ""):find("MANAGED_INSTALL_OK", 1, true), "all bundled runtimes survive the real installer")
vim.fn.delete(tmp, "rf")
t.done()
