-- Constellation map: the current folder as a sun, each subfolder a star on a
-- sunflower spiral, and each star's own subfolders as moons orbiting it.
-- Empty folders are single faint dots; deep ones carry a ring of moons.
local canvas = require("retro.canvas")

local M = {}

local GA = 2.39996323 -- golden angle

---panel: { c0, c1, r0, r1 } in cells.
---o: { children, sel, p, tick, count(path), name(path), center_sel, labels, fade }
function M.draw(cv, g, panel, o)
  local x0, x1 = panel.c0 * 2, panel.c1 * 2 + 1
  local y0, y1 = panel.r0 * 4, panel.r1 * 4 + 3
  local mx, my = (x0 + x1) / 2, (y0 + y1) / 2
  local R = math.min((x1 - x0) / 2, (y1 - y0) / 2) - 4
  if R < 12 then
    return
  end
  local p = o.p or 1
  local function dot(x, y, l)
    if x >= x0 and x <= x1 and y >= y0 and y <= y1 then
      cv:dot(x, y, o.fade and 1 or l)
    end
  end

  -- the sky's edge: a dotted ring that draws itself in
  local seg = math.floor(2 * math.pi * R / 5)
  for i = 0, math.floor(seg * math.min(p, 1)) - 1 do
    local a = i / seg * 2 * math.pi - math.pi / 2
    dot(mx + R * math.cos(a), my + R * math.sin(a), 1)
  end

  -- the sun: this folder
  local sl = o.center_sel and 3 or 2
  for dx = -1, 1 do
    for dy = -1, 1 do
      if o.center_sel or dx == 0 or dy == 0 then
        dot(mx + dx, my + dy, sl)
      end
    end
  end

  local n = math.min(#o.children, 60)
  local placed = {}
  for i = 1, n do
    local path = o.children[i]
    local rr = (R - 6) * math.sqrt((i - 0.4) / n) * p
    local a = i * GA + 0.3
    local sx, sy = mx + rr * math.cos(a), my + rr * math.sin(a)
    local on = path == o.sel
    local kids = o.count(path)
    local m = math.min(kids, 8)

    if on then
      -- a bright cross, a full orbit ring, and a tether to the sun
      for k = -3, 3 do
        dot(sx + k, sy, 3)
        dot(sx, sy + k, 3)
      end
      local ro = 4 + m * 0.5
      for k = 0, 27 do
        local b = k / 28 * 2 * math.pi
        dot(sx + (ro + 2) * math.cos(b), sy + (ro + 2) * math.sin(b), 2)
      end
      local dist = math.sqrt((sx - mx) ^ 2 + (sy - my) ^ 2)
      for t = 4, dist - 5, 3 do
        dot(mx + (sx - mx) * t / dist, my + (sy - my) * t / dist, 1)
      end
    elseif kids == 0 then
      dot(sx, sy, 2)
    else
      local l = canvas.hash(i, o.tick or 0, 7) > 0.85 and 3 or 2
      dot(sx, sy, l)
      dot(sx + 1, sy, l)
      dot(sx, sy + 1, l)
      dot(sx + 1, sy + 1, l)
    end
    if m > 0 then
      local ro = 4 + m * 0.5
      local rot = (o.tick or 0) * 0.12 * (i % 2 == 0 and 1 or -1)
      for j = 0, m - 1 do
        local b = rot + j / m * 2 * math.pi
        dot(sx + ro * math.cos(b), sy + ro * math.sin(b), on and 3 or 1)
      end
    end
    placed[#placed + 1] = { sx, sy, path, on, kids }
  end

  if not o.labels or p < 0.98 then
    return
  end
  table.sort(placed, function(a, b)
    return a[4] and not b[4]
  end)
  for _, s in ipairs(placed) do
    local label = require("retro.card").fit(o.name(s[3]), 16)
    local len = vim.fn.strdisplaywidth(label)
    local row, col = math.floor(s[2] / 4), math.floor(s[1] / 2)
    local grp = s[4] and "RetroBright" or "RetroDim"
    local right, left = col + 3, col - 2 - len
    if right + len <= panel.c1 and g:free(row, right, len) then
      g:text(row, right, label, grp)
    elseif left >= panel.c0 and g:free(row, left, len) then
      g:text(row, left, label, grp)
    end
  end
end

return M
