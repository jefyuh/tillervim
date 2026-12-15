local function browse()
  Snacks.explorer({ cwd = require("tillervim.util.cwd").buffer_dir() })
end

return {
  { "stevearc/oil.nvim", enabled = false },
  {
    "folke/snacks.nvim",
    opts = { explorer = { enabled = true } },
    keys = {
      { "-", browse, desc = "Parent directory (tree)" },
      { ";o", browse, desc = "File manager (tree)" },
    },
  },
}
