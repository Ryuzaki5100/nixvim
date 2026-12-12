-- Drawing helpers for screensaver scenes, in braille dot space (ctx.dw x
-- ctx.dh, 2x4 dots per cell, so dots are roughly square). Every shape takes a
-- level (1 dim, 2 mid, 3 bright) and an optional density in [0, 1]: below 1
-- the shape is stippled through a stable hash, which is how shading and
-- fog are done. Pass `seed` to make the stipple pattern shimmer per frame.
--
--   local d = ctx.d
--   d.disc(cx, cy, r, r, 2, 0.4)          -- half-lit filled circle
--   d.line(0, hy, ctx.dw, hy, 1)          -- horizon
--   d.fill(x0, y0, x1, y1, function(x, y) -- anything else: per-dot shader
--     return d.noise(x / 20, y / 10, t) > 0.6 and 2 or nil
--   end)
local M = {}

local floor, sin, cos, pi = math.floor, math.sin, math.cos, math.pi

function M.bind(cv, ctx)
  local hash = ctx.hash
  local d = {}

  local function plot(x, y, lvl, density, seed)
    if not density or density >= 1 or hash(floor(x), floor(y), seed or ctx.seed) < density then
      cv:dot(x, y, lvl)
    end
  end
  d.dot = plot

  function d.line(x1, y1, x2, y2, lvl, density, seed)
    local n = math.max(math.abs(x2 - x1), math.abs(y2 - y1), 1)
    for i = 0, n do
      local p = i / n
      plot(x1 + (x2 - x1) * p, y1 + (y2 - y1) * p, lvl, density, seed)
    end
  end

  ---Outline; a0/a1 (radians, default full turn) draw an arc.
  function d.ellipse(cx, cy, rx, ry, lvl, density, a0, a1, seed)
    a0, a1 = a0 or 0, a1 or 2 * pi
    local n = math.max(floor((rx + ry) * 2 * (a1 - a0) / pi), 8)
    for i = 0, n do
      local a = a0 + (a1 - a0) * i / n
      plot(cx + rx * cos(a), cy + ry * sin(a), lvl, density, seed)
    end
  end

  ---Per-dot shader over a box: fn(x, y) returns a level (or nil for none).
  function d.fill(x0, y0, x1, y1, fn)
    x0, y0 = math.max(floor(x0), 0), math.max(floor(y0), 0)
    x1, y1 = math.min(floor(x1), ctx.dw - 1), math.min(floor(y1), ctx.dh - 1)
    for y = y0, y1 do
      for x = x0, x1 do
        local lvl = fn(x, y)
        if lvl and lvl > 0 then
          cv:dot(x, y, lvl)
        end
      end
    end
  end

  function d.rect(x0, y0, x1, y1, lvl, density, seed)
    d.fill(x0, y0, x1, y1, function(x, y)
      return (not density or hash(x, y, seed or ctx.seed) < density) and lvl or nil
    end)
  end

  function d.disc(cx, cy, rx, ry, lvl, density, seed)
    d.fill(cx - rx, cy - ry, cx + rx, cy + ry, function(x, y)
      local u, v = (x - cx) / rx, (y - cy) / ry
      if u * u + v * v <= 1 and (not density or hash(x, y, seed or ctx.seed) < density) then
        return lvl
      end
    end)
  end

  ---Filled polygon, pts = { {x, y}, … } (even-odd rule).
  function d.poly(pts, lvl, density, seed)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(pts) do
      x0, y0 = math.min(x0, p[1]), math.min(y0, p[2])
      x1, y1 = math.max(x1, p[1]), math.max(y1, p[2])
    end
    d.fill(x0, y0, x1, y1, function(x, y)
      if M.inside(pts, x + 0.5, y + 0.5) and (not density or hash(x, y, seed or ctx.seed) < density) then
        return lvl
      end
    end)
  end

  d.inside = M.inside
  d.noise = M.noise
  d.wave = M.wave
  d.loop = M.loop
  d.smooth = M.smooth
  return d
end

function M.inside(pts, x, y)
  local c, j = false, #pts
  for i = 1, #pts do
    local xi, yi, xj, yj = pts[i][1], pts[i][2], pts[j][1], pts[j][2]
    if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then
      c = not c
    end
    j = i
  end
  return c
end

local function h(x, y, z)
  local v = sin(x * 12.9898 + y * 78.233 + z * 37.719) * 43758.5453
  return v - floor(v)
end

function M.smooth(p)
  return p * p * (3 - 2 * p)
end

---Smooth value noise in [0, 1); z animates it (pass t * speed).
function M.noise(x, y, z)
  z = z or 0
  local xi, yi, zi = floor(x), floor(y), floor(z)
  local xf, yf, zf = M.smooth(x - xi), M.smooth(y - yi), M.smooth(z - zi)
  local function lerp(a, b, p)
    return a + (b - a) * p
  end
  local function plane(zz)
    return lerp(lerp(h(xi, yi, zz), h(xi + 1, yi, zz), xf), lerp(h(xi, yi + 1, zz), h(xi + 1, yi + 1, zz), xf), yf)
  end
  return lerp(plane(zi), plane(zi + 1), zf)
end

---sin wave over a seamless loop: period seconds, optional phase offset (0..1).
function M.wave(t, period, phase)
  return sin(2 * pi * (t / period + (phase or 0)))
end

---Position in a loop, 0..1.
function M.loop(t, period)
  return (t / period) % 1
end

return M
