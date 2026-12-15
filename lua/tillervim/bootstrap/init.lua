local M = {}

local function ensure_lazy()
  local path = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
  if not vim.uv.fs_stat(path) then
    local result = vim.system({
      "git", "clone", "--filter=blob:none", "--branch=stable",
      "https://github.com/folke/lazy.nvim.git", path,
    }, { text = true }):wait()
    assert(result.code == 0, result.stderr)
  end
  return path
end

function M.setup(options)
  options = options or {}
  local personal = options.config_root or vim.fn.stdpath("config")
  vim.g.tillervim_config_root = personal
  local checkout = require("tillervim").root()
  local source_host = personal == checkout
  local standard = vim.fn.stdpath("config")
  local alternate = vim.uv.fs_realpath(personal) ~= vim.uv.fs_realpath(standard)
  if alternate then
    vim.opt.rtp:remove(standard)
    vim.opt.rtp:remove(standard .. "/after")
    vim.opt.rtp:prepend(personal)
    vim.opt.rtp:append(personal .. "/after")
  end
  vim.opt.rtp:prepend(ensure_lazy())

  local specs = { { "jefyuh/tillervim", dir = checkout, import = "tillervim.plugins" } }
  if vim.fn.globpath(personal .. "/lua/plugins", "*.lua") ~= "" then
    specs[#specs + 1] = { import = "plugins" }
  end

  require("lazy").setup({
    spec = specs,
    defaults = { lazy = true, version = false },
    lockfile = personal .. "/lazy-lock.json",
    rocks = { enabled = false },
    install = { missing = not options.offline, colorscheme = { "default" } },
    checker = { enabled = not source_host and not options.offline, notify = false, frequency = 86400 },
    performance = {
      rtp = { reset = not alternate and not source_host, disabled_plugins = { "gzip", "tarPlugin", "tohtml", "zipPlugin" } },
    },
  })
end

return M
