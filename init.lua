-- Development/test host. Installations use starter/init.lua in their own config.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
if not vim.uv.cwd() then
  io.stderr:write("Cannot start Nvim: current working directory is unavailable.\nOriginal directory ($PWD): "
    .. (vim.env.PWD or "(unknown)") .. "\nChange to an existing directory and start Nvim again.\n")
  os.exit(1)
end
vim.loader.enable()
vim.opt.rtp:prepend(root)
require("tillervim.bootstrap").setup({ config_root = root })
