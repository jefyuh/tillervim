if not vim.uv.cwd() then
  io.stderr:write("Cannot start Nvim: current working directory is unavailable.\nOriginal directory ($PWD): "
    .. (vim.env.PWD or "(unknown)") .. "\nChange to an existing directory and start Nvim again.\n")
  os.exit(1)
end
vim.loader.enable()
vim.g.mapleader = " "
vim.g.maplocalleader = ","

local distribution = vim.fn.stdpath("data") .. "/lazy/tillervim"
if not vim.uv.fs_stat(distribution) then
  local result = vim.system({
    "git", "clone", "--filter=blob:none", "https://github.com/jefyuh/tillervim.git", distribution,
  }, { text = true }):wait()
  assert(result.code == 0, result.stderr)
end
if not vim.uv.fs_stat(distribution .. "/lua/tillervim/bootstrap/init.lua") then
  error("Update the installed TillerVim checkout before using this starter: " .. distribution)
end
vim.opt.rtp:prepend(distribution)
require("tillervim.bootstrap").setup({ config_root = vim.fn.expand("<script>:p:h") })
