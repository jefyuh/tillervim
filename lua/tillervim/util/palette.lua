-- Unified flat command palette (Emacs M-x style) built on Snacks.picker.
--
-- Merges three sources into one fuzzy-searchable list without breaking lazy.nvim
-- command stubs or flooding the list with dynamic argument completions (:Man,
-- :MasonInstall, file paths):
--   1. Live keymaps (buffer-local + global) for Normal or Visual mode, enriched
--      with their which-key domain group and any underlying <Cmd>...<CR> target.
--   2. Top-level user and builtin Ex commands, indexing Lua command descriptions.
--   3. 2nd-level subcommands: automatically discovered via getcompletion() for
--      any loaded command with a custom completion function (filtering out
--      unloaded lazy.nvim stubs, package-installer registries and non-subcommand
--      tokens), plus static previews for unloaded `cmd`-lazy dispatchers.
--
-- Execution rules:
--   * <CR> runs keymaps and ready commands directly; commands that require
--     trailing arguments (`nargs` is "1"/"+", or subcommands declared with a
--     trailing space / `needs_args`) pre-fill the native `:` command line so
--     noice + blink.cmp take over native completion for subsequent arguments.
--   * <Tab> always pre-fills `:Cmd ... ` in the command line for editing or
--     appending arguments.
--   * Invoked from Visual mode (`x`), captures the active selection first so
--     Visual keymaps reselect via `gv` and range-capable commands receive `'<,'>`.
--
-- Requiring this module starts nothing.
local M = {}

---@class tillervim.palette.SubcommandSpec
---@field static? string[] Static subcommands used while a `cmd`-lazy plugin is still unloaded (or when `static_only` is true); a trailing space marks a required argument
---@field static_only? boolean Use `static` even after load (for commands whose completion spawns external tools or lists git refs)
---@field needs_args? table<string, boolean> Subcommands whose <CR> should pre-fill `:` cmdline for trailing arguments

--- Optional per-command overrides and static previews for unloaded `cmd`-lazy
--- plugins. Any loaded command NOT listed here still has its 2nd-level
--- subcommands auto-discovered when `auto_discover` is enabled (the default);
--- set `CmdName = false` to opt a specific command out of expansion.
---@type table<string, boolean|tillervim.palette.SubcommandSpec>
M.default_subcommands = {
  Lazy = {
    needs_args = { build = true, help = false, load = true, reload = true },
  },
  AI = {},
  lsp = {
    needs_args = { disable = true, enable = true },
  },
  Gitsigns = {
    needs_args = { change_base = true, diffthis = false, show = true },
  },
  -- CodeDiff's completion also spawns git to list every branch and HEAD~N ref;
  -- keep its actual subcommands static so opening the palette runs no git job.
  CodeDiff = {
    static_only = true,
    static = { "file ", "dir ", "history", "pr ", "merge ", "install" },
  },
  VscodeDiff = false,
  -- CodeCompanion chat visibility must go through agent_workbench.slot rather
  -- than upstream's window-less :CodeCompanionChat Toggle/Add.
  CodeCompanion = false,
  CodeCompanionActions = false,
  CodeCompanionChat = false,
  CodeCompanionCLI = false,
  EditQuery = false,
  Man = false,
  Tutor = false,
  Refactor = {
    static = {
      "extract ",
      "extract_to_file ",
      "extract_var ",
      "inline_var",
      "inline_func",
      "extract_block",
      "extract_block_to_file ",
    },
    needs_args = {
      extract = true,
      extract_block_to_file = true,
      extract_func = true,
      extract_func_to_file = true,
      extract_to_file = true,
      extract_var = true,
    },
  },
  Minuet = {
    static = {
      "virtualtext ",
      "blink ",
      "lsp ",
      "change_provider ",
      "change_model ",
      "change_preset ",
    },
    needs_args = {
      blink = true,
      change_model = true,
      change_preset = true,
      change_provider = true,
      cmp = true,
      duet = true,
      lsp = true,
      virtualtext = true,
    },
  },
}

--- Natural-language descriptions for commands and subcommands whose names alone
--- are opaque when searching by intent. Users may extend via
--- `opts.picker.sources.command_palette.descs` on `snacks.nvim`.
---@type table<string, string>
M.default_descs = {
  ["CodeCompanionActions"] = "[AI] Open CodeCompanion action palette",
  ["CodeDiff dir"] = "Diff directory tree against Git revision…",
  ["CodeDiff file"] = "Diff file against Git revision…",
  ["CodeDiff history"] = "Browse Git commit history in CodeDiff",
  ["CodeDiff install"] = "Install CodeDiff native diff library",
  ["CodeDiff merge"] = "Open three-way merge conflict view…",
  ["CodeDiff pr"] = "Diff GitHub PR…",
  ["ConformInfo"] = "Show formatter status and configured formatters",
  ["Gitsigns change_base"] = "Change Git diff base revision…",
  ["Gitsigns reset_base"] = "Reset Git diff base revision",
  ["Gitsigns reset_buffer_index"] = "Unstage all changes in file",
  ["Gitsigns setloclist"] = "Populate location list with file Git hunks",
  ["Gitsigns setqflist"] = "Populate quickfix list with repo Git hunks",
  ["Gitsigns show"] = "Show file at Git revision…",
  ["Gitsigns stage_buffer"] = "Stage entire file",
  ["Gitsigns toggle_deleted"] = "Toggle deleted lines inline",
  ["Gitsigns toggle_linehl"] = "Toggle Git changed-line highlight",
  ["Gitsigns toggle_numhl"] = "Toggle Git line-number highlight",
  ["Gitsigns toggle_signs"] = "Toggle Git signcolumn markers",
  ["Gitsigns toggle_word_diff"] = "Toggle inline word diff",
  ["Lazy clean"] = "Clean unused plugins",
  ["Lazy health"] = "Run lazy.nvim health check",
  ["Lazy profile"] = "Profile startup and plugin load times",
  ["Lazy restore"] = "Restore plugins to lazy-lock.json",
  ["Lazy sync"] = "Install, clean and update plugins",
  ["lsp disable"] = "[LSP] Disable server configuration…",
  ["lsp enable"] = "[LSP] Enable server configuration…",
  ["lsp restart"] = "[LSP] Restart language server",
  ["lsp stop"] = "[LSP] Stop language server",
}

local cached_groups ---@type { prefix: string, label: string }[]?
local cached_hidden ---@type table<string, boolean>?

local function hidden_keys()
  if cached_hidden then return cached_hidden end
  local hidden = { ["<C-_>"] = true }
  local ok, Spec = pcall(require, "tillervim.config.whichkey_spec")
  if ok and type(Spec.spec) == "table" then
    for _, entry in ipairs(Spec.spec) do
      if entry.hidden and type(entry[1]) == "string" then
        hidden[Snacks.util.normkey(vim.keycode(entry[1]))] = true
      end
    end
  end
  cached_hidden = hidden
  return hidden
end

--- Build longest-prefix-first lookup of domain groups from whichkey_spec.
--- Single-key motion/operator umbrellas (`g`, `[`, `]`, `z`) are omitted so
--- `[LSP] Definition` or `Next diagnostic` are not prefixed with `Go to / case`.
local function domain_groups()
  if cached_groups then return cached_groups end
  local groups = {
    { prefix = ";", label = "Navigate" },
  }
  local ok, Spec = pcall(require, "tillervim.config.whichkey_spec")
  if ok and type(Spec.spec) == "table" then
    local skip = { g = true, z = true, ["["] = true, ["]"] = true, gr = true }
    local short_labels = {
      ["File/view actions"] = "File/view",
      ["Messages/notifications"] = "Messages",
    }
    for _, entry in ipairs(Spec.spec) do
      local raw = type(entry[1]) == "string" and entry[1]
        or (type(entry.lhs) == "string" and entry.lhs or nil)
      if raw and entry.group and not skip[raw] then
        local norm = Snacks.util.normkey(vim.keycode(raw))
        local label = short_labels[entry.group] or entry.group
        groups[#groups + 1] = { prefix = norm, label = label }
      end
    end
  end
  table.sort(groups, function(a, b) return #a.prefix > #b.prefix end)
  cached_groups = groups
  return groups
end

---@param norm_lhs string
---@return string?
local function group_for_lhs(norm_lhs)
  for _, g in ipairs(domain_groups()) do
    if norm_lhs ~= g.prefix and vim.startswith(norm_lhs, g.prefix) then
      return g.label
    end
  end
end

--- Extract a pure single Ex command from `<Cmd>Foo bar<CR>`, ignoring mappings
--- that chain extra keys after `<CR>` (such as `<Cmd>nohlsearch<CR><Esc>`).
---@param rhs? string
---@return string?
local function extract_ex_cmd(rhs)
  if type(rhs) ~= "string" or rhs == "" then return nil end
  local inner = rhs:match("^<[cC][mM][dD]>%s*(.-)%s*<[cC][rR]>$")
  if not inner or inner == "" or inner:find("<", 1, true) or inner:find("|", 1, true) then
    return nil
  end
  return inner:gsub("^:+", "")
end

---@param norm_lhs string
---@param desc string
---@param mode? string
---@return string badge, string display_desc
local function badge_and_label(norm_lhs, desc, mode)
  local bracket_tag, rest = desc:match("^%[([%w_%-]+)%]%s*(.+)$")
  if bracket_tag and rest and rest ~= "" then
    return bracket_tag, rest
  end
  local group = group_for_lhs(norm_lhs)
  if group then return group, desc end
  if norm_lhs:find("^[%[%]]") then return "Motion", desc end
  if norm_lhs == "<C-,>" or norm_lhs:find("^<C%-[HJKL]>")
    or norm_lhs:find("^<C%-Up>") or norm_lhs:find("^<C%-Down>")
    or norm_lhs:find("^<C%-Left>") or norm_lhs:find("^<C%-Right>") then
    return "Window", desc
  end
  if norm_lhs == "<C-/>" or mode == "t" then return "Terminal", desc end
  if norm_lhs == "<C-.>" then return "AI", desc end
  if norm_lhs:find("^z") then return "Fold/spell", desc end
  return "Editor", desc
end

---@param text? string
---@return string?
local function clean_desc(text)
  if type(text) ~= "string" then return nil end
  local line = vim.trim(text:gsub("%s+", " "))
  if line == "" then return nil end
  -- Trim trailing `:help` cross-references and periods from third-party/builtin descs.
  line = line:gsub("%.%s+See%s+:help%s+%S+%s*$", "")
  line = line:gsub("([^%.])%.$", "%1")
  return line
end

---@param fn? function
---@return string? file, snacks.picker.Pos? pos
local function callback_source(fn)
  if type(fn) ~= "function" then return nil, nil end
  local info = debug.getinfo(fn, "S")
  if info and info.what == "Lua" and type(info.source) == "string" and info.source:sub(1, 1) == "@" then
    local file = info.source:sub(2):gsub("^vim/", (vim.env.VIMRUNTIME or "") .. "/lua/vim/")
    -- Unloaded lazy.nvim stubs point at lazy's internal handler wrappers rather
    -- than the plugin's real implementation; fall back to metadata preview.
    if file:find("/lazy/core/handler/", 1, true) then return nil, nil end
    local pos = (info.linedefined and info.linedefined > 0) and { info.linedefined, 0 } or nil
    return file, pos
  end
end

--- Resolve human description for a top-level command definition.
--- Lua-callback commands store `desc` in `definition`; Vimscript commands
--- (`callback == nil`) store their code body in `definition`, which is skipped.
---@param name string
---@param def table
---@param descs table<string, string>
---@return string?
local function command_desc(name, def, descs)
  if descs[name] then return descs[name] end
  if def and def.callback ~= nil and type(def.definition) == "string"
    and def.definition ~= "" and def.definition ~= name then
    return def.definition
  end
end

--- True when `def` is an unloaded lazy.nvim `cmd` placeholder stub. Calling
--- `getcompletion` on such a stub would force-load the plugin.
---@param def? table
---@return boolean
local function is_lazy_stub(def)
  if not def or type(def.callback) ~= "function" then return false end
  local src = debug.getinfo(def.callback, "S").source or ""
  return src:find("/lazy/core/handler/cmd%.lua$") ~= nil
end

--- Package/parser installer commands complete hundreds of registry names rather
--- than finite subcommands.
---@param name string
---@return boolean
local function is_package_registry_cmd(name)
  return name:find("Install") ~= nil
    or name:find("Uninstall") ~= nil
    or name == "TSUpdate"
end

--- Expand 2nd-level subcommands for a command without waking unloaded
--- lazy.nvim plugins or dumping non-subcommand argument completions.
---@param cmd string
---@param def? table
---@param spec nil|boolean|tillervim.palette.SubcommandSpec
---@param max_auto integer
---@return { sub: string, needs_args: boolean }[]
local function expand_subcommands(cmd, def, spec, max_auto)
  if spec == false or vim.fn.exists(":" .. cmd) ~= 2 then return {} end
  if spec == nil and is_package_registry_cmd(cmd) then return {} end

  local cfg = type(spec) == "table" and spec or {}
  local needs_map = cfg.needs_args or {}
  local explicit = spec ~= nil
  local raw_list
  local from_static = false

  local stub = is_lazy_stub(def)
  local has_custom_complete = def == nil -- builtin command such as `lsp`
    or type(def.complete) == "function"
    or def.complete == "custom"
    or def.complete == "customlist"

  local can_query = not cfg.static_only
    and not stub
    and has_custom_complete
    and (cfg.loaded == nil or cfg.loaded == true
      or (type(cfg.loaded) == "string" and package.loaded[cfg.loaded] ~= nil))

  if can_query then
    local ok, res = pcall(vim.fn.getcompletion, cmd .. " ", "cmdline")
    if ok and type(res) == "table" and #res > 0 and (explicit or #res <= max_auto) then
      raw_list = res
    end
  end
  if not raw_list and type(cfg.static) == "table" then
    raw_list = cfg.static
    from_static = true
  end
  if not raw_list then return {} end

  local out, seen = {}, {}
  for _, entry in ipairs(raw_list) do
    if type(entry) == "string" then
      local has_trailing_space = from_static and entry:find("%s$") ~= nil
      local sub = vim.trim(entry)
      -- Accept clean subcommand identifiers (letters, digits, `_`, `-`); reject
      -- flags (`--foo`), key=value pairs (`adapter=x`), paths and git ranges.
      if sub ~= "" and not seen[sub] and (from_static or sub:match("^%a[%w_%-]*$")) then
        seen[sub] = true
        out[#out + 1] = {
          sub = sub,
          needs_args = has_trailing_space or needs_map[sub] == true,
        }
      end
    end
  end
  table.sort(out, function(a, b) return a.sub < b.sub end)
  return out
end

---@param opts table
---@param ctx snacks.picker.finder.ctx
function M.finder(opts, ctx)
  local call_ctx = opts._ctx or {}
  local visual = call_ctx.visual
  local buf = (call_ctx.buf and vim.api.nvim_buf_is_valid(call_ctx.buf)) and call_ctx.buf
    or (ctx and ctx.filter and ctx.filter.current_buf)
    or vim.api.nvim_get_current_buf()
  local km_mode = visual and "x" or "n"

  local sub_specs = vim.tbl_deep_extend("force", M.default_subcommands, opts.subcommands or {})
  local descs = vim.tbl_deep_extend("force", M.default_descs, opts.descs or {})

  local commands = vim.api.nvim_get_commands({})
  for k, v in pairs(vim.api.nvim_buf_get_commands(buf, {})) do
    if type(k) == "string" then commands[k] = v end
  end

  -- 1. Keymaps (buffer-local overrides global on the same lhs).
  -- Sort non-hidden primary keys ahead of hidden aliases (<leader><tab>n ahead
  -- of <leader><tab><tab>, <C-/> ahead of <C-_>) while keeping buffer-local maps first.
  local hidden = hidden_keys()
  local local_maps = vim.api.nvim_buf_get_keymap(buf, km_mode)
  local global_maps = vim.api.nvim_get_keymap(km_mode)
  local function order_maps(list)
    table.sort(list, function(a, b)
      local na, nb = Snacks.util.normkey(a.lhs), Snacks.util.normkey(b.lhs)
      local ha, hb = hidden[na] == true, hidden[nb] == true
      if ha ~= hb then return not ha end
      if #na ~= #nb then return #na < #nb end
      return na < nb
    end)
  end
  order_maps(local_maps)
  order_maps(global_maps)
  local raw_maps = {} ---@type vim.api.keyset.get_keymap[]
  vim.list_extend(raw_maps, local_maps)
  vim.list_extend(raw_maps, global_maps)

  local local_items, global_items = {}, {}
  local seen_lhs = {} ---@type table<string, boolean>
  local blocked_prefixes = {} ---@type string[]
  local seen_alias = {} ---@type table<string, boolean>
  local bound_cmds = {} ---@type table<string, boolean>

  local function is_blocked_lhs(norm_lhs)
    for _, p in ipairs(blocked_prefixes) do
      if vim.startswith(norm_lhs, p) then return true end
    end
    return false
  end

  for _, km in ipairs(raw_maps) do
    local norm_lhs = Snacks.util.normkey(km.lhs)
    local rhs = km.rhs or ""
    local is_plug = km.lhs:find("^<Plug>") ~= nil or rhs:find("^<Plug>") ~= nil
    if not is_plug and not seen_lhs[norm_lhs] then
      seen_lhs[norm_lhs] = true
      if (km.desc or ""):find("^Disabled in ") then
        if #norm_lhs == 1 then
          blocked_prefixes[#blocked_prefixes + 1] = norm_lhs
        end
      elseif not is_blocked_lhs(norm_lhs) then
        local ex_cmd = extract_ex_cmd(rhs)
        local desc = (km.desc and km.desc ~= "") and km.desc or (ex_cmd and (":" .. ex_cmd)) or rhs
        -- Skip exact duplicate aliases (such as hidden `<leader><tab><tab>` == `<leader><tab>n`).
        local alias_target = ex_cmd or (km.callback and tostring(km.callback)) or rhs
        local alias_sig = (km.buffer or 0) .. "\0" .. tostring(desc) .. "\0" .. alias_target
        if desc ~= "" and not (alias_target ~= "" and seen_alias[alias_sig]) then
          seen_alias[alias_sig] = true
          if ex_cmd then bound_cmds[ex_cmd] = true end
          local top_name = ex_cmd and ex_cmd:match("^(%S+)") or nil
          local cmd_def = top_name and commands[top_name] or nil
          local group = group_for_lhs(norm_lhs)
          local badge, display_desc = badge_and_label(norm_lhs, desc, km.mode)
          local file, pos = callback_source(km.callback)
          local is_local = (km.buffer or 0) > 0

          local preview_lines = {
            "-- Keymap",
            ("badge   = %q"):format(badge),
            ("desc    = %q"):format(desc),
            ("key     = %q"):format(norm_lhs),
            ("mode    = %q"):format(km.mode or km_mode),
          }
          if is_local then preview_lines[#preview_lines + 1] = "scope   = \"buffer-local\"" end
          if ex_cmd then preview_lines[#preview_lines + 1] = ("command = %q"):format(":" .. ex_cmd) end

          local item = {
            kind = "keymap",
            visual = visual ~= nil,
            km = km,
            key = norm_lhs,
            group = group,
            badge = badge,
            desc = desc,
            display_desc = display_desc,
            cmd = ex_cmd,
            nargs = cmd_def and cmd_def.nargs or nil,
            accepts_range = cmd_def ~= nil and cmd_def.range ~= nil,
            is_local = is_local,
            score_add = is_local and 30 or 20,
            file = file,
            pos = pos,
            preview = file and "file" or {
              text = table.concat(preview_lines, "\n"),
              ft = "lua",
            },
            text = table.concat({
              badge,
              group or "",
              desc,
              norm_lhs,
              ex_cmd and (":" .. ex_cmd) or "",
            }, " "),
          }
          if is_local then
            local_items[#local_items + 1] = item
          else
            global_items[#global_items + 1] = item
          end
        end
      end
    end
  end

  local function sort_keymaps(a, b)
    local ga, gb = a.group or "~", b.group or "~"
    if ga ~= gb then return ga < gb end
    if a.desc ~= b.desc then return a.desc < b.desc end
    return a.key < b.key
  end
  table.sort(local_items, sort_keymaps)
  table.sort(global_items, sort_keymaps)

  -- 2. User commands & whitelisted 2nd-level subcommands.
  local user_cmd_items, builtin_cmd_items = {}, {}
  local seen_cmds = {} ---@type table<string, boolean>

  local cmd_names = vim.tbl_keys(commands)
  table.sort(cmd_names)
  for _, name in ipairs(cmd_names) do
    local def = commands[name]
    seen_cmds[name] = true
    if not bound_cmds[name] then
      local raw_desc = command_desc(name, def, descs)
      local desc = clean_desc(raw_desc)
      local needs_args = def.nargs == "1" or def.nargs == 1 or def.nargs == "+"
      local file, pos = callback_source(def.callback)
      local preview_lines = {
        "-- Command",
        ("command = %q"):format(":" .. name .. (needs_args and " <args>" or "")),
      }
      if desc then preview_lines[#preview_lines + 1] = ("desc    = %q"):format(desc) end
      if def.nargs then preview_lines[#preview_lines + 1] = ("nargs   = %q"):format(tostring(def.nargs)) end
      if is_lazy_stub(def) then preview_lines[#preview_lines + 1] = "status  = \"lazy-loaded on first run\"" end

      user_cmd_items[#user_cmd_items + 1] = {
        kind = "command",
        badge = "Command",
        visual = visual ~= nil,
        cmd = name,
        desc = desc,
        nargs = def.nargs,
        needs_args = needs_args,
        accepts_range = def.range ~= nil,
        score_add = 10,
        file = file,
        pos = pos,
        preview = file and "file" or {
          text = table.concat(preview_lines, "\n"),
          ft = "lua",
        },
        text = table.concat({ "Command", ":" .. name, raw_desc or "" }, " "),
      }
    end
  end

  -- Expand 2nd-level subcommands: auto-discover across all loaded commands with
  -- custom completion functions, plus any configured static/builtin dispatchers.
  local max_auto = opts.max_auto_subcommands or 50
  local candidate_set = {} ---@type table<string, boolean>
  if opts.auto_discover ~= false then
    for _, name in ipairs(cmd_names) do
      candidate_set[name] = true
    end
  end
  for parent, spec in pairs(sub_specs) do
    if spec ~= false then candidate_set[parent] = true end
  end
  local dispatchers = vim.tbl_keys(candidate_set)
  table.sort(dispatchers)
  for _, parent in ipairs(dispatchers) do
    local parent_def = commands[parent]
    local subs = expand_subcommands(parent, parent_def, sub_specs[parent], max_auto)
    for _, entry in ipairs(subs) do
      local full = parent .. " " .. entry.sub
      seen_cmds[full] = true
      if not bound_cmds[full] then
        local desc = descs[full]
        local preview_lines = {
          "-- Subcommand",
          ("command = %q"):format(":" .. full .. (entry.needs_args and " <args>" or "")),
        }
        if desc then
          preview_lines[#preview_lines + 1] = ("desc    = %q"):format(desc)
        end
        preview_lines[#preview_lines + 1] = "enter   = "
          .. (entry.needs_args and "pre-fill command line" or "execute immediately")
        preview_lines[#preview_lines + 1] = "tab     = pre-fill command line"

        user_cmd_items[#user_cmd_items + 1] = {
          kind = "subcommand",
          badge = "Subcmd",
          visual = visual ~= nil,
          cmd = full,
          parent = parent,
          desc = clean_desc(desc),
          needs_args = entry.needs_args,
          accepts_range = parent_def ~= nil and parent_def.range ~= nil,
          score_add = 12,
          preview = {
            text = table.concat(preview_lines, "\n"),
            ft = "lua",
          },
          text = table.concat({ "Subcmd", ":" .. full, desc or "" }, " "),
        }
      end
    end
  end

  table.sort(user_cmd_items, function(a, b) return a.cmd < b.cmd end)

  -- 3. Builtin lowercase Ex commands (ranked lower on empty query, immediately
  -- reachable when typed by name, e.g. `checkhealth`, `retab`, `diffupdate`).
  if opts.builtins ~= false then
    for _, c in ipairs(vim.fn.getcompletion("", "command")) do
      if not seen_cmds[c] and not bound_cmds[c] and c:find("^[a-z]") then
        seen_cmds[c] = true
        local desc = descs[c]
        builtin_cmd_items[#builtin_cmd_items + 1] = {
          kind = "builtin",
          badge = "Builtin",
          visual = visual ~= nil,
          cmd = c,
          desc = clean_desc(desc),
          accepts_range = false,
          score_add = -10,
          preview = {
            text = ("-- Builtin Ex command\n:%s"):format(c),
            ft = "vim",
          },
          text = table.concat({ "Builtin", ":" .. c, desc or "" }, " "),
        }
      end
    end
  end

  local items = {}
  vim.list_extend(items, local_items)
  vim.list_extend(items, global_items)
  vim.list_extend(items, user_cmd_items)
  vim.list_extend(items, builtin_cmd_items)
  return items
end

---@param item snacks.picker.Item
---@param _picker snacks.Picker
function M.format(item, _picker)
  local ret = {} ---@type snacks.picker.Highlight[]
  local align = Snacks.picker.util.align
  local COL_BADGE = 12
  local COL_TRIGGER = 28

  if item.kind == "keymap" then
    local icon_drawn = false
    if package.loaded["which-key"] then
      local ok, Icons = pcall(require, "which-key.icons")
      if ok then
        local icon, hl = Icons.get({ keymap = item.km, desc = item.desc })
        if icon then
          ret[#ret + 1] = { align(icon, 3), hl }
          icon_drawn = true
        end
      end
    end
    if not icon_drawn then
      ret[#ret + 1] = { align("󰌌 ", 3), "SnacksPickerKeymapLhs" }
    end

    -- Col 1: Domain badge
    ret[#ret + 1] = { align(item.badge or "Editor", COL_BADGE, { truncate = true }), "SnacksPickerDirectory" }

    -- Col 2: Keybinding trigger (+ optional buffer-local tag)
    ret[#ret + 1] = { item.key, "SnacksPickerKeymapLhs" }
    local trig_w = vim.fn.strdisplaywidth(item.key)
    if item.is_local then
      ret[#ret + 1] = { " buf", "SnacksPickerBufNr" }
      trig_w = trig_w + 4
    end
    ret[#ret + 1] = { string.rep(" ", math.max(2, COL_TRIGGER - trig_w)) }

    -- Col 3: Description (+ optional underlying Ex command)
    local label = item.display_desc or item.desc
    ret[#ret + 1] = { label }
    if item.cmd and item.cmd:lower() ~= label:lower() then
      ret[#ret + 1] = { "  :" .. item.cmd, "SnacksPickerComment" }
    end
    return ret
  end

  local is_builtin = item.kind == "builtin"
  local cmd_hl = is_builtin and "SnacksPickerCmdBuiltin" or "SnacksPickerCmd"
  local badge_hl = is_builtin and "SnacksPickerComment" or "SnacksPickerSpecial"

  ret[#ret + 1] = { align("󰘳 ", 3), cmd_hl }
  -- Col 1: Command kind badge
  ret[#ret + 1] = { align(item.badge or "Command", COL_BADGE, { truncate = true }), badge_hl }

  -- Col 2: Ex command / subcommand trigger
  local cmd_name = ":" .. item.cmd
  local suffix = item.needs_args and " …" or ""
  ret[#ret + 1] = { cmd_name, cmd_hl }
  if suffix ~= "" then
    ret[#ret + 1] = { suffix, "SnacksPickerComment" }
  end

  -- Col 3: Description aligned with keymap descriptions
  if item.desc and item.desc ~= "" then
    local full_w = vim.fn.strdisplaywidth(cmd_name) + vim.fn.strdisplaywidth(suffix)
    ret[#ret + 1] = { string.rep(" ", math.max(2, COL_TRIGGER - full_w)) }
    ret[#ret + 1] = { item.desc }
  end
  return ret
end

---@param item snacks.picker.Item
---@param for_edit boolean
---@return string?
local function build_cmdline(item, for_edit)
  if not item or not item.cmd then return nil end
  local prefix = (item.visual and item.accepts_range) and "'<,'>" or ""
  local base = prefix .. vim.trim(item.cmd)
  if for_edit and item.nargs ~= "0" then
    return base .. " "
  end
  return base
end

---@param picker snacks.Picker
---@param cmdline string
local function prefill_cmdline(picker, cmdline)
  local call_ctx = picker.opts and picker.opts._ctx or {}
  local win = call_ctx.win
  picker:norm(function()
    picker:close()
    if win and vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_set_current_win(win)
    end
    vim.api.nvim_create_autocmd("CmdlineEnter", {
      once = true,
      callback = function()
        if vim.fn.getcmdtype() == ":" then
          vim.fn.setcmdline(cmdline)
        end
      end,
    })
    vim.api.nvim_feedkeys(":", "n", false)
  end)
end

--- `<Tab>` action: hand the selected command off to the native `:` command line
--- so trailing or complex arguments get native completion (`noice` + `blink.cmp`).
---@param picker snacks.Picker
---@param item? snacks.picker.Item
function M.edit_cmd(picker, item)
  item = item or picker:current()
  if not item then return end
  local cmdline = build_cmdline(item, true)
  if not cmdline then
    vim.notify("Keymap is a Lua callback with no Ex command to edit", vim.log.levels.INFO)
    return
  end
  prefill_cmdline(picker, cmdline)
end

--- `<CR>` action: run ready keymaps/commands directly; pre-fill `:` cmdline
--- when an argument is required (`nargs` is "1"/"+" or `needs_args` is set).
---@param picker snacks.Picker
---@param item? snacks.picker.Item
function M.confirm(picker, item)
  item = item or picker:current()
  if not item then return end
  if item.needs_args then
    local cmdline = build_cmdline(item, true)
    if cmdline then return prefill_cmdline(picker, cmdline) end
  end

  local call_ctx = picker.opts and picker.opts._ctx or {}
  local win = call_ctx.win

  picker:norm(function()
    picker:close()
    if win and vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_set_current_win(win)
    end
    if item.kind == "keymap" then
      if item.visual then
        vim.cmd("normal! gv")
      end
      vim.api.nvim_feedkeys(vim.keycode(item.km.lhs), "m", false)
      return
    end
    local cmdline = build_cmdline(item, false)
    if not cmdline then return end
    vim.schedule(function()
      vim.fn.histadd("cmd", cmdline)
      local ok, err = pcall(vim.cmd, cmdline)
      if not ok then
        local ok_ve, vim_error = pcall(require, "editor_core.vim_error")
        if ok_ve then
          vim_error.notify(err)
        else
          vim.notify(tostring(err), vim.log.levels.WARN)
        end
      end
    end)
  end)
end

--- Open the unified Command Palette, capturing any active Visual selection
--- before the picker float changes focus and mode.
---@param opts? table
function M.open(opts)
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_get_current_buf()
  local mode = vim.fn.mode()
  local visual
  if mode == "v" or mode == "V" or mode == "\22" then
    local l1, l2 = vim.fn.line("v"), vim.fn.line(".")
    visual = {
      win = win,
      buf = buf,
      mode = mode,
      l1 = math.min(l1, l2),
      l2 = math.max(l1, l2),
    }
    -- Exit Visual mode synchronously so '< and '> marks update to this selection.
    vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
  end
  return Snacks.picker.command_palette(vim.tbl_deep_extend("force", {
    _ctx = { win = win, buf = buf, visual = visual },
  }, opts or {}))
end

return M
