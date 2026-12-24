-- Unified Command Palette (<leader><space> / Snacks.picker.command_palette):
-- merges live keymaps, top-level commands and whitelisted 2nd-level subcommands
-- into one flat searchable list while preserving lazy.nvim stubs, Visual ranges,
-- argument handoff to the `:` command line, and prefix-blocking views.
local t = dofile("tests/helper.lua")
local Config = require("lazy.core.config")
local palette = require("tillervim.util.palette")

local function loaded(name)
  local plugin = Config.plugins[name]
  return plugin ~= nil and plugin._.loaded ~= nil
end

local function mapping(lhs, mode)
  return vim.fn.maparg(lhs, mode or "n", false, true)
end

local function settle(ms)
  vim.wait(ms or 150, function() return false end, 10)
end

---------------------------------------------------------------------------
-- Keybinding & mode invariants
---------------------------------------------------------------------------

t.eq(mapping("<leader><space>", "n").desc, "Command palette", "<leader><space> is mapped in Normal mode")
t.eq(mapping("<leader><space>", "x").desc, "Command palette", "<leader><space> is mapped in Visual (x) mode")
for _, mode in ipairs({ "s", "o", "i", "t" }) do
  t.eq(mapping("<leader><space>", mode), {}, "<leader><space> is not mapped in " .. mode .. " mode")
end

---------------------------------------------------------------------------
-- Lazy-loading preservation & flat subcommand indexing
---------------------------------------------------------------------------

t.ok(not loaded("codediff.nvim"), "codediff.nvim starts unloaded")
t.ok(not loaded("refactoring.nvim"), "refactoring.nvim starts unloaded")
t.ok(not loaded("codecompanion.nvim"), "codecompanion.nvim starts unloaded")

-- Load which-key BEFORE the first palette.finder() call, mirroring an interactive
-- session after VeryLazy: whichkey.add() must not empty Spec.spec in place.
require("lazy").load({ plugins = { "which-key.nvim" } })
vim.api.nvim_exec_autocmds("VimEnter", { modeline = false })
t.ok(#require("tillervim.config.whichkey_spec").spec > 20,
  "whichkey_spec.spec stays intact after which-key loads")

local items = palette.finder({}, nil)
t.ok(#items > 200, "finder returns merged keymaps, commands and subcommands")

-- Collecting palette items must never wake cmd-lazy plugins via getcompletion.
t.ok(not loaded("codediff.nvim"), "building palette items does not load codediff.nvim")
t.ok(not loaded("refactoring.nvim"), "building palette items does not load refactoring.nvim")
t.ok(not loaded("codecompanion.nvim"), "building palette items does not load codecompanion.nvim")

local by_cmd = {}
local by_key = {}
for _, it in ipairs(items) do
  if it.kind == "keymap" then
    by_key[it.key] = it
  elseif it.cmd then
    by_cmd[it.cmd] = it
  end
end

-- Unloaded cmd-lazy dispatchers still expose static 2nd-level subcommands.
t.ok(by_cmd["CodeDiff history"] ~= nil and by_cmd["CodeDiff history"].needs_args == false,
  ":CodeDiff history is indexed statically as immediate")
t.ok(by_cmd["CodeDiff file"] ~= nil and by_cmd["CodeDiff file"].needs_args == true,
  ":CodeDiff file is indexed statically as requiring trailing arguments")
t.ok((by_cmd["CodeDiff file"].text or ""):find("Diff file against Git revision", 1, true) ~= nil,
  "subcommand search text includes its natural-language description")

-- Loaded dispatchers expand dynamically through getcompletion.
t.ok(by_cmd["Lazy profile"] ~= nil, ":Lazy profile is expanded dynamically")
t.ok(by_cmd["Lazy load"] ~= nil and by_cmd["Lazy load"].needs_args == true,
  ":Lazy load requires a plugin argument")
t.ok(by_cmd["AI info"] ~= nil, ":AI info is expanded dynamically")
t.ok(by_cmd["lsp restart"] ~= nil, "builtin :lsp subcommands are expanded")

-- Keymap domain enrichment, badge alignment, lazy-stub preview & deduplication.
t.ok(by_key["<Space>mf"] ~= nil and by_key["<Space>mf"].badge == "Manage",
  "<leader>mf keeps its Manage badge even after which-key has loaded")
t.ok(by_key["gO"] ~= nil and by_key["gO"].badge == "LSP"
  and by_key["gO"].display_desc == "Document symbols (Nvim default)",
  "[LSP] prefix moves cleanly into the 12-col LSP badge")
t.ok(by_key["<Space>dc"] ~= nil and by_key["<Space>dc"].group == "Debug",
  "<leader>dc carries its Debug domain group")
t.ok(by_key["<Space>dc"].text:find("Debug", 1, true) ~= nil
  and by_key["<Space>dc"].text:find("Run/continue", 1, true) ~= nil,
  "searching 'Debug continue' matches <leader>dc's indexed text")
t.ok(by_key["<Space>Gp"] ~= nil and by_key["<Space>Gp"].group == "GitHub",
  "<leader>Gp carries its GitHub domain group")
t.ok(by_key["<Space>ml"] ~= nil and by_key["<Space>ml"].cmd == "Lazy",
  "<leader>ml records its underlying :Lazy command")
t.eq(by_cmd["Lazy"], nil, "top-level :Lazy is merged into <leader>ml instead of duplicated")
t.eq(by_key["<Space><Tab><Tab>"], nil, "duplicate hidden alias <leader><tab><tab> is deduplicated")
t.eq(by_cmd["CodeDiff"].file, nil, "unloaded lazy command stub does not preview lazy/core/handler/cmd.lua")
t.ok((by_cmd["CodeDiff"].preview.text or ""):find("lazy%-loaded on first run") ~= nil,
  "unloaded lazy command stub shows a clean metadata summary card")
t.ok(by_cmd["TillerSync"].file ~= nil and by_cmd["TillerSync"].file:find("lua/tillervim/init.lua", 1, true) ~= nil,
  "loaded Lua command previews its real definition file on <M-p>")
if by_cmd["Open"] and by_cmd["Open"].desc then
  t.ok(not by_cmd["Open"].desc:find("See :help", 1, true), "trailing ':help' boilerplate is trimmed from command desc")
end

-- Format aligns Column 3 descriptions at the exact same display column across
-- keymap, command and subcommand rows: [icon(3) + badge(12) + trigger(28)].
local function rendered_desc_col(it, needle)
  local parts = {}
  for _, chunk in ipairs(palette.format(it, nil)) do
    if type(chunk[1]) == "string" then parts[#parts + 1] = chunk[1] end
  end
  local line = table.concat(parts)
  local idx = assert(line:find(needle, 1, true), needle .. " is present in formatted row: " .. line)
  return vim.fn.strdisplaywidth(line:sub(1, idx - 1))
end
local col_km = rendered_desc_col(by_key["<Space>mf"], "Find Nvim config file")
local col_cmd = rendered_desc_col(by_cmd["TillerSync"], "Install missing TillerVim dependencies")
local col_sub = rendered_desc_col(by_cmd["Lazy health"], "Run lazy.nvim health check")
t.eq(col_km, col_cmd, "keymap and command descriptions align at the same display column")
t.eq(col_km, col_sub, "keymap and subcommand descriptions align at the same display column")

-- Lua user command descriptions are searchable; Vimscript bodies are excluded.
t.ok(by_cmd["TillerSync"] ~= nil
  and (by_cmd["TillerSync"].desc or ""):find("Install missing TillerVim dependencies", 1, true) ~= nil,
  "Lua user command description is indexed on :TillerSync")
if by_cmd["DoMatchParen"] then
  t.eq(by_cmd["DoMatchParen"].desc, nil, "Vimscript implementation body is not shown as a description")
end

-- Once gitsigns loads on a buffer, all unbound 2nd-level subcommands flatten in,
-- while bound ones (<leader>gl -> :Gitsigns blame_line) merge cleanly.
require("lazy").load({ plugins = { "gitsigns.nvim" } })
local gs_items = palette.finder({}, nil)
local gs_cmds, gs_keys = {}, {}
for _, it in ipairs(gs_items) do
  if it.kind == "keymap" then gs_keys[it.key] = it
  elseif it.cmd then gs_cmds[it.cmd] = it end
end
t.ok(gs_cmds["Gitsigns toggle_word_diff"] ~= nil, ":Gitsigns toggle_word_diff is flattened once gitsigns loads")
t.ok(gs_cmds["Gitsigns setqflist"] ~= nil
  and gs_cmds["Gitsigns setqflist"].text:find("quickfix", 1, true) ~= nil,
  ":Gitsigns setqflist is searchable by 'quickfix'")
t.ok(gs_cmds["Gitsigns change_base"] ~= nil and gs_cmds["Gitsigns change_base"].needs_args == true,
  ":Gitsigns change_base is marked as requiring a revision argument")
t.eq(gs_keys["<Space>gl"].cmd, "Gitsigns blame_line", "<leader>gl owns :Gitsigns blame_line")
t.eq(gs_cmds["Gitsigns blame_line"], nil, ":Gitsigns blame_line is not duplicated beside <leader>gl")

-- Zero-registration auto-discovery: a newly added plugin command not mentioned
-- anywhere in `default_subcommands` still has its subcommands flattened
-- automatically, while non-subcommand tokens (`--flag`, `key=val`, paths) and
-- package-installer commands (`*Install`) are filtered out.
vim.api.nvim_create_user_command("UnregisteredPlugin", function() end, {
  nargs = "*",
  complete = function()
    return { "status", "sync-all", "toggle_panel", "--verbose", "adapter=foo", "path/to/file" }
  end,
})
vim.api.nvim_create_user_command("FakePkgInstall", function() end, {
  nargs = "+",
  complete = function() return { "pkg_a", "pkg_b" } end,
})
local auto_items = palette.finder({}, nil)
local auto_cmds = {}
for _, it in ipairs(auto_items) do
  if it.cmd then auto_cmds[it.cmd] = it end
end
t.ok(auto_cmds["UnregisteredPlugin status"] ~= nil
  and auto_cmds["UnregisteredPlugin sync-all"] ~= nil
  and auto_cmds["UnregisteredPlugin toggle_panel"] ~= nil,
  "unregistered loaded plugin subcommands are auto-discovered with zero config")
t.eq(auto_cmds["UnregisteredPlugin --verbose"], nil, "CLI flags are excluded from auto-discovered subcommands")
t.eq(auto_cmds["UnregisteredPlugin adapter=foo"], nil, "key=value tokens are excluded from auto-discovered subcommands")
t.eq(auto_cmds["UnregisteredPlugin path/to/file"], nil, "file paths are excluded from auto-discovered subcommands")
t.eq(auto_cmds["FakePkgInstall pkg_a"], nil, "package installer registries (*Install) are excluded automatically")
pcall(vim.api.nvim_del_user_command, "UnregisteredPlugin")
pcall(vim.api.nvim_del_user_command, "FakePkgInstall")

-- Custom opts.subcommands and opts.descs extend defaults without editing core.
vim.api.nvim_create_user_command("PaletteProbe", function(o)
  _G.__palette_probe_ran = o.args
end, {
  nargs = "*",
  range = true,
  complete = function() return { "alpha", "beta" } end,
  desc = "Probe command for palette spec",
})
vim.api.nvim_create_user_command("PaletteRequiredArg", function(o)
  _G.__palette_req_ran = o.args
end, { nargs = 1, desc = "Command requiring one argument" })

local custom_items = palette.finder({
  subcommands = {
    PaletteProbe = { loaded = true, needs_args = { beta = true } },
  },
  descs = {
    ["PaletteProbe alpha"] = "Run alpha probe action",
  },
}, nil)
local custom_by_cmd = {}
for _, it in ipairs(custom_items) do
  if it.cmd then custom_by_cmd[it.cmd] = it end
end
t.ok(custom_by_cmd["PaletteProbe alpha"] ~= nil
  and custom_by_cmd["PaletteProbe alpha"].desc == "Run alpha probe action",
  "custom subcommands and descs merge cleanly")
t.eq(custom_by_cmd["PaletteProbe beta"].needs_args, true, "custom needs_args marks subcommand")
t.eq(custom_by_cmd["PaletteRequiredArg"].needs_args, true, "nargs='1' marks top-level command as needs_args")

---------------------------------------------------------------------------
-- Live picker UI: <CR> immediate execution vs <CR>/<Tab> cmdline handoff
---------------------------------------------------------------------------

vim.o.columns, vim.o.lines = 160, 45

-- 1. <CR> on a 0-arg subcommand executes immediately and records history.
_G.__palette_probe_ran = nil
local p1 = palette.open({
  subcommands = { PaletteProbe = { loaded = true, needs_args = { beta = true } } },
})
t.ok(vim.wait(2000, function()
  return p1.input and p1.input.win:buf_valid() and p1:count() > 0
end, 10), "command palette picker opens")
t.ok(not (p1.preview and p1.preview.win and p1.preview.win:valid()),
  "source preview pane is hidden by default for a clean single-column layout")
p1:action("toggle_preview")
t.ok(vim.wait(500, function() return p1.preview and p1.preview.win and p1.preview.win:valid() end, 10),
  "<M-p> (toggle_preview) opens the source preview pane on demand")
p1:action("toggle_preview")
palette.confirm(p1, custom_by_cmd["PaletteProbe alpha"])
t.ok(vim.wait(1000, function() return _G.__palette_probe_ran == "alpha" end, 10),
  "<CR> executes a ready 2nd-level subcommand directly")
t.eq(vim.fn.histget("cmd", -1), "PaletteProbe alpha", "executed subcommand is recorded in : command history")

-- Helper: flush scheduled picker:norm teardown, then observe & cancel cmdline.
local function capture_prefilled_cmdline(append_and_run)
  settle(50)
  local seen_line, seen_pos
  vim.api.nvim_create_autocmd("CmdlineLeave", {
    once = true,
    callback = function()
      seen_line = vim.fn.getcmdline()
      seen_pos = vim.fn.getcmdpos()
    end,
  })
  if append_and_run then
    vim.api.nvim_feedkeys(append_and_run .. vim.keycode("<CR>"), "nx", false)
  else
    vim.api.nvim_feedkeys(vim.keycode("<C-c>"), "nx", false)
  end
  return seen_line, seen_pos
end

-- 2. <CR> on a needs_args subcommand hands off to the native `:` command line,
-- where typing the trailing argument completes and runs the original command.
_G.__palette_probe_ran = nil
local p2 = palette.open({
  subcommands = { PaletteProbe = { loaded = true, needs_args = { beta = true } } },
})
t.ok(vim.wait(2000, function() return p2.input and p2.input.win:buf_valid() end, 10),
  "palette reopens for needs_args test")
palette.confirm(p2, custom_by_cmd["PaletteProbe beta"])
settle(50)
t.eq(_G.__palette_probe_ran, nil, "needs_args subcommand is not executed before the user supplies args")
local line2, pos2 = capture_prefilled_cmdline()
t.eq({ line2, pos2 }, { "PaletteProbe beta ", #"PaletteProbe beta " + 1 },
  "<CR> on a needs_args subcommand pre-fills ':PaletteProbe beta ' with cursor at end")

-- Verify typing the trailing argument in the handed-off cmdline executes cleanly.
local p2b = palette.open({
  subcommands = { PaletteProbe = { loaded = true, needs_args = { beta = true } } },
})
t.ok(vim.wait(2000, function() return p2b.input and p2b.input.win:buf_valid() end, 10),
  "palette reopens for trailing-argument execution test")
palette.confirm(p2b, custom_by_cmd["PaletteProbe beta"])
capture_prefilled_cmdline("my-custom-arg")
t.eq(_G.__palette_probe_ran, "beta my-custom-arg",
  "appending custom arguments in the handed-off cmdline runs the full command")

-- 3. <Tab> (edit_cmd) on a ready subcommand or <Cmd> keymap also hands off to `:`.
local p3 = palette.open()
t.ok(vim.wait(2000, function() return p3.input and p3.input.win:buf_valid() end, 10),
  "palette opens for <Tab> edit_cmd test")
local in_buf = p3.input.win.buf
local tab_map = vim.api.nvim_buf_call(in_buf, function() return vim.fn.maparg("<Tab>", "i", false, true) end)
t.eq(tab_map.desc, "Edit in command line", "<Tab> in palette input is mapped to Edit in command line")
palette.edit_cmd(p3, gs_keys["<Space>gl"])
local line3 = capture_prefilled_cmdline()
t.eq(line3, "Gitsigns blame_line ",
  "<Tab> on a <Cmd> keymap pre-fills its underlying Ex command into cmdline")

---------------------------------------------------------------------------
-- Visual-mode selection preservation (keymaps & range commands)
---------------------------------------------------------------------------

vim.cmd("enew!")
vim.bo.buftype = "nofile"
vim.bo.shiftwidth = 2
vim.bo.expandtab = true
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "one", "two", "three" })
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.api.nvim_feedkeys("Vj", "nx", false)
t.eq(vim.fn.mode(), "V", "entered linewise Visual mode across lines 1-2")

local pv = palette.open({
  subcommands = { PaletteProbe = { loaded = true, needs_args = { beta = true } } },
})
t.ok(vim.wait(2000, function() return pv.input and pv.input.win:buf_valid() end, 10),
  "palette opens from Visual mode")

local v_items = palette.finder(pv.opts, nil)
local v_indent, v_range_sub, v_norange_sub
for _, it in ipairs(v_items) do
  if it.kind == "keymap" and it.key == ">" then v_indent = it end
  if it.cmd == "PaletteProbe beta" then v_range_sub = it end
  if it.cmd == "Lazy load" then v_norange_sub = it end
end
t.ok(v_indent ~= nil and v_indent.visual == true, "Visual keymaps are collected when opened from Visual mode")
t.ok(v_range_sub ~= nil and v_range_sub.accepts_range == true, "range-capable subcommand carries accepts_range")
t.ok(v_norange_sub ~= nil and v_norange_sub.accepts_range == false, "non-range subcommand omits range")

-- Confirming Visual `>` reselects lines 1-2 via gv and indents only those lines.
palette.confirm(pv, v_indent)
settle(50)
vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "mx", false)
t.eq(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "  one", "  two", "three" },
  "Visual keymap confirmed from palette acts on the exact captured selection")

-- Range-capable subcommands receive '<,'> when handed off from Visual mode,
-- while non-range commands do not.
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.api.nvim_feedkeys("Vj", "nx", false)
local pv2 = palette.open({
  subcommands = { PaletteProbe = { loaded = true, needs_args = { beta = true } } },
})
t.ok(vim.wait(2000, function() return pv2.input and pv2.input.win:buf_valid() end, 10),
  "palette reopens from Visual mode for range cmdline test")
palette.confirm(pv2, v_range_sub)
local vline = capture_prefilled_cmdline()
t.eq(vline, "'<,'>PaletteProbe beta ",
  "range-capable subcommand pre-fills '<,'> prefix from Visual mode")

---------------------------------------------------------------------------
-- Prefix-blocking view safety (CodeDiff)
---------------------------------------------------------------------------

local blocked_buf = vim.api.nvim_create_buf(false, true)
vim.keymap.set("n", ";", "<Nop>", { buffer = blocked_buf, desc = "Disabled in CodeDiff", nowait = true })
vim.keymap.set("n", "s", "<Nop>", { buffer = blocked_buf, desc = "Disabled in CodeDiff", nowait = true })
vim.keymap.set("n", ",C", "<Nop>", { buffer = blocked_buf, desc = "[AI] Review feedback" })
local blocked_items = palette.finder({ _ctx = { buf = blocked_buf } }, nil)
local seen_blocked, seen_review = false, false
for _, it in ipairs(blocked_items) do
  if it.kind == "keymap" then
    if (it.desc or ""):find("^Disabled in ") or vim.startswith(it.key, ";") or vim.startswith(it.key, "s") then
      seen_blocked = true
    end
    if it.key == ",C" then seen_review = true end
  end
end
t.eq(seen_blocked, false, "Disabled-in-CodeDiff blockers and shadowed ;* / s* keys are excluded")
t.eq(seen_review, true, "view-local comma actions remain listed at the top")
vim.api.nvim_buf_delete(blocked_buf, { force = true })

pcall(vim.api.nvim_del_user_command, "PaletteProbe")
pcall(vim.api.nvim_del_user_command, "PaletteRequiredArg")

t.done()
