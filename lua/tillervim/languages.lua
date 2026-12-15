local available = require("tillervim.config.languages")
local path = require("tillervim").config_root() .. "/lua/config/languages.lua"
if vim.fn.filereadable(path) == 0 then return available end

local languages = dofile(path)
assert(vim.islist(languages), path .. " must return a list of language names")
local seen = {}
for _, name in ipairs(languages) do
  assert(vim.tbl_contains(available, name), path .. ": unknown language " .. tostring(name))
  assert(not seen[name], path .. ": duplicate language " .. name)
  seen[name] = true
end
table.sort(languages)
return languages
