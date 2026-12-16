local t = dofile("tests/helper.lua")
local preview = require("tillervim.util.markdown_preview")

-- A stand-in `gh` and a browser function that opens nothing: no file reaches
-- GitHub and no browser tab opens. `api` answers as the network would;
-- `markdown-preview` records its arguments and stays up like the real server.
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local calls, offline = dir .. "/calls", dir .. "/offline"
vim.fn.writefile({
  "#!/bin/sh",
  ('if [ "$1" = api ]; then [ -e %s ] && exit 1; exit 0; fi'):format(vim.fn.shellescape(offline)),
  ('echo "$@" >> %s'):format(vim.fn.shellescape(calls)),
  "exec sleep 30",
}, dir .. "/gh")
vim.fn.setfperm(dir .. "/gh", "rwx------")
local saved_path = vim.env.PATH
vim.env.PATH = dir .. ":" .. saved_path
vim.cmd([[function! TestNoBrowser(url)
  let g:test_preview_url = a:url
endfunction]])
vim.g.mkdp_browserfunc = "TestNoBrowser"

local notices = {}
local notify = vim.notify
vim.notify = function(msg) notices[#notices + 1] = msg end
local function said(text)
  return vim.iter(notices):any(function(msg) return msg:find(text, 1, true) ~= nil end)
end
local function renderer() return (preview.active() or {}).renderer end
local function wait_for(name)
  return vim.wait(5000, function() return renderer() == name end, 10)
end
-- mkdp's server raises when it is stopped before it has served its page.
local function wait_for_local()
  vim.g.test_preview_url = nil
  return function()
    return vim.wait(10000, function() return renderer() == "local" and vim.g.test_preview_url ~= nil end, 10)
  end
end
-- mkdp stops its server asynchronously, and the exit of the old one resets the
-- channel of a server started before it: wait for the process itself.
local function local_stopped()
  return vim.wait(5000, function()
    return not vim.iter(vim.api.nvim_list_chans()):any(function(chan)
      return chan.stream == "job" and tostring((chan.argv or {})[1]):find("markdown-preview", 1, true) ~= nil
    end)
  end, 10)
end
local function press() vim.api.nvim_feedkeys(vim.keycode("<localleader>p"), "mx", false) end

local file = vim.fn.resolve(dir) .. "/note.md"
vim.fn.writefile({ "# Note", "", "The **principle-<title>** skill." }, file)
vim.cmd.edit(vim.fn.fnameescape(file))
t.eq(vim.fn.maparg(vim.g.maplocalleader .. "p", "n", false, true).desc, "Toggle Markdown preview",
  "Markdown buffers map the preview toggle")

press()
t.ok(wait_for("github"), "a reachable API previews through GitHub's renderer")
t.eq(preview.active().file, file, "which is given the saved file")
t.ok(vim.wait(2000, function() return vim.fn.filereadable(calls) == 1 end, 10), "gh markdown-preview is started")
t.eq(vim.fn.readfile(calls), { "markdown-preview " .. file }, "once, for that file")
t.eq(vim.g.test_preview_url, nil, "and the local renderer stays out of it")

press()
t.eq(preview.active(), nil, "the same key stops the preview")

vim.fn.writefile({}, offline)
local shown = wait_for_local()
press()
t.ok(shown(), "an unreachable API falls back to the local renderer")
t.ok(said("GitHub API is not reachable"), "and says why")
t.eq(#vim.fn.readfile(calls), 1, "without starting gh markdown-preview")
press()
t.eq(preview.active(), nil, "the same key stops the local preview")
t.ok(local_stopped(), "and its server")
vim.fn.delete(offline)

vim.g.markdown_preview_github = false
notices = {}
shown = wait_for_local()
preview.open()
t.ok(shown(), "vim.g.markdown_preview_github = false keeps the preview local")
t.eq(#notices, 0, "which is a choice, not a fallback worth a notice")
vim.cmd.enew()

vim.bo.filetype = "markdown"
shown = wait_for_local()
preview.open()
t.ok(shown(), "a buffer with no file is previewed locally, on the page already open")
vim.g.markdown_preview_github = nil
vim.bo.modified = false

vim.cmd.edit(vim.fn.fnameescape(file))
preview.open()
t.ok(wait_for("github"), "GitHub's renderer takes over from the local one")
t.ok(local_stopped(), "whose server is stopped")
local other = vim.fn.resolve(dir) .. "/other.md"
vim.fn.writefile({ "# Other" }, other)
vim.cmd.edit(vim.fn.fnameescape(other))
preview.open()
t.ok(vim.wait(5000, function() return (preview.active() or {}).file == other end, 10),
  "opening another file replaces the running preview")
preview.stop()
t.eq(vim.trim(vim.fn.system({ "pgrep", "-f", dir .. "/gh" })), "", "stopping leaves no preview server behind")

vim.notify = notify
vim.env.PATH = saved_path
vim.fn.delete(dir, "rf")
t.done()
