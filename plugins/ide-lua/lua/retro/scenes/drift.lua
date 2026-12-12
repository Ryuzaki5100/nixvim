-- Demo scene: a stippled planet turning slowly while stars drift past in
-- three parallax layers. Proves the scene contract (see README.md here).
local sqrt, atan2, pi, floor = math.sqrt, math.atan2, math.pi, math.floor

local S = { name = "drift", fps = 15, period = 40 }

function S.init(ctx)
  S.stars = {}
  local n = floor(ctx.dw * ctx.dh / 260)
  for i = 1, n do
    local depth = 1 + floor(ctx.hash(i, 1, ctx.seed) * 3) -- 1 far .. 3 near
    S.stars[i] = { x = ctx.hash(i, 2, ctx.seed) * ctx.dw, y = ctx.hash(i, 3, ctx.seed) * ctx.dh, depth = depth }
  end
end

function S.draw(cv, g, t, ctx)
  local d = ctx.d

  -- stars: nearer layers move faster and shine brighter; a few twinkle
  for i, s in ipairs(S.stars) do
    local x = (s.x - t * s.depth * s.depth * 1.5) % ctx.dw
    if ctx.hash(i, floor(t * 3), 5) > 0.06 then
      cv:dot(x, s.y, s.depth)
    end
  end

  -- planet: lit from the upper left, meridians rotating with time
  local r = math.min(ctx.dh * 0.34, ctx.dw * 0.22)
  local cx, cy = ctx.dw * 0.62, ctx.dh * 0.52
  local rot = 2 * pi * d.loop(t, S.period)
  d.fill(cx - r, cy - r, cx + r, cy + r, function(x, y)
    local u, v = (x - cx) / r, (y - cy) / r
    local q = u * u + v * v
    if q > 1 then
      return nil
    end
    local z = sqrt(1 - q)
    local light = math.max(0, -0.55 * u - 0.45 * v + 0.7 * z)
    local lon = (atan2(u, z) + rot) / (2 * pi) * 8
    local lat = v * 3
    local grid = math.abs(lon - floor(lon + 0.5)) < 0.035 * z or math.abs(lat - floor(lat + 0.5)) < 0.03
    if grid and ctx.hash(x, y, ctx.frame) < 0.85 then
      return light > 0.35 and 3 or 2
    end
    if ctx.hash(x, y, ctx.seed) < light * light * 0.35 then
      return light > 0.65 and 2 or 1
    end
  end)
  -- ring: back half hidden behind the planet, front half over it
  local rx, ry = r * 1.75, r * 0.32
  for a = pi, 2 * pi, 1 / rx do
    local x, y = cx + rx * math.cos(a), cy + ry * math.sin(a)
    if ((x - cx) / r) ^ 2 + ((y - cy) / r) ^ 2 > 1 then
      d.dot(x, y, 1, 0.5)
    end
  end
  d.ellipse(cx, cy, rx, ry, 3, 0.8, 0, pi)

  g:text(ctx.h - 2, 2, os.date("%H:%M"), "RetroDim")
end

return S
