-- Files changed on disk reload in hidden buffers too. A language server reads
-- open buffers instead of the disk, so a stale hidden one kept reporting
-- declarations that had already moved to another file.
local t = dofile("tests/helper.lua")
local api = vim.api

local root = vim.fn.tempname() .. " autoread"
vim.fn.mkdir(root, "p")
local function open(name)
  local path = root .. "/" .. name
  vim.fn.writefile({ "old" }, path)
  vim.cmd.edit(vim.fn.fnameescape(path))
  return api.nvim_get_current_buf(), path
end
local function text(buf) return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n") end

local hidden, hidden_path = open("hidden.txt")
local modified, modified_path = open("modified.txt")
api.nvim_buf_set_lines(modified, 0, -1, false, { "mine" })
local deleted, deleted_path = open("deleted.txt")
local shown, shown_path = open("shown.txt")

-- An in-process server that keeps what the client says the document holds.
local document
local client = vim.lsp.start({
  name = "autoread_probe",
  cmd = function()
    local closing = false
    return {
      request = function(method, _, callback)
        callback(nil, method == "initialize" and { capabilities = { textDocumentSync = 1 } } or nil)
        return true, 1
      end,
      notify = function(method, params)
        if method == "textDocument/didOpen" then document = params.textDocument.text end
        if method == "textDocument/didChange" then document = params.contentChanges[1].text end
        return true
      end,
      is_closing = function() return closing end,
      terminate = function() closing = true end,
    }
  end,
}, { bufnr = hidden })
t.ok(client and vim.wait(1000, function() return document == "old\n" end), "the server opens the hidden buffer")

local notices = {}
local notify = vim.notify
vim.notify = function(message) notices[#notices + 1] = message end

-- Different sizes, so the check does not depend on the timestamp's resolution.
vim.fn.writefile({ "new", "hidden" }, hidden_path)
vim.fn.writefile({ "new", "theirs" }, modified_path)
vim.fn.delete(deleted_path)
api.nvim_exec_autocmds("CursorHold", { modeline = false })

t.ok(vim.wait(2000, function() return text(hidden) == "new\nhidden" end), "a hidden buffer reloads")
t.ok(vim.wait(2000, function() return document == "new\nhidden\n" end), "and its language server sees the new text")
t.eq(text(modified), "mine", "a hidden buffer with unsaved changes is kept")
t.eq(text(deleted), "old", "a hidden buffer whose file is gone is kept")
t.eq(#notices, 0, "hidden buffers reload without a notice")

vim.fn.writefile({ "new", "shown" }, shown_path)
vim.cmd("checktime")
t.eq(text(shown), "new\nshown", "a shown buffer reloads")
t.eq(#notices, 1, "and says so")

-- An agent edits while its terminal has the focus. The reload must not go
-- through that window: Nvim's temporary one would widen the terminal's grid
-- (tests/terminal_wrap_spec.lua catches the rewrap).
vim.cmd("vsplit")
local terminal = api.nvim_create_buf(false, true)
api.nvim_win_set_buf(0, terminal)
api.nvim_open_term(terminal, {})
local terminal_win = api.nvim_get_current_win()
local from
local on_reload = api.nvim_create_autocmd("FileChangedShellPost", {
  buffer = hidden,
  callback = function() from = vim.bo.buftype end,
})
vim.fn.writefile({ "new", "hidden", "again" }, hidden_path)
api.nvim_exec_autocmds("CursorHold", { modeline = false })
t.ok(vim.wait(2000, function() return text(hidden) == "new\nhidden\nagain" end),
  "a hidden buffer reloads while a terminal has the focus")
t.eq(from, "", "from a window that is not the terminal")
t.eq(api.nvim_get_current_win(), terminal_win, "and the terminal keeps the focus")
api.nvim_del_autocmd(on_reload)

vim.notify = notify
vim.lsp.get_client_by_id(client):stop(true)
api.nvim_buf_delete(modified, { force = true })
vim.fn.delete(root, "rf")
t.done()
