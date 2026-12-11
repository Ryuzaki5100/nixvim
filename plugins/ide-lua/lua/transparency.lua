-- Transparency mode: see-through editor for any colorscheme, tuned live.
--
--   on/off   clears the editor's backgrounds (what gruvbox-material's
--            transparent_background does), so the terminal shows through
--   opacity  how see-through the terminal is: driven live through the
--            terminal itself (Ghostty, kitty, Alacritty, WezTerm)
--   blend    winblend/pumblend of floats and popups over the code
--
--   <leader>ut  panel (retro.glass)     <leader>uT  toggle
--   :Glass      panel                   :GlassToggle
--
-- Every change applies at once and is saved to
-- stdpath("state")/transparency.json (never the repo); running instances
-- follow each other.
local M = {}

local api = vim.api
local uv = vim.uv

M.defaults = { enabled = false, opacity = 85, blend = 10 }

local path = vim.fn.stdpath("state") .. "/transparency.json"
local S -- { enabled, opacity, blend, pos }

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------

local function clamp(n)
  return math.min(math.max(math.floor(n + 0.5), 0), 100)
end

local function read()
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end)
  data = (ok and type(data) == "table") and data or {}
  return vim.tbl_extend("force", vim.deepcopy(M.defaults), data)
end

local function mtime()
  local st = uv.fs_stat(path)
  return st and (st.mtime.sec .. ":" .. st.mtime.nsec) or "-"
end

local last_seen
local save_timer

local function save_now()
  if save_timer then
    save_timer:stop()
  end
  pcall(function()
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.fn.writefile({ vim.json.encode(S) }, path)
  end)
  last_seen = mtime()
end

-- Dragging changes the value every frame; write once it settles.
local function save()
  save_timer = save_timer or uv.new_timer()
  save_timer:stop()
  save_timer:start(300, 0, vim.schedule_wrap(save_now))
end

function M.state()
  S = S or read()
  return S
end

-- ---------------------------------------------------------------------------
-- Highlights
-- ---------------------------------------------------------------------------

-- Superset of ghostty_theme's transparent_groups.
M.groups = {
  "Normal", "NormalNC", "NormalFloat", "FloatBorder", "FloatTitle", "FloatFooter",
  "Pmenu", "Terminal", "EndOfBuffer", "FoldColumn", "Folded", "SignColumn",
  "LineNr", "CursorLineNr", "LineNrAbove", "LineNrBelow", "WinSeparator", "VertSplit",
  "StatusLine", "StatusLineNC", "TabLine", "TabLineFill", "WinBar", "WinBarNC",
  "MsgArea", "WhichKeyFloat", "WhichKeyNormal",
  "TelescopeNormal", "TelescopeBorder", "TelescopePromptNormal", "TelescopePromptBorder",
  "TelescopePromptTitle", "TelescopeResultsNormal", "TelescopeResultsBorder",
  "TelescopePreviewNormal", "TelescopePreviewBorder",
  "NeoTreeNormal", "NeoTreeNormalNC", "NeoTreeVertSplit", "NeoTreeWinSeparator",
  "NeoTreeEndOfBuffer", "NvimTreeNormal", "NvimTreeVertSplit", "NvimTreeEndOfBuffer",
  "BufferLineFill", "BufferLineBackground", "BufferLineSeparator",
  "GitSignsAdd", "GitSignsChange", "GitSignsDelete",
  "DiagnosticSignError", "DiagnosticSignWarn", "DiagnosticSignInfo", "DiagnosticSignHint",
  "NotifyINFOBody", "NotifyERRORBody", "NotifyWARNBody", "NotifyTRACEBody", "NotifyDEBUGBody",
  "NotifyINFOBorder", "NotifyERRORBorder", "NotifyWARNBorder", "NotifyTRACEBorder", "NotifyDEBUGBorder",
}

-- Lookups keep links (link = false would resolve through the current
-- window's winhighlight, e.g. the panel's). A linked group follows its
-- target, which is cleared on its own if it's in the list.
local function clear_backgrounds()
  -- nvim-notify blends toward NotifyBackground; keep it a real colour.
  local normal = api.nvim_get_hl(0, { name = "Normal" })
  if normal.bg then
    api.nvim_set_hl(0, "NotifyBackground", { bg = normal.bg })
  end
  for _, name in ipairs(M.groups) do
    local ok, hl = pcall(api.nvim_get_hl, 0, { name = name })
    if ok and not hl.link and hl.bg then
      hl.bg = nil
      api.nvim_set_hl(0, name, hl)
    end
  end
end

-- ---------------------------------------------------------------------------
-- Float blend
-- ---------------------------------------------------------------------------

local SKIP_FT = { retro = true, glass = true }

local function blend_floats()
  local on = S.enabled
  for _, win in ipairs(api.nvim_list_wins()) do
    local ok, cfg = pcall(api.nvim_win_get_config, win)
    if ok and cfg.relative ~= "" and not SKIP_FT[vim.bo[api.nvim_win_get_buf(win)].filetype] then
      if on then
        vim.wo[win].winblend = S.blend
        vim.w[win].glass = true
      elseif vim.w[win].glass then
        vim.wo[win].winblend = 0
        vim.w[win].glass = nil
      end
    end
  end
  vim.o.pumblend = on and S.blend or 0
end

-- ---------------------------------------------------------------------------
-- Terminal backends: { name, detect(), set(opacity 0..1 | nil = back to normal) }
-- ---------------------------------------------------------------------------

local function sh(cmd)
  pcall(vim.system, cmd, { text = true })
end

local function ghostty_override()
  local base = vim.env.XDG_STATE_HOME
  if not base or base == "" then
    base = (vim.env.HOME or "~") .. "/.local/state"
  end
  return base .. "/ghostty/opacity.ghostty"
end

local function parent_of(pid)
  if vim.fn.has("linux") == 1 then
    local f = io.open("/proc/" .. pid .. "/stat", "r")
    if not f then
      return nil
    end
    local stat = f:read("*l") or ""
    f:close()
    local comm, ppid = stat:match("^%d+ %((.*)%) %S+ (%d+)")
    return tonumber(ppid), comm
  end
  local ok, res = pcall(function()
    return vim.system({ "ps", "-o", "ppid=,comm=", "-p", tostring(pid) }, { text = true }):wait()
  end)
  if not ok or res.code ~= 0 then
    return nil
  end
  local ppid, comm = vim.trim(res.stdout or ""):match("^(%d+)%s+(.+)$")
  return tonumber(ppid), comm
end

local ghostty_pids
local function find_ghostty()
  if ghostty_pids then
    return ghostty_pids
  end
  local pids, seen = {}, {}
  local pid = uv.os_getppid()
  for _ = 1, 24 do
    if not pid or pid <= 1 then
      break
    end
    local ppid, comm = parent_of(pid)
    if comm and vim.fs.basename(comm):match("ghostty") then
      pids[#pids + 1], seen[pid] = pid, true
      break
    end
    pid = ppid
  end
  -- Not a direct ancestor (tmux): every Ghostty reads the same override.
  for _, name in ipairs({ "ghostty", ".ghostty-wrappe" }) do
    local ok, res = pcall(function()
      return vim.system({ "pgrep", "-x", name }, { text = true }):wait()
    end)
    if ok and res.code == 0 then
      for p in (res.stdout or ""):gmatch("%d+") do
        p = tonumber(p)
        if not seen[p] then
          pids[#pids + 1], seen[p] = p, true
        end
      end
    end
  end
  ghostty_pids = pids
  return pids
end

local function osc_user_var(name, value)
  local seq = string.format("\027]1337;SetUserVar=%s=%s\007", name, vim.base64.encode(value))
  if vim.env.TMUX then
    seq = "\027Ptmux;" .. seq:gsub("\027", "\027\027") .. "\027\\"
  end
  pcall(vim.fn.chansend, vim.v.stderr, seq)
end

local remote = vim.env.SSH_CONNECTION ~= nil or vim.env.SSH_TTY ~= nil

M.backends = {
  {
    name = "kitty",
    detect = function()
      return vim.env.KITTY_WINDOW_ID ~= nil
    end,
    set = function(o)
      sh({ "kitty", "@", "set-background-opacity", o and string.format("%.2f", o) or "--reset" })
    end,
    scoped = true,
  },
  {
    name = "alacritty",
    detect = function()
      return vim.env.ALACRITTY_WINDOW_ID ~= nil
    end,
    set = function(o)
      if o then
        sh({ "alacritty", "msg", "config", string.format("window.opacity=%.2f", o) })
      else
        sh({ "alacritty", "msg", "config", "--reset" })
      end
    end,
    scoped = true,
  },
  {
    name = "wezterm",
    detect = function()
      return vim.env.WEZTERM_PANE ~= nil or vim.env.TERM_PROGRAM == "WezTerm"
    end,
    set = function(o)
      osc_user_var("nvim_opacity", o and string.format("%.2f", o) or "")
    end,
    scoped = true,
  },
  {
    name = "ghostty",
    detect = function()
      return require("ghostty_theme").in_ghostty()
    end,
    -- Terminal-wide: an optional `config-file = ?…/opacity.ghostty` include
    -- in the Ghostty config, then a config reload (SIGUSR2). Off removes the
    -- override, so the configured background-opacity comes back.
    set = function(o)
      local file = ghostty_override()
      local want = o and string.format("background-opacity = %.2f", o) or nil
      local have = vim.fn.filereadable(file) == 1 and vim.fn.readfile(file)[1] or nil
      if want == have then
        return
      end
      if want then
        vim.fn.mkdir(vim.fn.fnamemodify(file, ":h"), "p")
        vim.fn.writefile({ want }, file)
      else
        os.remove(file)
      end
      for _, pid in ipairs(find_ghostty()) do
        pcall(uv.kill, pid, "sigusr2")
      end
    end,
  },
}

local backend
function M.backend()
  if backend == nil then
    backend = false
    local forced = vim.g.nixvim_glass_terminal
    for _, b in ipairs(M.backends) do
      if forced == b.name or (not forced and not remote and b.detect()) then
        backend = b
        break
      end
    end
  end
  return backend or nil
end

local term_timer
local UNSET = {}
local term_applied = UNSET

-- A drag fires many values: send the latest at most every ~80 ms.
local function apply_terminal()
  local b = M.backend()
  if not b then
    return
  end
  local o = S.enabled and S.opacity / 100 or nil
  if term_applied == UNSET and not o and b.scoped then
    -- starting with transparency off: a window-scoped terminal is untouched
    term_applied = nil
    return
  end
  if o == term_applied then
    return
  end
  term_timer = term_timer or uv.new_timer()
  if term_timer:get_due_in() > 0 then
    return
  end
  term_timer:start(80, 0, vim.schedule_wrap(function()
    local want = S.enabled and S.opacity / 100 or nil
    if want ~= term_applied then
      term_applied = want
      pcall(b.set, want)
    end
  end))
end

-- ---------------------------------------------------------------------------
-- Apply + API
-- ---------------------------------------------------------------------------

local was_enabled = false

---Make the editor match the state. Turning off restores the colorscheme.
function M.apply()
  M.state()
  if S.enabled then
    clear_backgrounds()
  elseif was_enabled and vim.g.colors_name then
    pcall(vim.cmd.colorscheme, vim.g.colors_name)
  end
  was_enabled = S.enabled
  blend_floats()
  apply_terminal()
  local ok, glass = pcall(require, "retro.glass")
  if ok then
    glass.refresh()
  end
end

local function changed()
  M.apply()
  save()
end

function M.toggle()
  M.state().enabled = not S.enabled
  changed()
end

function M.set_enabled(on)
  M.state().enabled = on
  changed()
end

function M.set_opacity(n)
  M.state().opacity = clamp(n)
  changed()
end

function M.set_blend(n)
  M.state().blend = clamp(n)
  changed()
end

function M.reset()
  local pos = M.state().pos
  S = vim.tbl_extend("force", vim.deepcopy(M.defaults), { enabled = S.enabled, pos = pos })
  changed()
end

---Remember where the panel was dragged to.
function M.set_pos(row, col)
  M.state().pos = { row, col }
  save()
end

function M.flush()
  if save_timer and save_timer:get_due_in() > 0 then
    save_now()
  end
end

function M.open()
  require("retro.glass").open()
end

function M.setup(opts)
  M.defaults = vim.tbl_extend("force", M.defaults, opts or {})
  M.state()
  last_seen = mtime()
  local g = api.nvim_create_augroup("Transparency", { clear = true })

  -- After whatever startup chose the theme (theme_memory, Ghostty).
  api.nvim_create_autocmd("VimEnter", { group = g, once = true, callback = M.apply })
  M.apply()

  api.nvim_create_autocmd("ColorScheme", {
    group = g,
    callback = function()
      if S.enabled then
        clear_backgrounds()
      end
    end,
  })
  api.nvim_create_autocmd({ "WinNew", "BufWinEnter" }, {
    group = g,
    callback = function()
      if S.enabled then
        vim.schedule(blend_floats)
      end
    end,
  })
  api.nvim_create_autocmd("VimLeavePre", {
    group = g,
    callback = function()
      M.flush()
      -- Window-scoped terminals go back to normal for the shell; Ghostty's
      -- override is terminal-wide and stays until changed.
      local b = M.backend()
      if b and b.scoped and S.enabled then
        pcall(b.set, nil)
      end
    end,
  })

  -- Another instance changed the settings: follow.
  local poll = uv.new_timer()
  poll:start(1000, 1000, vim.schedule_wrap(function()
    local m = mtime()
    if m ~= last_seen then
      last_seen = m
      S = read()
      M.apply()
    end
  end))

  api.nvim_create_user_command("Glass", M.open, { desc = "Transparency panel" })
  api.nvim_create_user_command("GlassToggle", M.toggle, { desc = "Toggle transparency" })
end

return M
