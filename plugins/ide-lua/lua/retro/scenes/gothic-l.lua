-- gothic-l: a blackletter capital L floats in the dark while stars drift past
-- in three parallax layers (after drift.lua).
--
-- Layers (back to front): stars · letter body · bevel rim · sheen · clock
-- Light circles the letter once per loop, so the lit edge of every stroke
-- turns slowly around it; a diagonal sheen crosses the letter once per loop.
-- Loop: every motion is periodic in S.period, so frames at 0 and period match.
--
-- The letterform is the capital L of Texturina, a Textura blackletter
-- (c) 2020 The Texturina Project Authors, SIL Open Font License 1.1
-- (https://openfontlicense.org). Its outlines are flattened to polygons,
-- normalised to height 1 (x right, y down), and filled at any terminal size.
local floor, sqrt, cos, sin, pi, min, max = math.floor, math.sqrt, math.cos, math.sin, math.pi, math.min, math.max

local S = { name = "gothic-l", fps = 15, period = 40 }

local ASPECT = 0.756
local OUTLINE = {
  { 0.618, 1.000, 0.607, 1.000, 0.595, 1.000, 0.582, 1.000, 0.569, 0.999, 0.555, 0.999, 0.541, 0.998, 0.526, 0.998, 0.510, 0.997, 0.494, 0.996, 0.477, 0.996, 0.461, 0.995, 0.444, 0.994, 0.426, 0.993, 0.408, 0.992, 0.390, 0.991, 0.372, 0.989, 0.354, 0.988, 0.335, 0.987, 0.317, 0.985, 0.299, 0.984, 0.281, 0.983, 0.263, 0.981, 0.245, 0.980, 0.227, 0.978, 0.209, 0.976, 0.191, 0.975, 0.175, 0.973, 0.158, 0.971, 0.142, 0.970, 0.126, 0.968, 0.111, 0.966, 0.096, 0.964, 0.082, 0.963, 0.068, 0.961, 0.055, 0.959, 0.043, 0.958, 0.031, 0.956, 0.021, 0.955, 0.011, 0.953, 0.001, 0.952, 0.001, 0.949, 0.002, 0.946, 0.002, 0.943, 0.002, 0.941, 0.003, 0.938, 0.004, 0.935, 0.005, 0.932, 0.006, 0.930, 0.007, 0.927, 0.008, 0.925, 0.009, 0.922, 0.010, 0.920, 0.012, 0.918, 0.013, 0.917, 0.014, 0.915, 0.016, 0.913, 0.057, 0.908, 0.064, 0.906, 0.070, 0.905, 0.076, 0.903, 0.082, 0.902, 0.087, 0.900, 0.092, 0.897, 0.096, 0.895, 0.100, 0.892, 0.104, 0.889, 0.107, 0.885, 0.110, 0.881, 0.113, 0.876, 0.115, 0.871, 0.118, 0.865, 0.120, 0.858, 0.121, 0.851, 0.123, 0.843, 0.124, 0.834, 0.125, 0.825, 0.126, 0.814, 0.127, 0.803, 0.127, 0.791, 0.128, 0.778, 0.128, 0.764, 0.128, 0.193, 0.128, 0.183, 0.128, 0.174, 0.129, 0.166, 0.129, 0.157, 0.130, 0.150, 0.131, 0.142, 0.132, 0.136, 0.133, 0.129, 0.134, 0.123, 0.135, 0.118, 0.137, 0.113, 0.138, 0.108, 0.140, 0.104, 0.141, 0.100, 0.143, 0.096, 0.145, 0.093, 0.147, 0.090, 0.148, 0.088, 0.150, 0.085, 0.151, 0.084, 0.152, 0.082, 0.153, 0.081, 0.154, 0.080, 0.155, 0.080, 0.017, 0.080, 0.016, 0.078, 0.014, 0.077, 0.013, 0.075, 0.012, 0.073, 0.010, 0.071, 0.009, 0.069, 0.008, 0.067, 0.006, 0.065, 0.005, 0.063, 0.004, 0.061, 0.003, 0.059, 0.002, 0.056, 0.002, 0.054, 0.001, 0.052, 0.000, 0.049, 0.000, 0.047, 0.002, 0.044, 0.005, 0.042, 0.008, 0.039, 0.011, 0.037, 0.014, 0.034, 0.018, 0.032, 0.022, 0.029, 0.026, 0.026, 0.031, 0.024, 0.035, 0.021, 0.040, 0.019, 0.044, 0.016, 0.049, 0.014, 0.053, 0.012, 0.058, 0.010, 0.062, 0.008, 0.067, 0.006, 0.071, 0.004, 0.075, 0.003, 0.078, 0.002, 0.082, 0.001, 0.085, 0.000, 0.087, 0.000, 0.089, 0.000, 0.403, 0.000, 0.405, 0.002, 0.407, 0.004, 0.409, 0.006, 0.410, 0.008, 0.412, 0.011, 0.413, 0.015, 0.415, 0.018, 0.416, 0.022, 0.418, 0.026, 0.419, 0.030, 0.420, 0.034, 0.420, 0.038, 0.421, 0.042, 0.422, 0.046, 0.422, 0.050, 0.422, 0.054, 0.359, 0.072, 0.352, 0.075, 0.345, 0.077, 0.339, 0.080, 0.333, 0.082, 0.328, 0.085, 0.323, 0.088, 0.318, 0.092, 0.314, 0.095, 0.310, 0.099, 0.307, 0.103, 0.304, 0.107, 0.301, 0.112, 0.298, 0.117, 0.296, 0.122, 0.294, 0.127, 0.293, 0.133, 0.291, 0.139, 0.290, 0.145, 0.289, 0.152, 0.288, 0.160, 0.288, 0.168, 0.287, 0.176, 0.287, 0.185, 0.287, 0.195, 0.287, 0.801, 0.287, 0.810, 0.286, 0.818, 0.286, 0.826, 0.285, 0.833, 0.284, 0.840, 0.282, 0.847, 0.280, 0.854, 0.278, 0.861, 0.276, 0.867, 0.274, 0.873, 0.272, 0.878, 0.270, 0.883, 0.268, 0.887, 0.266, 0.891, 0.263, 0.895, 0.261, 0.898, 0.589, 0.898, 0.672, 0.652, 0.680, 0.652, 0.687, 0.653, 0.694, 0.653, 0.701, 0.654, 0.707, 0.655, 0.714, 0.657, 0.719, 0.659, 0.725, 0.661, 0.730, 0.663, 0.735, 0.665, 0.740, 0.667, 0.744, 0.669, 0.747, 0.671, 0.751, 0.672, 0.753, 0.674, 0.756, 0.676, 0.756, 0.688, 0.755, 0.700, 0.755, 0.712, 0.755, 0.724, 0.754, 0.736, 0.754, 0.748, 0.753, 0.760, 0.752, 0.773, 0.751, 0.785, 0.750, 0.797, 0.749, 0.809, 0.748, 0.820, 0.747, 0.832, 0.746, 0.843, 0.745, 0.854, 0.744, 0.864, 0.742, 0.875, 0.741, 0.884, 0.740, 0.894, 0.739, 0.903, 0.738, 0.911, 0.737, 0.920, 0.735, 0.927, 0.734, 0.935, 0.731, 0.938, 0.728, 0.941, 0.724, 0.944, 0.720, 0.947, 0.716, 0.951, 0.711, 0.954, 0.706, 0.958, 0.700, 0.962, 0.695, 0.965, 0.689, 0.969, 0.683, 0.973, 0.677, 0.976, 0.672, 0.980, 0.666, 0.983, 0.660, 0.986, 0.654, 0.989, 0.648, 0.991, 0.643, 0.994, 0.638, 0.996, 0.633, 0.997, 0.629, 0.998, 0.625, 0.999, 0.621, 1.000, 0.618, 1.000 },
}

-- Other glyphs replace the bundled one, first found wins. Each is a Lua file
-- that returns { aspect, outline } in the same format (screensaver/glyph.py):
--   1. ~/.local/share/nixvim/gothic-l/glyph.lua, a per-machine override
--   2. vim.g.gothic_l_glyph, the Cloister Black L that screensaver.nix
--      extracts at build time from a font it downloads (never committed)
do
  local home = os.getenv("HOME")
  local candidates = {
    home and (home .. "/.local/share/nixvim/gothic-l/glyph.lua"),
    vim and vim.g and vim.g.gothic_l_glyph,
  }
  for k = 1, 2 do
    local path = candidates[k]
    if path then
      local ok, g = pcall(dofile, path)
      if ok and type(g) == "table" and type(g.aspect) == "number" and type(g.outline) == "table" then
        ASPECT, OUTLINE = g.aspect, g.outline
        break
      end
    end
  end
end

function S.init(ctx)
  local dw, dh = ctx.dw, ctx.dh
  local gh = min(dh * 0.80, dw * 0.62 / ASPECT)
  local gwid = gh * ASPECT
  local pad = 3
  local mw, mh = floor(gwid) + pad * 2 + 1, floor(gh) + pad * 2 + 1
  S.gw, S.gh, S.pad, S.mw, S.mh = gwid, gh, pad, mw, mh

  -- mask: dense, 1-based, index ly * mw + lx + 1, filled scanline by
  -- scanline with the nonzero winding rule, as a font rasteriser would
  local mask = {}
  for i = 1, mw * mh do
    mask[i] = 0
  end
  local edges = {}
  for _, c in ipairs(OUTLINE) do
    local n = #c / 2
    for k = 1, n do
      local j = k % n + 1
      edges[#edges + 1] = {
        c[2 * k - 1] * gh + pad, c[2 * k] * gh + pad,
        c[2 * j - 1] * gh + pad, c[2 * j] * gh + pad,
      }
    end
  end
  -- Three sample rows per dot row, and any dot a span touches is filled, so
  -- hairlines thinner than a dot still survive at small terminal sizes.
  for y = 0, mh - 1 do
    for sub = 0.2, 0.8, 0.3 do
      local sy = y + sub
      local xs = {}
      for _, e in ipairs(edges) do
        local y0, y1 = e[2], e[4]
        if (y0 <= sy and y1 > sy) or (y1 <= sy and y0 > sy) then
          xs[#xs + 1] = { e[1] + (sy - y0) / (y1 - y0) * (e[3] - e[1]), y1 > y0 and 1 or -1 }
        end
      end
      table.sort(xs, function(a, b)
        return a[1] < b[1]
      end)
      local wind = 0
      for k = 1, #xs - 1 do
        wind = wind + xs[k][2]
        if wind ~= 0 then
          for x = max(0, floor(xs[k][1])), min(mw - 1, floor(xs[k + 1][1])) do
            mask[y * mw + x + 1] = 1
          end
        end
      end
    end
  end
  -- trace the outline itself too, so no stroke ends or serifs drop out
  for _, e in ipairs(edges) do
    local steps = floor(sqrt((e[3] - e[1]) ^ 2 + (e[4] - e[2]) ^ 2) * 2) + 1
    for s = 0, steps do
      local x = floor(e[1] + (e[3] - e[1]) * s / steps)
      local y = floor(e[2] + (e[4] - e[2]) * s / steps)
      if x >= 0 and x < mw and y >= 0 and y < mh then
        mask[y * mw + x + 1] = 1
      end
    end
  end

  -- chamfer distance to the outside, two passes
  local INF = 1e9
  local dist = {}
  for i = 1, mw * mh do
    dist[i] = mask[i] == 1 and INF or 0
  end
  local function at(x, y)
    if x < 0 or x >= mw or y < 0 or y >= mh then
      return 0
    end
    return dist[y * mw + x + 1]
  end
  for y = 0, mh - 1 do
    for x = 0, mw - 1 do
      local i = y * mw + x + 1
      if dist[i] > 0 then
        dist[i] = min(dist[i], at(x - 1, y) + 1, at(x, y - 1) + 1, at(x - 1, y - 1) + 1.4, at(x + 1, y - 1) + 1.4)
      end
    end
  end
  for y = mh - 1, 0, -1 do
    for x = mw - 1, 0, -1 do
      local i = y * mw + x + 1
      if dist[i] > 0 then
        dist[i] = min(dist[i], at(x + 1, y) + 1, at(x, y + 1) + 1, at(x + 1, y + 1) + 1.4, at(x - 1, y + 1) + 1.4)
      end
    end
  end
  S.mask = mask

  -- per-dot lists for the hot loop: position, outward normal, depth, dither
  local LX, LY, NX, NY, DE, TH, SH = {}, {}, {}, {}, {}, {}, {}
  local n = 0
  local span = gwid + gh * 0.5
  for y = 0, mh - 1 do
    for x = 0, mw - 1 do
      local dv = dist[y * mw + x + 1]
      if dv > 0 then
        local gx = at(x + 1, y) - at(x - 1, y)
        local gy = at(x, y + 1) - at(x, y - 1)
        local l = sqrt(gx * gx + gy * gy)
        n = n + 1
        LX[n], LY[n] = x, y
        NX[n], NY[n] = l > 0 and -gx / l or 0, l > 0 and -gy / l or 0
        DE[n] = dv
        TH[n] = ctx.hash(x, y, ctx.seed)
        SH[n] = (x + y * 0.5) / span -- 0..1 along the sheen's diagonal
      end
    end
  end
  S.n, S.LX, S.LY, S.NX, S.NY, S.DE, S.TH, S.SH = n, LX, LY, NX, NY, DE, TH, SH

  S.stars = {}
  for i = 1, floor(dw * dh / 260) do
    S.stars[i] = {
      x = ctx.hash(i, 2, ctx.seed) * dw,
      y = ctx.hash(i, 3, ctx.seed) * dh,
      depth = 1 + floor(ctx.hash(i, 1, ctx.seed) * 3), -- 1 far .. 3 near
    }
  end
end

function S.draw(cv, g, t, ctx)
  local d = ctx.d
  local P = S.period
  local loop = d.loop(t, P)
  local dw = ctx.dw
  local mw, mh, mask = S.mw, S.mh, S.mask

  -- the letter floats: a slow bob, one rise and fall per loop
  local ox = floor(dw / 2 - S.gw / 2 - S.pad + 0.5)
  local oy = floor(ctx.dh / 2 - S.gh / 2 - S.pad + d.wave(t, P) * ctx.dh * 0.015 + 0.5)

  -- stars: nearer layers move faster and shine brighter; hidden behind the letter.
  -- Each layer crosses the screen a whole number of times per loop.
  for i, s in ipairs(S.stars) do
    local x = floor((s.x - loop * s.depth * dw) % dw)
    local y = floor(s.y)
    local lx, ly = x - ox, y - oy
    local behind = lx >= 0 and lx < mw and ly >= 0 and ly < mh and mask[ly * mw + lx + 1] == 1
    if not behind and ctx.hash(i, floor(t * 3), 5) > 0.06 then
      cv:dot(x, y, s.depth)
    end
  end

  -- light circles the letter once per loop
  local a = 2 * pi * loop
  local lx, ly = cos(a), sin(a) * 0.8 - 0.2
  -- the sheen sweeps the diagonal once per loop, off the letter at both ends
  local sp = loop * 1.8 - 0.4

  local LX, LY, NX, NY, DE, TH, SH = S.LX, S.LY, S.NX, S.NY, S.DE, S.TH, S.SH
  for i = 1, S.n do
    local x, y = ox + LX[i], oy + LY[i]
    local de = DE[i]
    if de <= 1.5 then
      -- bevel rim: bright where the edge faces the light
      local lam = NX[i] * lx + NY[i] * ly
      cv:dot(x, y, lam > 0.25 and 3 or (lam > -0.45 and 2 or 1))
    else
      local band = SH[i] - sp
      if band < 0 then
        band = -band
      end
      local th = TH[i]
      if band < 0.05 then
        if th < 0.6 then
          cv:dot(x, y, band < 0.02 and 3 or 2)
        end
      elseif de < 4 then
        -- inner bevel: denser on the lit side
        local lam = NX[i] * lx + NY[i] * ly
        if th < 0.4 + 0.35 * max(0, lam) then
          cv:dot(x, y, lam > 0.4 and 2 or 1)
        end
      elseif th < 0.34 then
        -- body: a solid mid-dark tone so the letter reads as one shape
        cv:dot(x, y, 1)
      end
    end
  end

  g:text(ctx.h - 2, 2, os.date("%H:%M"), "RetroDim")
end

return S
