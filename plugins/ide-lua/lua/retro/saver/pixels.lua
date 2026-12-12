-- Truecolor pixel layer for screensaver scenes (`mode = "pixels"`).
--
-- Every cell is "▀": its foreground is the top pixel and its background the
-- bottom one, so a W×H terminal is a W×2H image of 24-bit colour, with
-- pixels close to square. Colours are packed ints (0xRRGGBB). At render time
-- they are quantised to 5 bits per channel through a fixed 2×2 ordered
-- dither, which keeps gradients smooth while the set of (top, bottom) pairs,
-- and so the highlight groups, stays small and stable from frame to frame.
--
-- Unlike braille scenes, pixel scenes pick their own colours and draw an
-- opaque picture: they do not follow the colorscheme.
local bit = require("bit")
local band, rshift, lshift = bit.band, bit.rshift, bit.lshift
local floor = math.floor

local M = {}

local api = vim.api
local HALF = "▀" -- 3 bytes
local MAX_GROUPS = 6000

-- (top, bottom) pair -> highlight group, shared by every pixel scene
local groups, ngroups = {}, 0

local function group(fg, bg)
  local key = fg * 16777216 + bg
  local name = groups[key]
  if not name then
    ngroups = ngroups + 1
    name = "RetroPx" .. ngroups
    api.nvim_set_hl(0, name, { fg = fg, bg = bg })
    groups[key] = name
  end
  return name
end

-- ---------------------------------------------------------------------------
-- Colour helpers (exposed to scenes as ctx.c)
-- ---------------------------------------------------------------------------

local function clamp8(v)
  v = floor(v * 255 + 0.5)
  return v < 0 and 0 or (v > 255 and 255 or v)
end

---Pack floats in [0, 1] (clamped) into 0xRRGGBB.
function M.rgb(r, g, b)
  return clamp8(r) * 65536 + clamp8(g) * 256 + clamp8(b)
end

---Unpack 0xRRGGBB into floats in [0, 1].
function M.split(c)
  return rshift(c, 16) / 255, band(rshift(c, 8), 255) / 255, band(c, 255) / 255
end

---"#E3D478" -> r, g, b floats (for palettes; call once in init).
function M.hex(s)
  local n = tonumber(s:gsub("#", ""), 16)
  return M.split(n)
end

function M.mix(a, b, t)
  local ar, ag, ab = M.split(a)
  local br, bg, bb = M.split(b)
  return M.rgb(ar + (br - ar) * t, ag + (bg - ag) * t, ab + (bb - ab) * t)
end

-- ---------------------------------------------------------------------------
-- Pixel buffer
-- ---------------------------------------------------------------------------

local Px = {}
Px.__index = Px

---A pw × ph buffer (pw = columns, ph = 2 × rows).
function M.new(pw, ph)
  local self = setmetatable({ pw = pw, ph = ph, buf = {}, texts = {} }, Px)
  for i = 1, pw * ph do
    self.buf[i] = 0
  end
  return self
end

function Px:clear(c)
  c = c or 0
  local buf = self.buf
  for i = 1, self.pw * self.ph do
    buf[i] = c
  end
  self.texts = {}
end

---Set pixel (x, y) to a packed colour; off-buffer writes are ignored.
function Px:set(x, y, c)
  if x >= 0 and y >= 0 and x < self.pw and y < self.ph then
    self.buf[y * self.pw + x + 1] = c
  end
end

function Px:get(x, y)
  return self.buf[y * self.pw + x + 1] or 0
end

---Text over the picture at cell (row, col), in colour `c`, on the cell's own
---average colour, so it sits in the image instead of punching a hole in it.
function Px:text(row, col, s, c)
  self.texts[#self.texts + 1] = { row, col, s, c }
end

-- 2×2 ordered dither offsets for 5-bit channels (step 8)
local DITHER = { [0] = 0, 4, 6, 2 }

local function quant(c, d)
  local r = rshift(c, 16) + d
  local g = band(rshift(c, 8), 255) + d
  local b = band(c, 255) + d
  r = r > 255 and 255 or r
  g = g > 255 and 255 or g
  b = b > 255 and 255 or b
  return lshift(band(r, 0xF8), 16) + lshift(band(g, 0xF8), 8) + band(b, 0xF8)
end

local function avg(a, b)
  return lshift(rshift(band(a, 0xFF0000) + band(b, 0xFF0000), 17), 16)
    + lshift(rshift(band(a, 0xFF00) + band(b, 0xFF00), 9), 8)
    + rshift(band(a, 0xFF) + band(b, 0xFF), 1)
end

---Draw the buffer (and its texts) into a retro canvas window.
function Px:render(cv)
  if ngroups > MAX_GROUPS then
    -- start over; the groups are redefined as this frame needs them
    groups, ngroups = {}, 0
  end
  local pw, buf = self.pw, self.buf
  local w, h = math.min(cv.w, pw), math.min(cv.h, floor(self.ph / 2))

  local over = {}
  for _, t in ipairs(self.texts) do
    local row = t[1]
    if row >= 0 and row < h then
      over[row] = over[row] or {}
      local col = t[2]
      for ch in t[3]:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if col >= 0 and col < w then
          over[row][col] = { ch, t[4] }
        end
        col = col + 1
      end
    end
  end

  local lines, hls = {}, {}
  for row = 0, h - 1 do
    local top0, bot0 = 2 * row * pw, (2 * row + 1) * pw
    local dt, db = (2 * row) % 2 * 2, (2 * row + 1) % 2 * 2
    local parts, byte = {}, 0
    local run_g, run_start
    local ov = over[row]
    for col = 0, w - 1 do
      local ch, g
      local o = ov and ov[col]
      if o then
        ch = o[1]
        g = group(quant(o[2], 0), quant(avg(buf[top0 + col + 1], buf[bot0 + col + 1]), 0))
      else
        ch = HALF
        local dx = col % 2
        g = group(quant(buf[top0 + col + 1], DITHER[dt + dx]), quant(buf[bot0 + col + 1], DITHER[db + dx]))
      end
      if g ~= run_g then
        if run_g then
          hls[#hls + 1] = { row, run_start, byte, run_g }
        end
        run_g, run_start = g, byte
      end
      parts[#parts + 1] = ch
      byte = byte + #ch
    end
    if run_g then
      hls[#hls + 1] = { row, run_start, byte, run_g }
    end
    lines[row + 1] = table.concat(parts)
  end
  cv:put(lines, hls)
end

return M
