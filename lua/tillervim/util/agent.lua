local M = {}

function M.companion(opts)
  if vim.tbl_get(opts, "integrations", "companion") == false then return false end
  if opts.providers == nil then return true end
  return vim.iter(opts.providers):any(function(entry) return entry.acp or entry.api end)
end

return M
