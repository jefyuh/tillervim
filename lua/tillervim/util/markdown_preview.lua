-- One browser preview for Markdown, rendered by GitHub when it can be.
--
-- `gh markdown-preview` (the yusukebe/gh-markdown-preview gh extension) shows a
-- file exactly as github.com does. markdown-preview.nvim renders locally and
-- passes raw HTML straight to the browser, so a bare `<title>` in prose
-- swallows the rest of the page there. GitHub's renderer posts the saved file
-- to GitHub's API, so the local renderer takes over when the API cannot be
-- reached, the buffer has no file, or `vim.g.markdown_preview_github` is false.
--
-- Requiring this module starts nothing.
local M = {}

-- At most one preview: { job, file } for GitHub, { local_buf } for mkdp,
-- { checking } while the API check is in flight.
local state = {}

local function stop_github()
  if state.job then vim.fn.jobstop(state.job) end
  state.job, state.file, state.checking = nil, nil, nil
end

local function stop_local()
  if state.local_buf and vim.api.nvim_buf_is_valid(state.local_buf) then
    vim.api.nvim_buf_call(state.local_buf, function() pcall(vim.cmd, "MarkdownPreviewStop") end)
  end
  state.local_buf = nil
end

local function start_local(buf, reason)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.api.nvim_buf_call(buf, function()
    -- Buffer-local command, so absent for a filetype mkdp does not claim.
    if vim.fn.exists(":MarkdownPreview") ~= 2 then
      vim.notify(("MarkdownPreview is not available for filetype %q (not in g:mkdp_filetypes)")
        :format(vim.bo.filetype), vim.log.levels.WARN)
      return
    end
    if reason then vim.notify(reason .. "; using the local Markdown preview") end
    vim.cmd("MarkdownPreview")
    state.local_buf = buf
  end)
end

local function start_github(buf, file)
  stop_local()
  local job
  job = vim.fn.jobstart({ "gh", "markdown-preview", file }, {
    on_exit = function(_, code)
      if state.job ~= job then return end -- stopped on purpose
      state.job, state.file = nil, nil
      if code ~= 0 then
        vim.schedule(function() start_local(buf, "gh markdown-preview exited with code " .. code) end)
      end
    end,
  })
  if job <= 0 then return start_local(buf, "Could not start gh markdown-preview") end
  state.job, state.file = job, file
end

--- Which renderer is showing which buffer or file, for callers and tests.
---@return { renderer: "github"|"local", file?: string, buf?: integer }|nil
function M.active()
  if state.job then return { renderer = "github", file = state.file } end
  if state.local_buf then return { renderer = "local", buf = state.local_buf } end
end

--- Stop the running preview, whichever renderer owns it.
function M.stop()
  stop_github()
  stop_local()
end

--- Preview `buf`, replacing any running preview.
---@param buf? integer
function M.open(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  -- A running local preview is left alone until GitHub takes over: mkdp
  -- re-points its page at the new buffer, and loses a restart that follows its
  -- own stop too closely.
  stop_github()
  local file = vim.api.nvim_buf_get_name(buf)
  if vim.g.markdown_preview_github == false then return start_local(buf) end
  -- GitHub renders the file on disk; a buffer without one only exists here.
  if file == "" or vim.fn.filereadable(file) == 0 then return start_local(buf) end
  if vim.fn.executable("gh") == 0 then return start_local(buf, "gh is not installed") end
  local check = {}
  state.checking = check
  -- Reachability and authentication in one call that costs no rate limit.
  vim.system({ "gh", "api", "rate_limit", "--silent" }, { timeout = 3000 }, vim.schedule_wrap(function(result)
    if state.checking ~= check then return end -- stopped or replaced meanwhile
    state.checking = nil
    if result.code == 0 then
      start_github(buf, file)
    else
      start_local(buf, "GitHub API is not reachable")
    end
  end))
end

--- Stop the preview of the current buffer, or preview it.
function M.toggle()
  local buf = vim.api.nvim_get_current_buf()
  local mine = state.checking ~= nil or state.local_buf == buf
    or (state.job ~= nil and state.file == vim.api.nvim_buf_get_name(buf))
  if mine then M.stop() else M.open(buf) end
end

return M
