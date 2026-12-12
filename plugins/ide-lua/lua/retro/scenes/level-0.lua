-- level-0: an empty fluorescent office bay seen at eye height, the kind
-- that goes on further than any building should. Truecolor (pixel mode).
--
-- A small raytracer, one ray per pixel, cast by column. Every wall stands
-- floor to ceiling, so the wall a column meets is found once, with ceiling
-- above it and carpet below.
--   ceiling  off-white fissured tiles in a T-bar grid; 2x4 ft troffers in
--            uneven lines (some missing, some dead, two stuttering), a
--            louvred return-air grille here and there
--   walls    cream paper that doesn't match from panel to panel (fine dots
--            and a chair rail that just stops on the left, column chevrons
--            and an outlet on the right), a damp line where it meets carpet
--   floor    brown-beige loop carpet with soft water stains; pools of light
--            under every working fixture
--   light    flat, high-key and almost shadowless: a strong ambient term
--            plus each fixture's falloff. The yellow comes from cool light
--            on cream and beige, not from yellow paint
--   distance dissolves into warm milky haze, never into black
-- Over it all: a handheld camcorder (slow sway, vignette, a soft rolling
-- band, REC and a date stamp). Loop: 20 s.
local floor, abs, sqrt, min, max, exp = math.floor, math.abs, math.sqrt, math.min, math.max, math.exp

local S = { name = "level-0", mode = "pixels", fps = 12, period = 20 }

local EYE, CEIL = 1.6, 2.6 -- metres
local TILE = 0.61 -- 2 x 2 ft ceiling tile
local SLOT = 2.44 -- one troffer every 4 tiles along a line
local ROWS = { -1.83, 0.61, 3.05 } -- troffer lines (X), on the tile grid, off-centre
local FAR = 70

-- x-walls stand at X = c between z0..z1; z-walls at Z = c between x0..x1
local WALLS = {
  { axis = "x", c = -1.3, z0 = 1.0, z1 = 4.2, paper = "dots", rail = { 1.6, 3.1 } },
  { axis = "x", c = 1.5, z0 = 0.6, z1 = 3.6, paper = "chevron", outlet = 2.4 },
  { axis = "z", c = 14, x0 = -6.5, x1 = 3.2, paper = "plain", panel = { -1.2, 0.2 } },
  { axis = "x", c = -6.5, z0 = 9, z1 = 14, paper = "dots" },
  { axis = "z", c = 23, x0 = 3.8, x1 = 13, paper = "stripes" },
  { axis = "x", c = 7.5, z0 = 17, z1 = 23, paper = "plain" },
  { axis = "z", c = 31, x0 = -14, x1 = -2, paper = "chevron" },
}

-- Materials (0..1), from the Level Bible palette
local function hex(s)
  local n = tonumber(s:gsub("#", ""), 16)
  return { floor(n / 65536) / 255, floor(n / 256) % 256 / 255, n % 256 / 255 }
end
local WALL = hex("#E3D478") -- cream paper
local WALL_ALT = hex("#D6C458") -- ochre pattern ink
local CARPET_A = hex("#A6975C")
local CARPET_B = hex("#8C7F4C")
local CEILING = hex("#E9E4C6")
local TBAR = hex("#F3F0E2")
local RAIL = hex("#C9A56A") -- honey wood
local OUTLET = hex("#E4D9A6")
local DAMP = hex("#8E7F45")
local LENS = { 1.0, 1.0, 0.96 } -- cool white, blown out
local DEAD = { 0.62, 0.62, 0.57 }
local GRILLE = { 0.55, 0.53, 0.44 }
local HAZE = { 0.93, 0.87, 0.58 } -- warm milky far field

-- Fixture state per (line, slot): 1 lit, 0 missing, -1 dead, 2 stutters.
local function fixture(ri, si)
  local v = math.sin(ri * 91.7 + si * 13.3 + 5.117) * 43758.5453
  v = v - floor(v)
  if v < 0.16 then
    return 0
  elseif v < 0.24 then
    return -1
  elseif v < 0.27 then
    return 2
  end
  return 1
end

function S.init(ctx)
  S.f = ctx.ph * 0.95 -- focal length in pixels (pixels are ~square)
  S.state = {}
  for ri = 1, #ROWS do
    S.state[ri] = {}
    for si = 0, floor(FAR / SLOT) + 2 do
      S.state[ri][si + 1] = fixture(ri, si) -- slot si at si + 1 (dense, 1-based)
    end
  end
  S.state[2][3] = 2 -- a stutterer in plain view
  S.state[3][2] = 2
  -- water stains: smooth noise on a 0.5 m floor grid, bilinear at lookup
  S.stain = {}
  for gz = 1, FAR * 2 + 4 do
    local row = {}
    for gx = 1, 201 do
      row[gx] = ctx.d.noise((gx - 101) * 0.2, gz * 0.2, 3)
    end
    S.stain[gz] = row
  end
  -- fixed per-pixel grain, so the carpet and tiles have tooth without
  -- crawling from frame to frame
  S.grain = {}
  for i = 1, ctx.pw * ctx.ph do
    S.grain[i] = ctx.hash((i - 1) % ctx.pw, floor((i - 1) / ctx.pw), 11) - 0.5
  end
end

-- Light output of a fixture at loop position k: 1 steady; stutterers drop
-- out in short irregular bursts.
local function output(st, ri, si, k, hash)
  if st == 1 then
    return 1
  elseif st ~= 2 then
    return 0
  end
  local tick = floor(k * 240)
  local burst = hash(floor(tick / 10), ri * 17 + si, 3) < 0.35
  if burst and hash(tick, ri * 17 + si, 5) < 0.6 then
    return 0.08
  end
  return 1
end

local function smooth(a, b, x)
  local t = min(max((x - a) / (b - a), 0), 1)
  return t * t * (3 - 2 * t)
end

function S.draw(px, t, ctx)
  local d, hash, c = ctx.d, ctx.hash, ctx.c
  local pw, ph = ctx.pw, ctx.ph
  local k = d.loop(t, S.period)
  local f = S.f
  local state, stain, grain = S.state, S.stain, S.grain

  -- handheld sway (periodic in the loop)
  local vx = pw * 0.5 + d.wave(t, S.period) * pw * 0.012 + d.wave(t, S.period / 3, 0.2) * 1.5
  local vy = ph * 0.40 + d.wave(t, S.period / 2, 0.35) * ph * 0.012
  local hazeb = 0.97 + 0.03 * d.wave(t, S.period / 2) -- far field breathes

  local on = {}
  for ri = 1, #ROWS do
    on[ri] = {}
    for i, st in ipairs(state[ri]) do
      on[ri][i] = output(st, ri, i - 1, k, hash)
    end
  end

  -- Irradiance at (X, Y, Z): flat ambient plus each nearby fixture's falloff.
  -- `up` weights by how much the surface faces the ceiling (1 floor, 0.25 wall).
  local function light(X, Y, Z, up)
    local e = 0
    local si = floor(Z / SLOT)
    local dy = CEIL - Y
    for ri = 1, #ROWS do
      local dx = X - ROWS[ri]
      if dx > -7 and dx < 7 then
        local row = on[ri]
        for s = si - 2, si + 2 do
          local lv = row[s + 1]
          if lv and lv > 0 then
            local dz = Z - (s * SLOT + 1.21)
            local d2 = dx * dx + dy * dy + dz * dz
            e = e + lv * (up * dy / sqrt(d2) + (1 - up) * 0.5) / (1 + 0.5 * d2)
          end
        end
      end
    end
    return 0.58 + 0.75 * e
  end

  local function stainat(X, Z)
    local gx, gz = X * 2 + 101, Z * 2 + 1
    local ix, iz = floor(gx), floor(gz)
    local r0, r1 = stain[iz], stain[iz + 1]
    if not r0 or not r1 or ix < 1 or ix > 200 then
      return 0
    end
    local fx, fz = gx - ix, gz - iz
    local a = r0[ix] + (r0[ix + 1] - r0[ix]) * fx
    local b = r1[ix] + (r1[ix + 1] - r1[ix]) * fx
    return a + (b - a) * fz
  end

  -- final pixel: shaded colour -> haze by distance -> vignette and band
  local band = k * ph * 1.3 - ph * 0.15 -- soft rolling camcorder band
  local buf = px.buf
  local function out(x, y, r, g, b, z)
    local hz = 1 - exp(-max(z - 5, 0) / 34)
    r = r + (HAZE[1] * hazeb - r) * hz
    g = g + (HAZE[2] * hazeb - g) * hz
    b = b + (HAZE[3] * hazeb - b) * hz
    local u, v = (x - pw / 2) / pw, (y - ph / 2) / ph
    local vig = 1 - 0.55 * (u * u + v * v)
    local bd = abs(y - band)
    if bd < 6 then
      vig = vig * (1.035 - bd * 0.006)
    end
    buf[y * pw + x + 1] = c.rgb(r * vig, g * vig, b * vig)
  end

  for x = 0, pw - 1 do
    local rx = (x - vx) / f
    -- the wall this column meets
    local wz, wall, wu = FAR, nil, nil
    for i = 1, #WALLS do
      local w = WALLS[i]
      if w.axis == "x" then
        if rx ~= 0 then
          local z = w.c / rx
          if z > 0.3 and z < wz and z >= w.z0 and z <= w.z1 then
            wz, wall, wu = z, w, z
          end
        end
      elseif w.c < wz then
        local xx = rx * w.c
        if xx >= w.x0 and xx <= w.x1 then
          wz, wall, wu = w.c, w, xx
        end
      end
    end
    local ytop = vy - f * (CEIL - EYE) / wz
    local ybot = vy + f * EYE / wz

    -- ceiling
    for y = 0, min(floor(ytop), ph - 1) do
      local z = (CEIL - EYE) * f / (vy - y)
      local X = rx * z
      local ps = z / f -- pixel footprint, metres
      local col, e = CEILING, 0.84 -- recessed troffers throw little light up: flat and pale
      local ri = 0
      for r = 1, #ROWS do
        if abs(X - ROWS[r]) < 0.3 then
          ri = r
        end
      end
      local si = floor(z / SLOT)
      local dz = z - si * SLOT
      local st = ri > 0 and dz > 0.6 and dz < 1.82 and state[ri][si + 1] or 0
      local tx, tz = (X / TILE) % 1 * TILE, (z / TILE) % 1 * TILE
      local lw = max(0.025, ps)
      if st ~= 0 then
        local lv = on[ri][si + 1]
        if lv > 0.5 then
          -- prismatic lens: blown-out white with a faint grid, a metal rim
          local rim = abs(X - ROWS[ri]) > 0.26 or dz < 0.64 or dz > 1.78
          col, e = LENS, rim and 1.0 or (1.25 - 0.06 * ((X * 40) % 1 < 0.5 and 1 or 0))
        else
          col, e = DEAD, 0.55 + 0.3 * lv
        end
      elseif tx < lw or tz < lw then
        local cov = 0.025 / lw -- the grid thins into the tiles with distance
        col = { CEILING[1] + (TBAR[1] - CEILING[1]) * cov, CEILING[2] + (TBAR[2] - CEILING[2]) * cov, TBAR[3] }
        e = e * (1 + 0.08 * cov)
      elseif hash(floor(X / TILE), floor(z / TILE), 21) < 0.03 then
        col = GRILLE -- louvred return-air grille, dusty
        if (tz * 14) % 1 < 0.4 then
          e = e * 0.7
        end
      end
      local gi = grain[y * pw + x + 1] * 0.06 * (1 - min(z / 12, 1))
      out(x, y, col[1] * (e + gi), col[2] * (e + gi), col[3] * (e + gi), z)
    end

    -- wall
    if wall then
      local ps = wz / f
      local p = wall.paper
      local e0, e1 = wall.z0 or wall.x0, wall.z1 or wall.x1
      local edge = abs(wu - e0) < ps * 1.2 or abs(wu - e1) < ps * 1.2
      local wx = wall.axis == "x" and wall.c or wu
      local wzz = wall.axis == "x" and wu or wall.c
      local rail = wall.rail and wu > wall.rail[1] and wu < wall.rail[2]
      local outlet = wall.outlet and abs(wu - wall.outlet) < 0.04
      local stripes = p == "stripes" or (wall.panel and wu > wall.panel[1] and wu < wall.panel[2])
      local ccol = (wu * 3.2) % 1
      for y = max(floor(ytop) + 1, 0), min(floor(ybot), ph - 1) do
        local wy = EYE - (y - vy) / f * wz
        local ink = 0
        if p == "dots" and (wu * 9) % 1 < 0.3 and (wy * 9) % 1 < 0.3 then
          ink = 0.55 * min(1, 0.012 / ps) -- tiny dots fade to a tint far off
        elseif p == "chevron" and (ccol < 0.08 or abs(((wy * 3.2 + abs(ccol - 0.5)) % 0.5) - 0.25) < 0.04) then
          ink = 0.6
        elseif stripes and (wu * 6) % 1 < 0.35 and (p == "stripes" or wy < 2.1) then
          ink = 0.5
        end
        local r = WALL[1] + (WALL_ALT[1] - WALL[1]) * ink
        local g = WALL[2] + (WALL_ALT[2] - WALL[2]) * ink
        local b = WALL[3] + (WALL_ALT[3] - WALL[3]) * ink
        local e = light(wx, wy, wzz, 0.25)
        if rail and abs(wy - 0.8) < 0.018 + ps * 0.5 then
          r, g, b = RAIL[1], RAIL[2], RAIL[3]
          e = e * (wy > 0.8 and 1.08 or 0.85) -- lit top edge, shadowed lip
        elseif outlet and abs(wy - 0.3) < 0.055 then
          r, g, b = OUTLET[1], OUTLET[2], OUTLET[3]
          local o = wu - wall.outlet
          if abs(wy - 0.3) < 0.03 and (abs(o + 0.012) < 0.004 or abs(o - 0.012) < 0.004) then
            e = e * 0.4 -- the slots
          end
        elseif wy < 0.06 + ps then
          r, g, b = DAMP[1], DAMP[2], DAMP[3] -- paper wicking up moisture, no skirting
        end
        e = e * (0.86 + 0.14 * smooth(0, 0.5, wy)) -- floor corner slightly dimmer
        if edge then
          e = e * 0.82 -- the cut edge of a free-standing panel
        end
        out(x, y, r * e, g * e, b * e, wz)
      end
    else
      for y = max(floor(ytop) + 1, 0), min(floor(ybot), ph - 1) do
        out(x, y, HAZE[1], HAZE[2], HAZE[3], FAR)
      end
    end

    -- carpet
    for y = max(floor(ybot) + 1, 0), ph - 1 do
      local z = EYE * f / (y - vy)
      local X = rx * z
      local mixv = smooth(0.35, 0.7, stainat(X * 0.5 + 40, z * 0.5))
      local wet = smooth(0.56, 0.7, stainat(X, z)) * 0.24 -- soft-edged water clouds
      local gi = grain[y * pw + x + 1] * 0.14 * (1 - min(z / 9, 1)) -- loop pile, near only
      local e = light(X, 0, z, 1) * (1 - wet) * (1 + gi)
      out(
        x,
        y,
        (CARPET_A[1] + (CARPET_B[1] - CARPET_A[1]) * mixv) * e,
        (CARPET_A[2] + (CARPET_B[2] - CARPET_A[2]) * mixv) * e,
        (CARPET_A[3] + (CARPET_B[3] - CARPET_A[3]) * mixv) * e,
        z
      )
    end
  end

  -- camcorder overlay
  if floor(t) % 2 == 0 then
    px:text(1, 2, "●", 0xE0402A)
  end
  px:text(1, 4, "REC", 0xF4F1E4)
  px:text(floor(ph / 2) - 2, pw - 21, os.date("%b %d %Y %H:%M"):upper(), 0xF4F1E4)
end

return S
