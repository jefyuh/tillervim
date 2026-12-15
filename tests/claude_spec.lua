-- Exercise Claude's real PTY/controller with an offline peer; no CLI/model runs.
local t = dofile("tests/helper.lua")
local agent = require("agent_workbench")
local state = require("agent_workbench.state")
local options = require("agent_workbench.options")
local original = vim.deepcopy(state.providers)
local tmp = vim.fn.tempname() .. " Claude 日本語"
vim.fn.mkdir(tmp .. "/.git", "p")
local file = tmp .. "/source file.lua"
vim.fn.writefile({ "return true" }, file)
local peer = tmp .. "/peer.py"
vim.fn.writefile(vim.split([[
import json, os, sys, time, tty
from pathlib import Path
tty.setraw(0)
root = Path(sys.argv[1])
(root / "launch.json").write_text(json.dumps({
    "argv": sys.argv[2:], "cwd": os.getcwd(),
    "editor": os.environ.get("EDITOR"), "visual": os.environ.get("VISUAL"),
    "nvim": os.environ.get("NVIM"),
}))
# Simulate a trust choice followed by the actual input prompt.
os.write(1, "❯ 1. Yes\r\n".encode())
time.sleep(0.15)
os.write(1, "\x1b[2J\x1b[H❯ ".encode())
with (root / "input").open("wb", buffering=0) as out:
    while True:
        data = os.read(0, 4096)
        if not data:
            break
        out.write(data)
]], "\n", { plain = true }), peer)
local plugin = tmp .. "/plugin with spaces"
vim.fn.mkdir(plugin .. "/.claude-plugin", "p")
vim.fn.writefile({ '{"name":"offline-fixture"}' }, plugin .. "/.claude-plugin/plugin.json")
state._set_providers({ { name = "claude", label = "Claude Code", tui = { kind = "claude" },
  acp = { adapter = "claude_code", command = "claude-agent-acp" }, cli_api_key = "ANTHROPIC_API_KEY" } })
local controller = require("agent_workbench.backend")("claude")
local editor = require("agent_workbench.editor")
local function bytes()
  return vim.fn.filereadable(tmp .. "/input") == 1 and table.concat(vim.fn.readfile(tmp .. "/input", "b"), "\n") or ""
end
local function launch()
  assert(vim.wait(3000, function() return vim.fn.filereadable(tmp .. "/launch.json") == 1 end, 10))
  return vim.json.decode(table.concat(vim.fn.readfile(tmp .. "/launch.json"), "\n"))
end
local function stop()
  t.ok(agent.stop("claude"), "Claude stops through shared lifecycle")
  vim.fn.delete(tmp .. "/launch.json")
  vim.fn.delete(tmp .. "/input")
end
for _, provider in ipairs({ "native", "snacks" }) do
  local restore = options._patch({
    terminal = { provider = provider }, panel = { position = "left", width = 42 }, plugin_dirs = { plugin },
    native = { claude = { command = vim.fn.exepath("python3"), args = { peer, tmp, "argument with spaces", "日本語" } } },
  })
  vim.cmd.edit(vim.fn.fnameescape(file))
  local session, err = agent.open("claude")
  assert(session, vim.inspect(err))
  local launched = launch()
  t.eq(launched.argv, { "argument with spaces", "日本語", "--plugin-dir", plugin }, provider .. ": exact argv and local plugins")
  t.eq(vim.uv.fs_realpath(launched.cwd), vim.uv.fs_realpath(tmp), provider .. ": file project root")
  t.eq(launched.editor, require("agent_workbench.backend.launch").wrapper(), "bundled prompt editor reaches child")
  t.eq(launched.visual, launched.editor, "VISUAL matches EDITOR")
  t.eq(launched.nvim, vim.v.servername, "child addresses this Nvim")
  t.eq(agent.session_of_buffer(session.buf).kind, "claude", "shared registry owns Claude identity")
  t.eq(vim.fn.maparg("<Esc>", "t", false, true).nowait, 1, "terminal Esc remains immediate")
  for _, key in ipairs({ "<ScrollWheelUp>", "<ScrollWheelDown>", "<LeftMouse>" }) do
    t.ok(vim.fn.maparg(key, "t", false, true).buffer ~= 1, provider .. ": Claude receives " .. key)
  end
  t.ok(agent.send_context("claude", { text = "draft 日本語" }), "send through public facade")
  assert(vim.wait(4000, function() return bytes() ~= "" end, 10), "context did not reach offline peer")
  t.eq(bytes(), "\27[200~draft 日本語\27[201~", "context arrives as one paste without Enter")
  t.ok(agent.hide("claude"), "hide preserves the session")
  t.eq(agent.show("claude").generation, session.generation, "show reuses existing PTY")
  local before = bytes()
  for _, mode in ipairs({ "resume", "continue", "model" }) do
    t.eq(agent.open("claude", { mode = mode }).generation, session.generation, "running " .. mode .. " keeps session")
  end
  vim.wait(80, function() return false end)
  t.eq(bytes(), before, "session actions type no commands into an existing draft")
  controller.edit_prompt({ seed = "selection seed" })
  assert(vim.wait(1000, function() return #bytes() > #before end, 10))
  t.eq(bytes():sub(#before + 1), "\7", "compose uses Claude's external editor key")
  t.eq(state.agent_of_prompt(tmp .. "/claude-prompt-fixture.md"), "claude", "Claude editor files have their own owner")
  t.ok(editor._seed_pending("claude"), "compose stages its selection for Claude")
  local expired = 0
  editor.stage_seed("old session draft", { agent = "claude", on_expired = function() expired = expired + 1 end })
  vim.fn.jobstop(vim.bo[session.buf].channel)
  assert(vim.wait(2000, function() return not controller.running() end, 10))
  vim.fn.delete(tmp .. "/launch.json")
  vim.fn.delete(tmp .. "/input")
  vim.cmd.edit(vim.fn.fnameescape(file))
  local replacement = assert(agent.open("claude"))
  launch()
  t.ok(replacement.generation ~= session.generation, "an exited Claude gets a new session generation")
  t.ok(not editor._seed_pending("claude"), "replacement cannot consume the prior session's editor seed")
  t.eq(expired, 1, "replacement expires the prior seed exactly once")
  editor.stage_seed("pending on stop", { agent = "claude" })
  stop()
  t.ok(not editor._seed_pending("claude"), "explicit stop clears the pending editor seed")
  for mode, flag in pairs({ resume = "--resume", continue = "--continue" }) do
    vim.cmd.edit(vim.fn.fnameescape(file))
    assert(agent.open("claude", { mode = mode }))
    local argv = launch().argv
    t.eq(argv[#argv], flag, "cold " .. mode .. " passes native Claude flag")
    t.eq(vim.list_slice(argv, 1, #argv - 1), launched.argv, "session flags preserve base argv/plugins")
    stop()
  end
  local select = vim.ui.select
  vim.ui.select = function(_, _, cb) cb(nil) end
  controller.select_model()
  t.eq(agent.session("claude"), nil, "cancelled model selection starts nothing")
  vim.ui.select = function(_, _, cb) cb("sonnet") end
  controller.select_model()
  vim.ui.select = select
  local argv = launch().argv
  t.eq(vim.list_slice(argv, #argv - 1), { "--model", "sonnet" }, "cold model choice becomes argv")
  stop()
  restore()
end
state._set_providers(original)
vim.cmd.enew()
vim.fn.delete(tmp, "rf")
t.done()
