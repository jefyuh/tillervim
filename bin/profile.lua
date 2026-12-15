local M = {}
M.themes = {
  ["solarized-osaka"] = "craftzdog/solarized-osaka.nvim",
  tokyonight = "folke/tokyonight.nvim",
  catppuccin = "catppuccin/nvim",
  gruvbox = "ellisonleao/gruvbox.nvim",
  kanagawa = "rebelot/kanagawa.nvim",
  ["rose-pine"] = "rose-pine/neovim",
  nightfox = "EdenEast/nightfox.nvim",
  everforest = "sainnhe/everforest",
  onedark = "navarasu/onedark.nvim",
  nord = "shaunsingh/nord.nvim",
  dracula = "Mofiqul/dracula.nvim",
  material = "marko-cerovac/material.nvim",
  default = false, -- Built into Neovim.
}
local bin = vim.fs.dirname(debug.getinfo(1, "S").source:sub(2))
M.languages = dofile(bin .. "/../lua/tillervim/config/languages.lua")
M.defaults = {
  theme = "solarized-osaka", explorer = "oil", completion = "local", languages = M.languages,
}
function M.validate(profile)
  assert(type(profile) == "table" and not vim.islist(profile), "Expected a table of preferences")
  for key, value in pairs(profile) do
    assert(M.defaults[key] ~= nil, "Unknown preference: " .. key)
    if key == "theme" then
      assert(M.themes[value] ~= nil, "Unknown theme: " .. tostring(value))
    elseif key == "completion" then
      assert(value == "local" or value == "off", "completion must be local or off")
    elseif key == "explorer" then
      assert(value == "oil" or value == "tree", "explorer must be oil or tree")
    else
      assert(type(value) == "table" and vim.islist(value), key .. " must be an array")
      local seen = {}
      for _, item in ipairs(value) do
        assert(vim.tbl_contains(M[key], item), "Unknown " .. key .. " choice: " .. tostring(item))
        assert(not seen[item], "Duplicate " .. key .. " choice: " .. item)
        seen[item] = true
      end
    end
  end
  return vim.tbl_extend("force", vim.deepcopy(M.defaults), profile)
end

function M.legacy(root)
  local path = root .. "/tillervim.json"
  local stat, err, code = vim.uv.fs_stat(path)
  if not stat and code == "ENOENT" then return vim.deepcopy(M.defaults) end
  assert(stat, err)
  local raw = table.concat(vim.fn.readfile(path, "b"), "\n")
  local ok, value, legacy = pcall(function()
    local data = vim.json.decode(raw)
    local agents = data.ai
    data.ai = nil
    if agents ~= nil and not next(data) then data = vim.empty_dict() end
    return M.validate(data), agents
  end)
  assert(ok, path .. ": " .. tostring(value))
  return value, legacy, raw
end

function M.theme(name)
  local lines = { "return {", '  { "craftzdog/solarized-osaka.nvim", enabled = false },' }
  if name ~= "default" then
    local plugin = M.themes[name]
    local module = ({ catppuccin = "catppuccin", ["rose-pine"] = "rose-pine" })[name]
    lines[#lines + 1] = "  {"
    lines[#lines + 1] = ('    %q,'):format(plugin)
    if module then lines[#lines + 1] = ('    name = %q,'):format(module) end
    lines[#lines + 1] = "    lazy = false, priority = 1000,"
    lines[#lines + 1] = "    config = function(_, opts)"
    if name ~= "everforest" and name ~= "nord" then
      lines[#lines + 1] = ('      if next(opts) then require(%q).setup(opts) end'):format(name)
    end
    lines[#lines + 1] = ('      vim.cmd.colorscheme(%q)'):format(name)
    vim.list_extend(lines, { "    end,", "  }," })
  end
  lines[#lines + 1] = "}"
  return lines
end
return M
