local M = {}
local installed_view

-- Oil's editable rows and clipboard both use format_entry_cols / parse_line.
-- Keep its cache raw so opening a link still uses the actual filesystem path.
function M.setup()
  local view = require("oil.view")
  if installed_view == view then return end
  local parser = require("oil.mutator.parser")
  local meta_field = require("oil.constants").FIELD_META
  local function multiline_target(entry)
    local meta = entry and entry[meta_field]
    return meta and meta.link and meta.link:find("\n", 1, true)
  end

  local format = view.format_entry_cols
  view.format_entry_cols = function(entry, ...)
    local cols = format(entry, ...)
    if multiline_target(entry) then
      -- The final chunk is "-> target", with a trailing / for directory links.
      local target = cols[#cols]
      target[1] = "-> " .. vim.uri_encode(target[1]:sub(4))
    end
    return cols
  end

  local parse = parser.parse_line
  parser.parse_line = function(...)
    local result, err = parse(...)
    if result and result.data.link_target and multiline_target(result.entry) then
      local target = vim.uri_decode(result.data.link_target)
      if target:find("\0", 1, true) then return nil, "Link target cannot contain NUL" end
      result.data.link_target = target
    end
    return result, err
  end
  installed_view = view
end

return M
