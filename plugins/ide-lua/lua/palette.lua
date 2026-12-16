-- Command palette: fuzzy-searchable, pre-programmed actions.
--
-- Sources (merged every time it opens):
--   1. commands passed to setup()       -> plugins/palette.nix (needs a rebuild)
--   2. ~/.config/nixvim/palette.lua     -> returns a list, no rebuild needed
--   3. every keymap that has a desc     -> so you can discover bindings too
--
-- An entry:
--   { name = "Run file", cat = "Run", desc = "...", key = "<leader>r",
--     cmd   = "w | !make",        -- Ex command, or
--     lua   = function() ... end, -- Lua function, or
--     shell = "go run {file}",    -- runs in the bottom terminal, or
--     keys  = "gg=G",             -- keys fed as if typed
--     ft    = { "go" },           -- optional: only for these filetypes
--   }
-- Placeholders in cmd/shell: {file} {relfile} {dir} {root} {line} {word}
-- Recently used entries float to the top.
local M = {}

M.config = {
  commands = {},
  user_file = vim.fn.expand("~/.config/nixvim/palette.lua"),
  include_keymaps = true,
}

local extra = {}
local hist_path = vim.fn.stdpath("state") .. "/palette_history.json"
local history

local icons = {
  AI = "󰚩 ",
  Claude = "󰚩 ",
  Buffer = "󰈔 ",
  Copy = "󰆏 ",
  Edit = "󰏫 ",
  File = "󰈔 ",
  Git = "󰊢 ",
  LSP = "󰒕 ",
  Nix = "󱄅 ",
  Run = "󰐊 ",
  Search = "󰍉 ",
  Terminal = " ",
  Toggle = "󰔡 ",
  UI = "󰏘 ",
  Keymap = "󰌌 ",
  Debug = "󰃤 ",
  Notes = "󰎞 ",
  Palette = "󰘳 ",
  User = "󰀄 ",
  App = "󰐥 ",
}

local function load_history()
  if history then
    return history
  end
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(hist_path), "\n"))
  end)
  history = (ok and type(data) == "table") and data or {}
  return history
end

local function save_history()
  pcall(function()
    vim.fn.mkdir(vim.fn.fnamemodify(hist_path, ":h"), "p")
    vim.fn.writefile({ vim.json.encode(history) }, hist_path)
  end)
end

local function id_of(e)
  return (e.cat or "") .. "::" .. e.name
end

-- Context captured *before* the picker opens (the picker is its own buffer).
local ctx = {}

local function capture_ctx()
  local file = vim.api.nvim_buf_get_name(0)
  local root = vim.fs.root(0, ".git") or vim.fn.getcwd()
  ctx = {
    buf = vim.api.nvim_get_current_buf(),
    win = vim.api.nvim_get_current_win(),
    ft = vim.bo.filetype,
    file = file,
    relfile = file ~= "" and vim.fs.relpath(root, file) or file,
    dir = file ~= "" and vim.fs.dirname(file) or vim.fn.getcwd(),
    root = root,
    line = vim.api.nvim_win_get_cursor(0)[1],
    word = vim.fn.expand("<cword>"),
  }
end

---Fill {placeholders}; `kind` is "shell" (shell-quoted when needed) or "cmd"
---(Ex-escaped).
function M.expand(s, kind)
  return (s:gsub("{(%w+)}", function(k)
    local v = ctx[k]
    if v == nil then
      return "{" .. k .. "}"
    end
    v = tostring(v)
    if kind == "shell" then
      return v:match("^[%w%._/%-~@#:+=,]*$") and v or vim.fn.shellescape(v)
    end
    return vim.fn.fnameescape(v)
  end))
end

---Context of the buffer the palette was opened from (for lua actions).
function M.ctx()
  return ctx
end

local function load_user_file()
  local f = M.config.user_file
  if not f or vim.fn.filereadable(f) == 0 then
    return {}
  end
  local ok, res = pcall(dofile, f)
  if not ok then
    vim.notify("palette: error in " .. f .. "\n" .. tostring(res), vim.log.levels.ERROR)
    return {}
  end
  for _, e in ipairs(res or {}) do
    e.cat = e.cat or "User"
  end
  return res or {}
end

-- Modes whose mappings are listed, with the tag shown next to the key.
local keymap_modes = {
  { mode = "n", tag = "" },
  { mode = "x", tag = "VIS " },
  { mode = "i", tag = "INS " },
  { mode = "t", tag = "TERM " },
}

local function pretty_lhs(lhs)
  local leader = vim.g.mapleader or "\\"
  if leader == " " then
    lhs = lhs:gsub("^ ", "<leader>")
  elseif vim.startswith(lhs, leader) then
    lhs = "<leader>" .. lhs:sub(#leader + 1)
  end
  return (lhs:gsub(" ", "<Space>"))
end

---A readable title for a mapping without a desc, derived from its rhs.
local function title_from_rhs(rhs)
  if not rhs or rhs == "" then
    return nil
  end
  local t = rhs:gsub("^<[Cc][Mm][Dd]>", ""):gsub("^:", ""):gsub("<[Cc][Rr]>$", ""):gsub("<[Ee]sc>", "")
  t = vim.trim(t)
  return t ~= "" and t or nil
end

local function skip_lhs(lhs)
  return lhs:match("^<Plug>")
    or lhs:match("^<SNR>")
    or lhs:match("Mouse>")
    or lhs:match("ScrollWheel")
    or lhs:match("^<Drag")
end

---Every mapping (global + the buffer's own) in the listed modes. Mappings
---already covered by a palette command with the same key are skipped.
local function keymap_entries(covered)
  local out, seen = {}, {}
  for _, km in ipairs(keymap_modes) do
    local maps = vim.api.nvim_get_keymap(km.mode)
    vim.list_extend(maps, vim.api.nvim_buf_get_keymap(ctx.buf or 0, km.mode))
    for _, m in ipairs(maps) do
      local lhs = pretty_lhs(m.lhs)
      -- Nameless mappings (a Lua callback with no desc) have nothing to show.
      local title = (m.desc and m.desc ~= "") and m.desc or title_from_rhs(m.rhs)
      -- One row per action: a map defined for several modes (e.g. n + t, or
      -- `:map` = normal+visual) is listed once, under its first mode.
      local id = title and (title .. "\0" .. lhs)
      local dup_nvo = km.mode == "x" and m.mode == " "
      local internal = title and (title:match("^which%-key") or title:match("^Nvim builtin$"))
      if id and not internal and not skip_lhs(m.lhs) and not seen[id] and not dup_nvo and not covered[lhs:lower()] then
        seen[id] = true
        table.insert(out, {
          name = title,
          desc = (m.desc and m.desc ~= "" and m.rhs and m.rhs ~= "") and m.rhs or "keymap",
          cat = "Keymap",
          key = km.tag .. lhs,
          _keymap = true,
          _mode = km.mode,
          _lhs = m.lhs,
        })
      end
    end
  end
  return out
end

---Run a mapping as if its keys were typed, in the mode it belongs to.
local function run_keymap(e)
  local keys = vim.api.nvim_replace_termcodes(e._lhs, true, true, true)
  if e._mode == "n" then
    vim.api.nvim_feedkeys(keys, "m", false)
  elseif e._mode == "x" then
    -- reselect the last visual selection, then apply the mapping
    vim.api.nvim_feedkeys("gv" .. keys, "m", false)
  elseif e._mode == "i" then
    vim.api.nvim_feedkeys("a" .. keys, "m", false)
  else
    vim.notify(("%s is a terminal-mode key: press %s inside a terminal"):format(e.name, e.key:gsub("^TERM ", "")))
  end
end

local function applicable(e)
  if not e.ft then
    return true
  end
  local fts = type(e.ft) == "table" and e.ft or { e.ft }
  return vim.tbl_contains(fts, ctx.ft)
end

local function collect()
  local h = load_history()
  local list = {}
  for _, src in ipairs({ M.config.commands, extra, load_user_file() }) do
    for _, e in ipairs(src) do
      if e.name and applicable(e) then
        table.insert(list, e)
      end
    end
  end
  if M.config.include_keymaps then
    local covered = {}
    for _, e in ipairs(list) do
      if e.key then
        covered[e.key:lower()] = true
      end
    end
    -- A strange mapping must never stop the palette from opening.
    local ok, maps = pcall(keymap_entries, covered)
    if ok then
      vim.list_extend(list, maps)
    else
      vim.notify("palette: skipped keymaps (" .. tostring(maps) .. ")", vim.log.levels.WARN)
    end
  end
  for i, e in ipairs(list) do
    e._order = i
    local rec = h[id_of(e)]
    e._last = rec and rec.last or 0
  end
  table.sort(list, function(a, b)
    if a._last ~= b._last then
      return a._last > b._last
    end
    if (a._keymap or false) ~= (b._keymap or false) then
      return not a._keymap
    end
    return a._order < b._order
  end)
  return list
end

function M.run(e)
  local h = load_history()
  local id = id_of(e)
  h[id] = { last = os.time(), count = ((h[id] or {}).count or 0) + 1 }
  save_history()

  if ctx.win and vim.api.nvim_win_is_valid(ctx.win) then
    vim.api.nvim_set_current_win(ctx.win)
  end
  local ok, err = pcall(function()
    if e._keymap then
      run_keymap(e)
    elseif e.lua then
      e.lua(ctx)
    elseif e.cmd then
      vim.cmd(M.expand(e.cmd, "cmd"))
    elseif e.shell then
      require("ide_terms").run(M.expand(e.shell, "shell"), e.term)
    elseif e.keys then
      vim.api.nvim_feedkeys(e.keys, e.remap and "m" or "n", false)
    end
  end)
  if not ok then
    vim.notify(("palette: %s failed\n%s"):format(e.name, err), vim.log.levels.ERROR)
  end
end

function M.open()
  capture_ctx()
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local state = require("telescope.actions.state")
  local entry_display = require("telescope.pickers.entry_display")

  local displayer = entry_display.create({
    separator = " ",
    items = {
      { width = 2 },
      { width = 32 },
      { remaining = true },
      { width = 20, right_justify = true },
    },
  })

  pickers
    .new(require("telescope.themes").get_dropdown({
      layout_config = { width = 0.62, height = 0.55 },
    }), {
      prompt_title = "  Command Palette",
      results_title = "type to filter · Esc/jk → normal (j/k) · ⏎ run · q close",
      finder = finders.new_table({
        results = collect(),
        entry_maker = function(e)
          return {
            value = e,
            ordinal = table.concat({ e.cat or "", e.name, e.desc or "", e.key or "" }, " "),
            display = function(ent)
              local v = ent.value
              return displayer({
                { icons[v.cat] or "󰘳 ", "TelescopeResultsSpecialComment" },
                { v.name, v._last > 0 and "TelescopeResultsIdentifier" or "TelescopeResultsNormal" },
                { v.desc or (v.cat or ""), "TelescopeResultsComment" },
                { v.key or "", "TelescopeResultsConstant" },
              })
            end,
          }
        end,
      }),
      sorter = conf.generic_sorter({}),
      attach_mappings = function(bufnr, map)
        -- <Esc> drops to normal mode (j/k/gg/G/<C-d>/<C-u> to move, <CR> to
        -- run, <Esc> or q to close) instead of closing the palette.
        local to_normal = function()
          vim.cmd.stopinsert()
        end
        map("i", "<Esc>", to_normal)
        map("i", "jk", to_normal) -- same escape as everywhere else
        map("n", "q", actions.close)
        map("i", "<C-j>", actions.move_selection_next)
        map("i", "<C-k>", actions.move_selection_previous)
        actions.select_default:replace(function()
          local sel = state.get_selected_entry()
          actions.close(bufnr)
          if sel then
            vim.schedule(function()
              M.run(sel.value)
            end)
          end
        end)
        return true
      end,
    })
    :find()
end

---Quit the whole NixVIM IDE. Prompts to save/discard unsaved buffers via
---`:confirm qa`; a cancelled prompt is swallowed instead of erroring.
function M.quit()
  vim.schedule(function()
    pcall(vim.cmd, "confirm qa")
  end)
end

---Add entries at runtime (e.g. from a project's exrc).
function M.add(entries)
  vim.list_extend(extra, entries)
end

function M.edit_user_file()
  local f = M.config.user_file
  if vim.fn.filereadable(f) == 0 then
    vim.fn.mkdir(vim.fn.fnamemodify(f, ":h"), "p")
    vim.fn.writefile({
      "-- Personal palette commands (reloaded every time the palette opens).",
      "-- Fields: name, desc, cat, key, ft, and one of cmd / lua / shell / keys.",
      "-- Placeholders in cmd/shell: {file} {relfile} {dir} {root} {line} {word}",
      "return {",
      '  { name = "Hello", desc = "example entry", cmd = "echo \'hello from the palette\'" },',
      '  -- { name = "Tests", cat = "Run", shell = "cd {root} && make test" },',
      "}",
    }, f)
  end
  vim.cmd.edit(vim.fn.fnameescape(f))
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  vim.api.nvim_create_user_command("Palette", M.open, { desc = "Open the command palette" })
end

return M
