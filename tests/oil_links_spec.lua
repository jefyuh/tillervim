local t = dofile("tests/helper.lua")
local oil = require("oil")
local root = vim.fn.tempname()
local listing = root .. "/listing"
vim.fn.mkdir(listing, "p")
local target = "packages/ai/README.md\n"
local special = "part%0a -> one\ntwo\n"
assert(vim.uv.fs_symlink(target, listing .. "/README.md"))
assert(vim.uv.fs_symlink(special, listing .. "/special"))
assert(vim.uv.fs_symlink("literal%0a", listing .. "/ordinary"))
assert(vim.uv.fs_mkdir(root .. "/directory\ntarget", 448))
assert(vim.uv.fs_symlink("../directory\ntarget", listing .. "/folder"))

local opened = false
oil.open(listing, {}, function() opened = true end)
assert(vim.wait(3000, function() return opened and vim.bo.modifiable end), "Oil did not render the directory")
local function row(name)
  for i, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
    local entry = oil.get_entry_on_line(0, i)
    if entry and entry.name == name then return i, line end
  end
  error("Missing Oil entry " .. name)
end
local _, line = row("README.md")
t.ok(vim.endswith(line, "README.md -> packages/ai/README.md%0a"), "dangling target fits on one line")
t.ok(vim.endswith(select(2, row("folder")), "../directory%0atarget/"), "directory link keeps its indicator")
t.ok(vim.endswith(select(2, row("ordinary")), "literal%0a"), "ordinary percent escapes display literally")
local function save()
  local done, failure
  oil.save({ confirm = false }, function(err) done, failure = true, err end)
  assert(vim.wait(3000, function() return done end), "Oil did not finish saving")
  assert(not failure, failure)
end
vim.api.nvim_buf_set_lines(0, -1, -1, false, { "neighbor" })
save()
t.ok(vim.uv.fs_stat(listing .. "/neighbor") ~= nil, "Oil saves a neighboring edit")
t.eq(vim.uv.fs_readlink(listing .. "/README.md"), target, "save preserves the trailing newline")
t.eq(vim.uv.fs_readlink(listing .. "/special"), special, "embedded newlines and literal escapes round-trip")
t.eq(vim.uv.fs_readlink(listing .. "/folder"), "../directory\ntarget", "valid directory link round-trips")
t.eq(vim.uv.fs_readlink(listing .. "/ordinary"), "literal%0a", "ordinary target stays literal")
local i, current_line = row("README.md")
vim.api.nvim_buf_set_lines(0, i - 1, i, false, { (current_line:gsub("%%0a$", "")) })
save()
t.eq(vim.uv.fs_readlink(listing .. "/README.md"), "packages/ai/README.md", "editing the target removes the newline")
vim.fn.delete(root, "rf")
t.done()
