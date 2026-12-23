local M = {}
function M.setup(opts)
---@module "tillervim.config.autocmds"
---Auto commands and user commands for Neovim configuration
---
---Defines custom commands and automatic behaviors for improved workflow.
---Includes window management commands and performance optimizations.

-- API shortcuts for creating commands and autocommands
local cmd = vim.api.nvim_create_user_command
local autocmd = vim.api.nvim_create_autocmd
local augroup = vim.api.nvim_create_augroup

-- On macOS, keep Normal mode on the detected keyboard layout and restore the
-- previous input method in Insert and terminal-input modes.
if opts.input_method ~= false then require("editor_core.input_method").setup() end

-- ShaDa restores jumps before VimEnter. Startup splits can inherit them too.
if opts.clear_jumps_on_start then
  autocmd("VimEnter", {
    group = augroup("clear_jumps_on_start", { clear = true }),
    once = true,
    callback = function()
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        vim.api.nvim_win_call(win, vim.cmd.clearjumps)
      end
    end,
    desc = "Clear jump history in startup windows",
  })
end

--- Window Management Commands
--- Custom commands for efficient window handling

-- Close all windows except current one (useful for cleaning up splits)
cmd("WindowCloseOthers", function()
  require("editor_core.window").close_others()
end, { desc = "Close other windows" })

-- Close current window safely
cmd("WindowCloseCurrent", function()
  require("editor_core.window").close_current()
end, { desc = "Close window" })

-- Reach the editor area in one press from a sidebar or terminal, and return
-- to the window it came from on a second press
cmd("WindowFocusEditor", function()
  require("editor_core.window").focus_editor()
end, { desc = "Editor window (toggle back)" })

-- Track the editor window the cursor last occupied so WindowFocusEditor lands
-- on the file being worked on instead of a fixed slot in the layout.
-- WinLeave, not WinEnter: a window opened by `split` still shows a file buffer
-- when WinEnter fires and only becomes a terminal or sidebar afterwards, which
-- would record a window that is not an editor window at all.
autocmd("WinLeave", {
  group = augroup("track_editor_win", { clear = true }),
  callback = function()
    require("editor_core.window").track_editor_win()
  end,
})

--- The first tabpage stays a page you can edit in.
---
--- Scheduled: TabClosed fires while the layout is still being torn down, and
--- SessionLoadPost restores a whole tab layout at once, so the check has to run
--- after either has settled. Both are the only ways the first page stops being
--- an editing page -- nothing *opens* as tabpage 1, since `tab split` inserts
--- after the current one.
autocmd({ "TabClosed", "SessionLoadPost" }, {
  group = augroup("protect_first_tab", { clear = true }),
  callback = function()
    vim.schedule(function()
      require("editor_core.window").protect_first_tab()
    end)
  end,
})

-- Optimize terminal buffer settings for TUI apps (for example coding agents)
-- Disables line numbers and scrolloff to prevent rendering glitches, and
-- clamps downward scrolling at the bottom of the terminal screen.
local term_group = augroup("terminal_ui_fix", { clear = true })
autocmd("TermOpen", {
  group = term_group,
  callback = function(event)
    vim.opt_local.number = false
    vim.opt_local.relativenumber = false
    vim.opt_local.scrolloff = 0
    vim.opt_local.sidescrolloff = 0
    vim.opt_local.signcolumn = "no"
    require("editor_core.terminal").attach_scroll_clamp(event.buf)

    -- Terminal-only actions join the comma menu. Plain keys also survive
    -- outer tmux sessions where Ctrl-digit encodings are lost. Leave terminal
    -- input untouched: use <C-\><C-n> before choosing a numbered terminal.
    for n = 1, 9 do
      vim.keymap.set("n", "<localleader>" .. n, function()
        require("editor_core.terminal").focus(n)
      end, { buffer = event.buf, desc = "Terminal " .. n })
    end
  end,
})

autocmd("WinScrolled", {
  group = term_group,
  callback = function()
    local term = require("editor_core.terminal")
    for win_str in pairs(vim.v.event) do
      local win = tonumber(win_str)
      if win then term.clamp_scroll(win) end
    end
  end,
  desc = "Clamp terminal windows so scrolling stops at the bottom row",
})

-- Highlight on yank (brief flash after copying)
autocmd("TextYankPost", {
  group = augroup("highlight_yank", { clear = true }),
  callback = function()
    if opts.highlight_yank ~= false then vim.hl.on_yank() end
  end,
})

-- A terminal buffer has one line per grid row, so a yank across a row the
-- terminal wrapped copied a newline the program never printed. This runs
-- before yanky's handler (it loads later, on its first key), so the yank ring
-- records the joined text as well.
autocmd("TextYankPost", {
  group = augroup("terminal_unwrap_yank", { clear = true }),
  callback = function(event)
    if vim.bo[event.buf].buftype == "terminal" then require("editor_core.terminal_text").unwrap_yank(event.buf) end
  end,
})

-- Restore cursor position when reopening a file
autocmd("BufReadPost", {
  group = augroup("restore_cursor", { clear = true }),
  callback = function(event)
    if opts.restore_cursor == false then return end
    local exclude = { "gitcommit" }
    local buf = event.buf
    if vim.tbl_contains(exclude, vim.bo[buf].filetype) or vim.b[buf].lazyvim_last_loc then
      return
    end
    vim.b[buf].lazyvim_last_loc = true
    local mark = vim.api.nvim_buf_get_mark(buf, '"')
    local lcount = vim.api.nvim_buf_line_count(buf)
    if mark[1] > 0 and mark[1] <= lcount then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
})

-- Close some filetypes with <q>
autocmd("FileType", {
  group = augroup("close_with_q", { clear = true }),
  pattern = {
    "help", "qf", "query", "checkhealth", "neotest-output",
    "neotest-summary", "neotest-output-panel", "gitsigns-blame",
  },
  callback = function(event)
    vim.bo[event.buf].buflisted = false
    vim.keymap.set("n", "q", "<cmd>close<cr>", {
      buffer = event.buf,
      silent = true,
      desc = "Close window",
    })
  end,
})

-- Auto reload files when changed externally.
-- `autoread` alone never polls the disk -- nvim only stats the file when one of
-- these events fires. FocusGained/TermClose/TermLeave (the LazyVim default) all
-- assume you leave and come back. They never fire when an agent edits the file
-- while you sit in the same nvim reading it -- e.g. a coding agent running in a
-- terminal buffer in a neighbouring split: nvim never loses OS focus, the
-- terminal is never closed, and terminal mode is never left.
-- BufEnter covers switching back to the buffer; CursorHold covers staying in it
-- (fires `updatetime` ms after the cursor stops -- 300ms here).
--
-- A bare `:checktime` checks only buffers shown in a window. A hidden one stays
-- open in its language server, which trusts the editor's text over the disk: a
-- declaration an agent moved out of a hidden file is still there for the server
-- and reported as a duplicate. So hidden buffers are checked by number.
-- Modified ones are left alone (that check would prompt about a buffer nobody
-- is looking at; showing it asks then), and so are deleted files.
local function check_hidden_buffers()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and #vim.fn.win_findbuf(buf) == 0
      and vim.bo[buf].buftype == "" and not vim.bo[buf].modified then
      local autoread = vim.bo[buf].autoread
      if autoread == nil then autoread = vim.go.autoread end
      local name = vim.api.nvim_buf_get_name(buf)
      if autoread and name ~= "" and vim.uv.fs_stat(name) then
        pcall(vim.cmd.checktime, buf)
      end
    end
  end
end

-- Nvim visits a hidden buffer, even to read an option, through a temporary
-- window that first shows the current buffer at full width. Were that a
-- terminal, its grid would widen and rewrap under the agent running in it. So
-- the check runs from a window that is not one; a tabpage with none waits.
local function reload_hidden_buffers()
  if vim.fn.mode() == "c" or vim.fn.getcmdwintype() ~= "" then return end
  local wins = vim.api.nvim_tabpage_list_wins(0)
  table.insert(wins, 1, vim.api.nvim_get_current_win())
  for _, win in ipairs(wins) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].buftype ~= "terminal" then
      return vim.api.nvim_win_call(win, check_hidden_buffers)
    end
  end
end

local hidden_check_pending = false
autocmd({
  "FocusGained", "TermClose", "TermLeave",
  "BufEnter", "CursorHold", "CursorHoldI",
}, {
  group = augroup("checktime", { clear = true }),
  callback = function()
    if opts.autoread == false then return end
    -- Running checktime while the command line is open interrupts input.
    if vim.fn.mode() == "c" then return end

    -- The command-line window (`q:`) needs its own test: `:help cmdline.txt`
    -- says "Vim will be in Normal mode when the editor is opened", so mode()
    -- reports "n" there and the check above lets it through. `checktime` is
    -- forbidden in that window, and with updatetime at 300ms an unguarded
    -- CursorHold raises E11 several times a second.
    if vim.fn.getcmdwintype() ~= "" then return end

    -- Best effort: textlock refuses it as well (E565), and a poll that fires
    -- again within `updatetime` has nothing to say about a skipped turn.
    pcall(vim.cmd, "checktime")

    -- Outside this autocommand, or the reload's own events would not fire.
    if hidden_check_pending then return end
    hidden_check_pending = true
    vim.schedule(function()
      hidden_check_pending = false
      reload_hidden_buffers()
    end)
  end,
})

-- Reloading is otherwise silent, which is worse than not reloading: you keep
-- reading what you believe is the old content. Say so, for a buffer on screen;
-- an agent's edit across many hidden files needs no notice for each.
autocmd("FileChangedShellPost", {
  group = augroup("checktime", { clear = false }),
  callback = function(event)
    if #vim.fn.win_findbuf(event.buf) == 0 then return end
    vim.notify("File changed on disk -- buffer reloaded", vim.log.levels.WARN)
  end,
})

-- Resize splits when window is resized (respects winfixwidth/winfixheight)
autocmd("VimResized", {
  group = augroup("resize_splits", { clear = true }),
  callback = function()
    -- Equalize every tab WITHOUT physically switching into it. nvim_win_call is
    -- a lightweight context switch that runs `wincmd =` against the target tab
    -- without firing the Tab/Win Enter/Leave autocmd cascade that `:tabnext`
    -- would on every resize.
    local win_util = require("editor_core.window")
    for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
      local wins = vim.api.nvim_tabpage_list_wins(tab)
      if wins[1] then
        vim.api.nvim_win_call(wins[1], function()
          win_util.equalize_respecting_fixed()
        end)
      end
    end
  end,
})

-- Wrap and spell check in text filetypes
autocmd("FileType", {
  group = augroup("wrap_spell", { clear = true }),
  pattern = { "text", "plaintex", "typst", "gitcommit", "markdown" },
  callback = function()
    vim.opt_local.wrap = true
    vim.opt_local.spell = true
  end,
})

-- Auto create parent directories when saving a file
autocmd("BufWritePre", {
  group = augroup("auto_create_dir", { clear = true }),
  callback = function(event)
    if event.match:match("^%w%w+:[\\/][\\/]") then
      return
    end
    local file = vim.uv.fs_realpath(event.match) or event.match
    vim.fn.mkdir(vim.fn.fnamemodify(file, ":p:h"), "p")
  end,
})

end
return M
