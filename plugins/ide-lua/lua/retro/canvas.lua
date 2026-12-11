-- Full-screen retro canvas: a float that covers the editor and draws either
-- stippled braille dots (2x4 sub-pixels per cell) or styled text.
-- Every colour comes from the active colorscheme (see M.palette).
local M = {}

local api = vim.api
local ns = api.nvim_create_namespace("retro_canvas")

-- ---------------------------------------------------------------------------
-- Palette: derived from the colorscheme, refreshed on every :colorscheme
-- ---------------------------------------------------------------------------

local function get(name)
  local ok, h = pcall(api.nvim_get_hl, 0, { name = name, link = false })
  return ok and h or {}
end

local function blend(a, b, t)
  local function ch(c, s)
    return math.floor(c / s) % 256
  end
  local r = ch(a, 65536) * t + ch(b, 65536) * (1 - t)
  local g = ch(a, 256) * t + ch(b, 256) * (1 - t)
  local bl = ch(a, 1) * t + ch(b, 1) * (1 - t)
  return math.floor(r) * 65536 + math.floor(g) * 256 + math.floor(bl)
end

---Defines RetroBright/Mid/Dim/Bg/Cursor from the current colorscheme.
function M.palette()
  local normal = get("Normal")
  local bright = get("Title").fg or get("Function").fg or normal.fg or 0x7fdbca
  local dim = get("Comment").fg or blend(bright, normal.bg or 0, 0.35)
  local bg = normal.bg -- nil when the theme is transparent (Ghostty)
  local mid = blend(bright, bg or dim, 0.6)

  api.nvim_set_hl(0, "RetroBright", { fg = bright, bold = true })
  api.nvim_set_hl(0, "RetroMid", { fg = mid })
  api.nvim_set_hl(0, "RetroDim", { fg = dim })
  api.nvim_set_hl(0, "RetroBg", { fg = bright, bg = bg }) -- bg=nil -> NONE
  api.nvim_set_hl(0, "RetroBlock", { fg = bright, bg = bg, bold = true })
  api.nvim_set_hl(0, "RetroCursor", { fg = bright, bg = bright, blend = 100 })
  return { bright = bright, mid = mid, dim = dim, bg = bg }
end

M.levels = { "RetroDim", "RetroMid", "RetroBright" }

-- Braille glyph for every 8-bit dot pattern.
local braille = {}
for i = 0, 255 do
  braille[i] = vim.fn.nr2char(0x2800 + i)
end
-- bit for sub-pixel (dx, dy) inside a cell
local dotbit = {
  [0] = { [0] = 0x01, 0x02, 0x04, 0x40 },
  [1] = { [0] = 0x08, 0x10, 0x20, 0x80 },
}

---Deterministic pseudo-random value in [0, 1) for a dot.
function M.hash(x, y, seed)
  local v = math.sin(x * 12.9898 + y * 78.233 + (seed or 0) * 37.719) * 43758.5453
  return v - math.floor(v)
end

-- ---------------------------------------------------------------------------
-- Canvas object
-- ---------------------------------------------------------------------------

local Canvas = {}
Canvas.__index = Canvas

local saved_guicursor

local function hide_cursor()
  if not saved_guicursor then
    saved_guicursor = vim.o.guicursor
    vim.o.guicursor = "a:RetroCursor"
  end
end

local function show_cursor()
  if saved_guicursor then
    vim.o.guicursor = saved_guicursor
    saved_guicursor = nil
  end
end

local function geometry()
  return vim.o.columns, math.max(vim.o.lines - vim.o.cmdheight, 1)
end

---Open (or reuse) the full-screen float.
function M.open()
  M.palette()
  local self = setmetatable({}, Canvas)
  self.buf = api.nvim_create_buf(false, true)
  vim.bo[self.buf].bufhidden = "wipe"
  vim.bo[self.buf].filetype = "retro"
  self.w, self.h = geometry()
  self.win = api.nvim_open_win(self.buf, true, {
    relative = "editor",
    row = 0,
    col = 0,
    width = self.w,
    height = self.h,
    style = "minimal",
    border = "none",
    zindex = 250,
    noautocmd = true,
  })
  local wo = vim.wo[self.win]
  wo.winhighlight = "Normal:RetroBg,NormalFloat:RetroBg,EndOfBuffer:RetroBg"
  wo.wrap = false
  wo.cursorline = false
  wo.winblend = 0
  hide_cursor()
  self:clear()
  return self
end

function Canvas:valid()
  return self.win and api.nvim_win_is_valid(self.win)
end

---Follow a terminal resize.
function Canvas:resize()
  if not self:valid() then
    return
  end
  self.w, self.h = geometry()
  api.nvim_win_set_config(self.win, { relative = "editor", row = 0, col = 0, width = self.w, height = self.h })
end

function Canvas:close()
  show_cursor()
  if self:valid() then
    api.nvim_win_close(self.win, true)
  end
  self.win = nil
end

-- Dot layer ------------------------------------------------------------------

function Canvas:clear()
  self.dots = {}
end

---Dot-space size (2 dots per column, 4 per row).
function Canvas:dot_size()
  return self.w * 2, self.h * 4
end

---Light a dot with an intensity 1..3 (the brightest wins).
function Canvas:dot(x, y, level)
  x, y = math.floor(x + 0.5), math.floor(y + 0.5)
  local dw, dh = self.w * 2, self.h * 4
  if x < 0 or y < 0 or x >= dw or y >= dh then
    return
  end
  local k = y * dw + x
  local cur = self.dots[k]
  if not cur or cur < level then
    self.dots[k] = level
  end
end

---Write lines + highlight runs into the buffer.
---hls: { {row0, col_start_byte, col_end_byte, group}, ... }
function Canvas:put(lines, hls)
  if not self:valid() then
    return
  end
  -- pad to the full height so the float always covers everything
  for i = #lines + 1, self.h do
    lines[i] = ""
  end
  vim.bo[self.buf].modifiable = true
  api.nvim_buf_set_lines(self.buf, 0, -1, false, lines)
  vim.bo[self.buf].modifiable = false
  api.nvim_buf_clear_namespace(self.buf, ns, 0, -1)
  for _, h in ipairs(hls or {}) do
    pcall(api.nvim_buf_set_extmark, self.buf, ns, h[1], h[2], { end_col = h[3], hl_group = h[4] })
  end
end

---Render the dot layer as braille, optionally with text overlays
---({ row0, col0, text, group }).
function Canvas:render(overlays)
  local dw = self.w * 2
  local cells = {} -- cell index -> { bits, level }
  for k, level in pairs(self.dots) do
    local y = math.floor(k / dw)
    local x = k - y * dw
    local cx, cy = math.floor(x / 2), math.floor(y / 4)
    local ci = cy * self.w + cx
    local c = cells[ci]
    if not c then
      c = { 0, 0 }
      cells[ci] = c
    end
    c[1] = bit.bor(c[1], dotbit[x % 2][y % 4])
    if level > c[2] then
      c[2] = level
    end
  end

  local over = {}
  for _, o in ipairs(overlays or {}) do
    over[o[1]] = over[o[1]] or {}
    table.insert(over[o[1]], o)
  end

  local lines, hls = {}, {}
  for row = 0, self.h - 1 do
    local parts, byte = {}, 0
    local run_lvl, run_start = 0, 0
    local col = 0
    local ov = over[row]
    local ovi = ov and 1 or nil
    if ov then
      table.sort(ov, function(a, b)
        return a[2] < b[2]
      end)
    end
    while col < self.w do
      local o = ov and ov[ovi]
      if o and o[2] == col then
        -- flush dot run
        if run_lvl > 0 then
          table.insert(hls, { row, run_start, byte, M.levels[run_lvl] })
          run_lvl = 0
        end
        local text = o[3]
        table.insert(parts, text)
        table.insert(hls, { row, byte, byte + #text, o[4] })
        byte = byte + #text
        col = col + vim.fn.strdisplaywidth(text)
        ovi = ovi + 1
      else
        local c = cells[row * self.w + col]
        local ch, lvl = " ", 0
        if c then
          ch, lvl = braille[c[1]], c[2]
        end
        if lvl ~= run_lvl then
          if run_lvl > 0 then
            table.insert(hls, { row, run_start, byte, M.levels[run_lvl] })
          end
          run_lvl, run_start = lvl, byte
        end
        table.insert(parts, ch)
        byte = byte + #ch
        col = col + 1
      end
    end
    if run_lvl > 0 then
      table.insert(hls, { row, run_start, byte, M.levels[run_lvl] })
    end
    lines[row + 1] = table.concat(parts)
  end
  self:put(lines, hls)
end

-- Text helpers ---------------------------------------------------------------

---Build one line from { {text, group}, ... } segments, centred in `width`
---when `center` is set. Returns text and highlight runs for `row`.
function M.compose(row, segments, width, center)
  local w = 0
  for _, s in ipairs(segments) do
    w = w + vim.fn.strdisplaywidth(s[1])
  end
  local pad = center and math.max(math.floor((width - w) / 2), 0) or 0
  local parts, hls, byte = { string.rep(" ", pad) }, {}, pad
  for _, s in ipairs(segments) do
    table.insert(parts, s[1])
    if s[2] then
      table.insert(hls, { row, byte, byte + #s[1], s[2] })
    end
    byte = byte + #s[1]
  end
  return table.concat(parts), hls
end

-- Cell grid -----------------------------------------------------------------
-- A layer of styled characters at (row, col). Later writes win, so drawing
-- order is stacking order. :overlays() turns it into Canvas:render() runs.

local wcache = {}
local function cw(ch)
  local w = wcache[ch]
  if not w then
    w = vim.fn.strdisplaywidth(ch)
    wcache[ch] = w
  end
  return w
end

local Grid = {}
Grid.__index = Grid

function M.grid(w, h)
  return setmetatable({ w = w, h = h, rows = {} }, Grid)
end

---Write `s` at (row, col); characters outside [lo, hi] columns are clipped.
function Grid:text(row, col, s, group, lo, hi)
  row, col = math.floor(row), math.floor(col)
  if row < 0 or row >= self.h or not s or s == "" then
    return col
  end
  lo = math.max(lo or 0, 0)
  hi = math.min(hi or self.w - 1, self.w - 1)
  local r = self.rows[row]
  if not r then
    r = {}
    self.rows[row] = r
  end
  for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    local w = cw(ch)
    if w > 0 then
      if col >= lo and col + w - 1 <= hi then
        r[col] = { ch, group or "RetroBg" }
        if w == 2 then
          r[col + 1] = false
        end
      end
      col = col + w
    end
  end
  return col
end

---True when `len` cells from (row, col), plus one either side, are empty.
function Grid:free(row, col, len)
  if row < 0 or row >= self.h or col < 1 or col + len >= self.w then
    return false
  end
  local r = self.rows[row]
  if not r then
    return true
  end
  for c = col - 1, col + len do
    if r[c] ~= nil then
      return false
    end
  end
  return true
end

function Grid:overlays()
  local out = {}
  for row, r in pairs(self.rows) do
    local run, rgroup, rstart
    local function flush()
      if run then
        out[#out + 1] = { row, rstart, table.concat(run), rgroup }
        run = nil
      end
    end
    local col = 0
    while col < self.w do
      local c = r[col]
      if c == nil then
        flush()
        col = col + 1
      else
        local ch, grp, step = " ", rgroup or "RetroBg", 1
        if c then
          ch, grp = c[1], c[2]
          if cw(ch) == 2 then
            if r[col + 1] == false then
              step = 2
            else
              ch = " "
            end
          end
        end
        if run and grp == rgroup then
          run[#run + 1] = ch
        else
          flush()
          run, rgroup, rstart = { ch }, grp, col
        end
        col = col + step
      end
    end
    flush()
  end
  return out
end

M.ns = ns
return M
