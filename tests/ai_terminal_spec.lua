-- Guards the agent panel's input rules (local-plugin/agent-workbench.nvim/lua/agent_workbench/terminal.lua).
--
-- Both were silent losses rather than errors, which is why they survived so
-- long: a click inside the panel left Terminal-mode, so returning to the window
-- manager and clicking back put the panel in Normal mode; and a quick double
-- Esc -- the agents' own "go back a message" -- was eaten by Snacks'
-- `term_normal` double-tap unless disabled and guarded buffer-locally.
local t = dofile("tests/helper.lua")

local config = require("agent_workbench.state")
local ai_term = require("agent_workbench.terminal")

-- tmux is an optional renderer. Disabled wrappers and a missing executable
-- must both preserve the direct argv, even when the other condition allows it.
do
  local options = require("agent_workbench.options")
  local codex = require("agent_workbench.backend.codex")
  local cli = require("agent_workbench.backend.cli")
  local argv = { "offline-agent", "path with spaces", "日本語" }
  local restore = options._patch({ native = { codex = { wrap_tmux = false }, antigravity = { wrap_tmux = false } } })
  t.eq(codex._terminal_command(argv), argv, "disabled Codex wrapper preserves direct argv")
  t.eq(cli._terminal_command("antigravity", argv), argv, "disabled Antigravity wrapper preserves direct argv")
  restore()
  restore = options._patch({ native = { codex = { wrap_tmux = true }, antigravity = { wrap_tmux = true } } })
  local executable = vim.fn.executable
  vim.fn.executable = function(name) return name == "tmux" and 0 or executable(name) end
  t.eq(codex._terminal_command(argv), argv, "Codex runs directly when tmux is missing")
  t.eq(cli._terminal_command("antigravity", argv), argv, "Antigravity runs directly when tmux is missing")
  vim.fn.executable = executable
  t.eq(cli._terminal_command("claude", argv), argv, "Claude runs directly regardless of tmux availability")
  restore()
end

-- A stand-in for the real CLI: identity is decided by the command's basename,
-- so a script named after the provider is indistinguishable from the agent as
-- far as ai.state.is_native_command is concerned -- and it will not try to
-- reach the network or a real session.
local bin = vim.fn.tempname() .. "/" .. config.agents[config.agent_names()[1]].command
vim.fn.mkdir(vim.fn.fnamemodify(bin, ":h"), "p")
vim.fn.writefile({ "#!/bin/sh", "exec cat" }, bin)
vim.fn.setfperm(bin, "rwx------")

---@param cmd string[]
---@return integer buf
local function open_panel(cmd)
  local term = require("snacks").terminal.open(cmd, {
    auto_insert = true,
    start_insert = true,
    win = { position = "right", width = 0.4, keys = { term_normal = false },
      on_buf = function(win)
        vim.b[win.buf].agent_workbench = { id = "native:codex", kind = "codex", cmd = cmd, cwd = vim.fn.getcwd() }
      end,
    },
  })
  vim.wait(2000, function() return vim.bo[term.buf].buftype == "terminal" end)
  return term.buf
end

---tmux leaves its socket file behind when a server exits, so a spec that
---started one removes the file too, or every run adds one to /tmp/tmux-*/.
---@param socket string
local function remove_socket(socket)
  local dir = (vim.env.TMUX_TMPDIR and vim.env.TMUX_TMPDIR ~= "") and vim.env.TMUX_TMPDIR or "/tmp"
  for _, path in ipairs(vim.fn.glob(dir .. "/tmux-*/" .. socket, false, true)) do
    vim.fn.delete(path)
  end
end

---Is `lhs` mapped in Terminal-mode, and is that mapping buffer-local?
local function buffer_local(lhs)
  local m = vim.fn.maparg(lhs, "t", false, true)
  return next(m) ~= nil and m.buffer == 1
end

---The same question for Normal mode, where the scrollback forwarding lives.
local function buffer_local_n(lhs)
  local m = vim.fn.maparg(lhs, "n", false, true)
  return next(m) ~= nil and m.buffer == 1
end

-- Unwrapped panel: Nvim itself sees the click, so it needs the guard.
local plain = open_panel({ bin })
t.ok(ai_term.is_agent_buf(plain), "the fake agent reads as an agent buffer")
t.eq(vim.fn.maparg("<Esc>", "t", false, true).buffer, 1,
  "Esc is buffer-local on the panel, so it reaches the agent without waiting on prefixes")
t.ok(buffer_local("<LeftMouse>"),
  "an unwrapped panel guards the mouse, so a click inside it keeps Terminal-mode")
t.ok(buffer_local("<ScrollWheelDown>"),
  "an unwrapped inline panel swallows Terminal-mode wheel-down at the live bottom")
t.ok(not buffer_local_n("<PageUp>"),
  "an unwrapped panel leaves scrolling to Nvim, which owns the scrollback there")

-- Builtin <C-\><C-n> leaves Terminal-mode; distribution defaults install no
-- extra Terminal-mode exit aliases (<Esc><Esc>, jk, <C-]>, <C-\>).
for _, lhs in ipairs({ "<Esc><Esc>", "jk", "<C-]>", "<C-\\>" }) do
  t.eq(vim.fn.maparg(lhs, "t", false, true), {}, lhs .. " is unmapped in Terminal-mode by default")
end

-- Wrapped panel: tmux turns mouse reporting on, Nvim forwards the click and
-- never leaves Terminal-mode on its own. Mapping there would take the click
-- away from tmux's copy-mode instead of fixing anything.
if vim.fn.executable("tmux") == 1 then
  local wrapped = open_panel({
    "tmux", "-f", "/dev/null", "-L", "nvim-spec-" .. vim.fn.getpid(),
    "set-option", "-g", "mouse", "on", ";",
    "new-session", "-A", "-s", "main", bin,
  })
  t.eq(vim.fn.maparg("<Esc>", "t", false, true).buffer, 1,
    "a wrapped panel still passes Esc through to the agent")
  t.ok(not buffer_local("<LeftMouse>"), "a wrapped panel leaves the mouse to tmux")
  -- Nvim's scrollback is one composed screenful when tmux owns the history, so
  -- a scroll from terminal-Normal mode has to go into the pane instead.
  for _, lhs in ipairs({ "<PageUp>", "<PageDown>", "<ScrollWheelUp>", "<C-u>", "<C-d>" }) do
    t.ok(buffer_local_n(lhs), "a wrapped panel forwards " .. lhs .. " into tmux history")
  end

  local socket = "nvim-spec-" .. vim.fn.getpid()
  local tmux = function(...)
    local command = { "tmux", "-L", socket }
    vim.list_extend(command, { ... })
    return vim.system(command, { text = true }):wait()
  end
  local pane_in_mode = function()
    return vim.trim(tmux("display-message", "-p", "-t", "main:", "#{pane_in_mode}").stdout or "")
  end

  -- The session answers before its pane does: on tmux 3.4 (CI) copy-mode
  -- failed and #{pane_in_mode} was empty for ~25 ms after #{session_name}
  -- was there. Wait for the pane, and the client, the next steps use.
  t.ok(vim.wait(2000, function()
    return pane_in_mode() == "0" and vim.trim(tmux("list-clients", "-t", "main").stdout or "") ~= ""
  end, 10), "the wrapped tmux server is ready")
  t.eq(tmux("copy-mode", "-u", "-t", "main:").code, 0,
    "the wrapped panel can enter tmux copy-mode")
  t.eq(pane_in_mode(), "1", "tmux reports that scrollback is active")
  vim.b[wrapped].ai_preserve_scrollback_once = true
  vim.api.nvim_exec_autocmds("TermEnter", { buffer = wrapped, modeline = false })
  t.eq(pane_in_mode(), "1", "the scroll-forwarding TermEnter preserves copy-mode once")
  vim.api.nvim_exec_autocmds("TermEnter", { buffer = wrapped, modeline = false })
  t.ok(vim.wait(1000, function() return pane_in_mode() == "0" end, 10),
    "manually resuming terminal input returns tmux to the live bottom")
  vim.fn.jobstop(vim.bo[wrapped].channel)
  -- jobstop only detaches the client; the server and its cat pane would
  -- outlive the run otherwise (39 of them had piled up under /tmp/tmux-*/).
  tmux("kill-server")
  remove_socket(socket)
end

-- The native Codex wrapper preserves modified Enter through tmux's CSI u
-- forwarding, independently of the host's editable provider declarations.
local restore_codex_wrap = require("agent_workbench.options")._patch({ native = { codex = { wrap_tmux = true } } })
if vim.fn.executable("tmux") == 1 then
  local joined = table.concat(require("agent_workbench.backend.codex")._terminal_command({ "codex" }), " ")
  t.ok(joined:find("extended-keys always", 1, true), "Codex preserves modified Enter")
  t.ok(joined:find("extended-keys-format csi-u", 1, true), "tmux emits CSI u for Codex")
end

-- A failing agent must not take its own error message down with it. The tmux
-- wrapper's teardown reports success to nvim whatever the pane's command did,
-- so without the launcher a startup failure is indistinguishable from a clean
-- exit and Snacks just closes the panel.
local runner = require("agent_workbench.backend.launch").runner()
t.eq(vim.fn.executable(runner), 1, "local-plugin/agent-workbench.nvim/scripts/agent-run is present and executable")

-- The script itself: a clean exit passes straight through, a failure reports
-- the status and says why the panel is still there.
t.eq(vim.fn.system({ runner, "sh", "-c", "exit 0" }) == "" and vim.v.shell_error, 0,
  "a clean exit passes through untouched")
local failed = vim.fn.system({ runner, "sh", "-c", "echo boom; exit 7" })
t.eq(vim.v.shell_error, 7, "a failure keeps the agent's own exit status")
t.ok(failed:find("boom", 1, true) ~= nil, "and keeps the agent's own output")
t.ok(failed:find("exited with status 7", 1, true) ~= nil, "and names the status")

-- Both wrappers have to route the pane through it.
if vim.fn.executable("tmux") == 1 then
  local cmd = require("agent_workbench.backend.codex")._terminal_command({ "codex" })
  local at = vim.fn.index(cmd, runner)
  t.ok(at >= 0, "the Codex wrapper runs the pane through agent-run")
  t.eq(cmd[at + 2], "codex", "with the agent command right after it")
end
-- Teardown. Quitting Nvim used to leave behind whatever the agent had spawned
-- into its own process group -- tmux only signals the pane's own process, and
-- the kernel's hangup only its session leader -- so a Codex exec_command dev
-- server outlived its Nvim by three days with ppid 1. The wrapper's
-- client-detached hook now runs local-plugin/agent-workbench.nvim/scripts/agent-teardown, which records the
-- pane's process tree before the server goes and sweeps the survivors after.
-- destroy-unattached has to be off for that hook to run at all: with it on, the
-- server was gone before the hook fired (measured).
local teardown = require("agent_workbench.backend.launch").teardown()
t.eq(vim.fn.executable(teardown), 1, "local-plugin/agent-workbench.nvim/scripts/agent-teardown is present and executable")

if vim.fn.executable("tmux") == 1 then
  local cmd = require("agent_workbench.backend.codex")._terminal_command({ "codex" })
  local joined = table.concat(cmd, " ")
  t.ok(joined:find("destroy-unattached off", 1, true) ~= nil,
    "the Codex wrapper keeps the session until its client-detached hook has run")
  t.eq(cmd[#cmd - 1], "client-detached", "the Codex wrapper ends with the client-detached hook")
  t.ok(teardown ~= "" and cmd[#cmd]:find(teardown, 1, true) ~= nil
    and cmd[#cmd]:find("kill-server", 1, true) ~= nil,
    "and that hook runs agent-teardown, falling back to kill-server")
end
restore_codex_wrap()
-- The script itself, against a throwaway server shaped like a real pane: the
-- real launcher (agent-run) -> an agent stand-in -> the agent's children, two
-- of them in process groups of their own. One child is the leak shape (UC-1);
-- the other names an ignore-listed daemon and must be left alone (UC-R3). The
-- agent's argv -- and so the launcher's -- carries ignore-listed words too, as
-- a plugin path can, and that must not exempt the tree: the ignore list only
-- starts at the agent's children. The stand-in keeps its `&` list so no shell
-- exec-optimises a level away; agent-run never does, it checks the status.
if teardown ~= "" and vim.fn.executable("tmux") == 1 and vim.fn.executable("perl") == 1 then
  local sock = "nvim-spec-teardown-" .. vim.fn.getpid()
  local orphan = "nvim-spec-orphan-" .. vim.fn.getpid()
  local keep = "nvim-spec-crashpad_handler-" .. vim.fn.getpid()
  local children = table.concat({
    "perl -e 'setpgrp(0,0); sleep 300' " .. orphan .. " &",
    "perl -e 'setpgrp(0,0); sleep 300' " .. keep .. " &",
    "sleep 300",
  }, " ")
  local function alive(tag) return vim.fn.system({ "pgrep", "-f", tag }) ~= "" end
  vim.fn.system({ "tmux", "-f", "/dev/null", "-L", sock, "new-session", "-d", "-s", "main",
    runner, "sh", "-c", children, "--plugin-dir", "/x/gradle/emulator/" })
  vim.wait(2000, function() return alive(orphan) and alive(keep) end, 100)
  t.ok(alive(orphan) and alive(keep), "the stand-in tree is up before teardown")

  -- The default form returns at once and does the work detached (a hook's job
  -- dies with the server); --wait is the watchdog's synchronous form.
  vim.fn.system({ teardown, "--wait", sock })
  t.eq(vim.v.shell_error, 0, "agent-teardown --wait exits 0")
  vim.fn.system({ "tmux", "-L", sock, "list-sessions" })
  t.ok(vim.v.shell_error ~= 0, "the tmux server is gone")
  t.ok(not alive(orphan), "the own-process-group child went with it (UC-1)")
  t.ok(alive(keep), "an ignore-listed process under the pane was left alone (UC-R3)")
  vim.fn.system({ "pkill", "-f", keep })

  -- A server that is already gone is a no-op, not an error (UC-3).
  vim.fn.system({ teardown, sock })
  t.eq(vim.v.shell_error, 0, "agent-teardown on a dead server is a quiet no-op")
  remove_socket(sock)
end

-- Metadata from the provider, rather than Snacks' command guesses, owns identity.
vim.b[plain].snacks_terminal = nil
t.eq(ai_term.agent_of(plain), "codex", "agent identity survives removing Snacks metadata")
t.eq(require("agent_workbench").session_of_buffer(plain).kind, "codex", "host UI uses the same public identity")

-- Alternate-screen TUIs (Antigravity's default altScreenMode, OpenCode) enable
-- mouse reporting themselves, so clicks must pass through instead of being
-- swallowed by keep_terminal_mode_on_click; inline Antigravity (args = {})
-- still gets the click guard.
do
  local defaults = require("agent_workbench").options().native.antigravity
  t.eq(defaults.args, { "--settings", '{"altScreenMode":"always","pickerGrouping":"grouped"}' },
    "Antigravity defaults to session-only altScreenMode and workspace-grouped /resume")
  if vim.fn.executable("tmux") == 1 then
    local restore_wrap = require("agent_workbench.options")._patch({ native = { antigravity = { wrap_tmux = true } } })
    local cli = require("agent_workbench.backend.cli")
    local agy_cmd = cli._terminal_command("antigravity", { "agy", "--settings", '{"altScreenMode":"always"}' })
    local agy_joined = table.concat(agy_cmd, " ")
    local at = vim.fn.index(agy_cmd, runner)
    t.ok(at >= 0 and agy_cmd[at + 2] == "agy", "Antigravity tmux wrapper runs agy through agent-run")
    t.ok(agy_joined:find("antigravity-nvim-" .. vim.fn.getpid(), 1, true) ~= nil,
      "Antigravity uses its own per-Nvim tmux socket")
    t.ok(agy_joined:find("escape-time 0", 1, true) ~= nil
      and agy_joined:find("extended-keys always", 1, true) ~= nil
      and agy_joined:find("extended-keys-format csi-u", 1, true) ~= nil,
      "Antigravity tmux wrapper preserves zero-delay Esc and CSI u modified Enter")
    t.ok(agy_joined:find("bind-key -T root WheelUpPane copy-mode", 1, true) == nil,
      "Antigravity altScreenMode leaves WheelUpPane unbound so mouse wheel reaches agy's own viewport")
    t.ok(agy_joined:find("destroy-unattached off", 1, true) ~= nil and agy_cmd[#agy_cmd - 1] == "client-detached",
      "Antigravity tmux wrapper installs the client-detached teardown hook")

    local inline_cmd = table.concat(cli._terminal_command("antigravity", { "agy" }), " ")
    t.ok(inline_cmd:find("bind-key -T root WheelUpPane copy-mode -e", 1, true) ~= nil,
      "inline Antigravity (without altScreenMode) binds WheelUpPane to tmux copy-mode")

    local restore = require("agent_workbench.options")._patch({ native = { antigravity = { wrap_tmux = false } } })
    local unwrapped = cli._terminal_command("antigravity", { "agy", "--settings", '{"altScreenMode":"always"}' })
    restore()
    t.eq(unwrapped, { "agy", "--settings", '{"altScreenMode":"always"}' },
      "native.antigravity.wrap_tmux = false bypasses the tmux wrapper")
    restore_wrap()
  end

  local prev = config.agents.antigravity
  config._set_providers({
    { name = "codex", label = "Codex", tui = { kind = "codex" } },
    { name = "antigravity", label = "Antigravity", tui = { kind = "antigravity" } },
    { name = "opencode", label = "OpenCode", tui = { kind = "opencode" } },
  })
  local function open_kind(kind, cmd)
    local term = require("snacks").terminal.open({ bin }, {
      auto_insert = true,
      start_insert = true,
      win = { position = "right", width = 0.4, keys = { term_normal = false },
        on_buf = function(win)
          vim.b[win.buf].agent_workbench = { id = "native:" .. kind, kind = kind, cmd = cmd, cwd = vim.fn.getcwd() }
        end,
      },
    })
    vim.wait(2000, function() return vim.bo[term.buf].buftype == "terminal" end)
    return term.buf
  end

  local agy_alt = open_kind("antigravity", { "agy", "--settings", '{"altScreenMode":"always"}' })
  t.eq(vim.fn.maparg("<Esc>", "t", false, true).buffer, 1, "Antigravity altscreen still passes Esc through")
  t.ok(not buffer_local("<LeftMouse>"), "Antigravity altscreen leaves mouse clicks to the TUI")
  t.ok(not buffer_local("<ScrollWheelDown>"), "Antigravity altscreen leaves wheel-down to the TUI")

  local agy_wrapped = open_kind("antigravity", {
    "tmux", "-L", "agy-spec-unused", "new-session", "agy", "--settings", '{"altScreenMode":"always"}',
  })
  t.ok(not buffer_local("<LeftMouse>"), "tmux-wrapped Antigravity altscreen leaves mouse clicks to tmux/TUI")
  t.ok(buffer_local_n("<PageUp>"), "tmux-wrapped Antigravity forwards terminal-Normal PageUp into the pane")

  local agy_inline = open_kind("antigravity", { "agy" })
  t.ok(buffer_local("<LeftMouse>"), "inline Antigravity (args = {}) keeps the click guard")
  t.ok(buffer_local("<ScrollWheelDown>"), "inline Antigravity keeps the wheel-down bottom guard")

  local oc = open_kind("opencode", { "opencode" })
  t.ok(not buffer_local("<LeftMouse>"), "OpenCode leaves mouse clicks to its alternate-screen TUI")

  for _, b in ipairs({ agy_alt, agy_wrapped, agy_inline, oc }) do
    pcall(vim.fn.jobstop, vim.bo[b].channel)
    pcall(vim.api.nvim_buf_delete, b, { force = true })
  end

  -- Antigravity <leader>ar: starts agy directly and dispatches /resume once the prompt renders.
  do
    local fixture_root = vim.fn.tempname()
    local repo_a = fixture_root .. "/project-a"
    local agy_stub_dir = fixture_root .. "/bin"
    local stdin_out = fixture_root .. "/agy-stdin.txt"
    for _, d in ipairs({ repo_a .. "/.git", agy_stub_dir }) do
      vim.fn.mkdir(d, "p")
    end
    local real_a = vim.uv.fs_realpath(repo_a) or repo_a
    local agy_stub = agy_stub_dir .. "/agy"
    vim.fn.writefile({
      "#!/usr/bin/env python3",
      "import os, sys, tty",
      "tty.setraw(0)",
      "sys.stdout.write('────────────────────────────────────────\\r\\n>\\r\\n────────────────────────────────────────\\r\\n')",
      "sys.stdout.flush()",
      "out = " .. string.format("%q", stdin_out),
      "with open(out, 'wb') as f:",
      "    f.write((os.getcwd() + '\\n').encode())",
      "    f.flush()",
      "    while True:",
      "        b = os.read(0, 256)",
      "        if not b: break",
      "        f.write(b)",
      "        f.flush()",
    }, agy_stub)
    vim.fn.setfperm(agy_stub, "rwx------")

    local restore_agy = require("agent_workbench.options")._patch({
      native = { antigravity = { command = agy_stub, args = { "--settings", '{"altScreenMode":"always","pickerGrouping":"grouped"}' }, wrap_tmux = false } },
      plugin_dirs = {},
    })
    config._set_providers({
      { name = "antigravity", label = "Antigravity", tui = { kind = "antigravity" } },
    })

    local real_select, real_notify = vim.ui.select, vim.notify
    local notes, select_calls = {}, 0
    vim.notify = function(msg, level) notes[#notes + 1] = { msg = tostring(msg), level = level } end
    vim.ui.select = function(...) select_calls = select_calls + 1; return real_select(...) end

    local ai = require("agent_workbench")
    vim.cmd("tabnew")
    local file_a = repo_a .. "/init.lua"
    vim.fn.writefile({ "return true" }, file_a)
    vim.cmd.edit(vim.fn.fnameescape(file_a))
    ai.resume()
    t.eq(select_calls, 0, "<leader>ar opens no Neovim picker when launching Antigravity")
    t.ok(vim.wait(3000, function()
      if vim.fn.filereadable(stdin_out) ~= 1 then return false end
      local content = table.concat(vim.fn.readfile(stdin_out, "b"), "\n")
      return content:find("/resume\r", 1, true) ~= nil
    end, 20), "cold <leader>ar launches Antigravity and submits /resume once prompt is ready")
    local raw_lines = vim.fn.readfile(stdin_out, "b")
    t.eq(vim.uv.fs_realpath(raw_lines[1]) or raw_lines[1], real_a, "Antigravity starts in the edited file's project root")
    local started_notes = vim.tbl_filter(function(n)
      return n.msg:find("Started Antigravity · terminal · CLI account to resume a session", 1, true) ~= nil
    end, notes)
    t.eq(#started_notes, 1, "cold <leader>ar announces Antigravity startup once")

    local agy_win = vim.api.nvim_get_current_win()
    local agy_channel = vim.bo.channel
    ai.zoom()
    vim.cmd("redraw!")
    t.eq(vim.api.nvim_win_get_position(agy_win)[2], 0, "Antigravity covers the editor's first column")
    t.eq(vim.api.nvim_win_get_width(agy_win), vim.o.columns, "Antigravity fills the terminal without a separator")
    ai.zoom()
    t.eq(vim.api.nvim_win_get_config(agy_win).relative, "", "Antigravity returns to a split")
    t.ok(vim.bo.channel == agy_channel and agy_channel > 0, "zoom preserves the Antigravity PTY")

    -- Pressing <leader>ar while already active focuses the session and types nothing more into it.
    notes = {}
    local before_bytes = vim.fn.getfsize(stdin_out)
    vim.cmd("stopinsert")
    vim.cmd("wincmd h")
    ai.resume()
    vim.wait(350, function() return false end, 25)
    t.eq(vim.fn.getfsize(stdin_out), before_bytes, "<leader>ar on a running Antigravity session types nothing into the PTY")
    t.ok(notes[#notes] and notes[#notes].msg:find("An Antigravity session is already active: use /resume in it", 1, true) ~= nil,
      "<leader>ar on a running Antigravity session focuses and explains")

    vim.cmd("stopinsert")
    assert(ai.stop("antigravity"))
    vim.cmd("tabclose!")
    vim.ui.select, vim.notify = real_select, real_notify
    restore_agy()
    vim.fn.delete(fixture_root, "rf")
  end

  if not prev then
    config._set_providers(require("agent_workbench").options().providers)
  end
end

t.eq(require("lazy.core.config").plugins["claudecode.nvim"], nil, "Claude uses no separate claudecode.nvim plugin")
t.eq(vim.fn.exists(":ClaudeCode"), 0, "Claude uses the shared AI commands")
local file = vim.api.nvim_create_buf(false, true)
vim.b[file].agent_workbench = { id = "native:codex", kind = "codex" }
t.eq(ai_term.agent_of(file), nil, "a file cannot become an agent terminal from metadata alone")
pcall(vim.fn.jobstop, vim.bo[plain].channel)
pcall(vim.api.nvim_buf_delete, plain, { force = true })
vim.fn.delete(vim.fs.dirname(bin), "rf")
t.done()
