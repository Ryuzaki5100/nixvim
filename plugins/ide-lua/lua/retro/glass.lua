-- Transparency panel: a small retro float with the on/off switch and two
-- sliders, in the folder picker's colours. Every key, click and drag applies
-- at once (see transparency.lua for what each control does).
--
-- ╭──────── ░▒▓ GLASS ▓▒░ ────────╮
-- │ ▸ MODE     [■ ON ]  ghostty    │
-- │   OPACITY  ▕██████████░░░░▏ 72%│
-- │   BLEND    ▕██░░░░░░░░░░░░▏ 15%│
-- ╰───────────────────────────────╯
--
--   j / k      row                 h / l   -5 / +5   (MODE: off / on)
--   H / L      -1 / +1             0-9     preset (0 = 100%)
--   Space / t  on/off              r       reset to defaults
--   mouse      click/drag a bar, click MODE, drag the border to move,
--              wheel over a bar    q / Esc / Enter   close
local canvas = require("retro.canvas")
local anim = require("retro.anim")

local M = {}

local api = vim.api
local ns = api.nvim_create_namespace("retro_glass")

local W, H = 44, 7
local BAR = 20
local BAR_COL = 14 -- 1-based text column of the first bar cell
local ROWS = { "MODE", "OPACITY", "BLEND" } -- buffer lines 2..4

local P -- open panel: { buf, win, sel, drag }

local function t()
  return require("transparency")
end

local function dw(s)
  return vim.fn.strdisplaywidth(s)
end

local function pad(s, w)
  return s .. string.rep(" ", math.max(w - dw(s), 0))
end

local function bar(pct)
  local fill = math.floor(pct / 100 * BAR + 0.5)
  return string.rep("█", fill), string.rep("░", BAR - fill)
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------

---Build a line from { {text, group}, ... }; returns text and highlight runs.
local function line(row, segs)
  local parts, hls, byte = {}, {}, 0
  for _, s in ipairs(segs) do
    parts[#parts + 1] = s[1]
    if s[2] then
      hls[#hls + 1] = { row, byte, byte + #s[1], s[2] }
    end
    byte = byte + #s[1]
  end
  return table.concat(parts), hls
end

local function render(p)
  if not (P and api.nvim_win_is_valid(P.win)) then
    return
  end
  p = p or 1
  local st = t().state()
  local lines, hls = { "" }, {}
  for i, name in ipairs(ROWS) do
    local sel = P.sel == i
    local label = pad(anim.decode(name, p, i), 8)
    local segs = {
      { sel and " ▸ " or "   ", "RetroBright" },
      { label .. " ", sel and "RetroBright" or "RetroMid" },
    }
    if i == 1 then
      local b = t().backend()
      segs[#segs + 1] = { st.enabled and "[■ ON ]" or "[□ OFF]", st.enabled and "RetroBright" or "RetroDim" }
      segs[#segs + 1] = { "  " .. (b and b.name or "terminal n/a"), "RetroDim" }
    else
      local v = i == 2 and st.opacity or st.blend
      local on, off = bar(v)
      local live = st.enabled and "RetroBright" or "RetroDim"
      segs[#segs + 1] = { "▕", "RetroDim" }
      segs[#segs + 1] = { on, live }
      segs[#segs + 1] = { off, "RetroDim" }
      segs[#segs + 1] = { "▏ ", "RetroDim" }
      segs[#segs + 1] = { string.format("%3d%%", v), sel and "RetroBright" or "RetroMid" }
    end
    local text, h = line(i, segs)
    lines[#lines + 1] = text
    vim.list_extend(hls, h)
  end
  lines[#lines + 1] = ""
  for _, help in ipairs({
    "   h/l ±5  H/L ±1  j/k row  ␣ on/off",
    "   0-9 preset  r reset  drag bars  q close",
  }) do
    lines[#lines + 1] = help
    hls[#hls + 1] = { #lines - 1, 0, #help, "RetroDim" }
  end

  vim.bo[P.buf].modifiable = true
  api.nvim_buf_set_lines(P.buf, 0, -1, false, lines)
  vim.bo[P.buf].modifiable = false
  api.nvim_buf_clear_namespace(P.buf, ns, 0, -1)
  for _, h in ipairs(hls) do
    pcall(api.nvim_buf_set_extmark, P.buf, ns, h[1], h[2], { end_col = h[3], hl_group = h[4] })
  end
  pcall(api.nvim_win_set_cursor, P.win, { P.sel + 1, 0 })
end

---Redraw after any change (also called by transparency.apply()).
---canvas.palette() from an ordinary window: highlight lookups inside the
---panel resolve Normal through its own winhighlight (RetroBg).
local function palette()
  for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_config(w).relative == "" then
      return api.nvim_win_call(w, canvas.palette)
    end
  end
  canvas.palette()
end

function M.refresh()
  if P and api.nvim_win_is_valid(P.win) then
    palette() -- RetroBg follows Normal, so the panel turns clear too
    if not anim.busy() then
      render()
    end
  end
end

-- ---------------------------------------------------------------------------
-- Controls
-- ---------------------------------------------------------------------------

local function value(i)
  local st = t().state()
  return i == 3 and st.blend or st.opacity
end

local function set(i, v)
  if i == 3 then
    t().set_blend(v)
  else
    t().set_opacity(v)
  end
end

local function nudge(d)
  if P.sel == 1 then
    t().set_enabled(d > 0)
  else
    set(P.sel, value(P.sel) + d)
  end
end

local function from_col(i, col)
  set(i, (col - BAR_COL) / (BAR - 1) * 100)
end

local function close()
  if not P then
    return
  end
  local p = P
  P = nil
  anim.cancel()
  pcall(api.nvim_del_augroup_by_name, "RetroGlass")
  t().flush()
  if api.nvim_win_is_valid(p.win) then
    api.nvim_win_close(p.win, true)
  end
end

-- Mouse ----------------------------------------------------------------------

local function press()
  local m = vim.fn.getmousepos()
  if m.winid ~= P.win then
    -- a click elsewhere: close and let it land where it was aimed
    close()
    api.nvim_feedkeys(vim.keycode("<LeftMouse>"), "n", false)
    return
  end
  local row, col = m.winrow - 1, m.wincol - 1 -- text coords (border is 1)
  P.origin = { m.screenrow - m.winrow, m.screencol - m.wincol }
  local i = row - 1
  if i == 1 then
    P.sel = 1
    t().toggle()
  elseif i == 2 or i == 3 then
    P.sel = i
    P.drag = { kind = "bar", i = i }
    from_col(i, col)
  else
    local cfg = api.nvim_win_get_config(P.win)
    P.drag = { kind = "move", sr = m.screenrow, sc = m.screencol, row = cfg.row, col = cfg.col }
  end
end

local function drag()
  local d = P and P.drag
  if not d then
    return
  end
  local m = vim.fn.getmousepos()
  if d.kind == "bar" then
    from_col(d.i, m.screencol - P.origin[2] - 1)
  else
    local row = math.min(math.max(d.row + m.screenrow - d.sr, 0), math.max(vim.o.lines - H - 3, 0))
    local col = math.min(math.max(d.col + m.screencol - d.sc, 0), math.max(vim.o.columns - W - 2, 0))
    api.nvim_win_set_config(P.win, { relative = "editor", row = row, col = col })
    d.to = { row, col }
  end
end

local function release()
  local d = P and P.drag
  if d and d.kind == "move" and d.to then
    t().set_pos(d.to[1], d.to[2])
  end
  if P then
    P.drag = nil
  end
end

local function wheel(dir)
  local m = vim.fn.getmousepos()
  local i = m.winid == P.win and (m.winrow - 2) or P.sel
  if i == 2 or i == 3 then
    P.sel = i
    set(i, value(i) + dir)
  end
end

local function map_keys(buf)
  local function m(keys, fn)
    for _, k in ipairs(type(keys) == "table" and keys or { keys }) do
      vim.keymap.set("n", k, fn, { buffer = buf, nowait = true, silent = true })
    end
  end
  m({ "j", "<Down>", "<Tab>" }, function()
    P.sel = P.sel % #ROWS + 1
    render()
  end)
  m({ "k", "<Up>", "<S-Tab>" }, function()
    P.sel = (P.sel - 2) % #ROWS + 1
    render()
  end)
  m({ "l", "<Right>" }, function()
    nudge(5)
  end)
  m({ "h", "<Left>" }, function()
    nudge(-5)
  end)
  m("L", function()
    nudge(1)
  end)
  m("H", function()
    nudge(-1)
  end)
  m({ "<Space>", "t" }, function()
    t().toggle()
  end)
  for n = 0, 9 do
    m(tostring(n), function()
      set(P.sel == 3 and 3 or 2, n == 0 and 100 or n * 10)
    end)
  end
  m("r", function()
    t().reset()
  end)
  m({ "q", "<Esc>", "<CR>" }, close)

  m({ "<LeftMouse>", "<2-LeftMouse>" }, press)
  m("<LeftDrag>", drag)
  m("<LeftRelease>", release)
  m("<ScrollWheelUp>", function()
    wheel(1)
  end)
  m("<ScrollWheelDown>", function()
    wheel(-1)
  end)
end

-- ---------------------------------------------------------------------------
-- Open
-- ---------------------------------------------------------------------------

function M.open()
  if P then
    return api.nvim_set_current_win(P.win)
  end
  canvas.palette()
  local st = t().state()
  local row = math.floor((vim.o.lines - H) / 2) - 1
  local col = math.floor((vim.o.columns - W) / 2)
  if st.pos then
    row = math.min(math.max(st.pos[1], 0), math.max(vim.o.lines - H - 3, 0))
    col = math.min(math.max(st.pos[2], 0), math.max(vim.o.columns - W - 2, 0))
  end

  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "glass"
  local win = api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = W,
    height = H,
    style = "minimal",
    border = "rounded",
    title = { { " ░▒▓ GLASS ▓▒░ ", "RetroBright" } },
    title_pos = "center",
    zindex = 200,
  })
  local wo = vim.wo[win]
  wo.winhighlight = "Normal:RetroBg,NormalFloat:RetroBg,FloatBorder:RetroMid,EndOfBuffer:RetroBg"
  wo.wrap = false
  wo.cursorline = false
  wo.winblend = 0
  P = { buf = buf, win = win, sel = 2 }
  map_keys(buf)

  local group = api.nvim_create_augroup("RetroGlass", { clear = true })
  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      vim.schedule(M.refresh)
    end,
  })
  api.nvim_create_autocmd("WinLeave", {
    group = group,
    callback = function()
      if P and api.nvim_get_current_win() == P.win then
        vim.schedule(function()
          if P and api.nvim_get_current_win() ~= P.win then
            close()
          end
        end)
      end
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = buf,
    callback = function()
      if P and P.buf == buf then
        P = nil
        pcall(api.nvim_del_augroup_by_name, "RetroGlass")
        t().flush()
      end
    end,
  })

  anim.run(260, render, render)
end

return M
