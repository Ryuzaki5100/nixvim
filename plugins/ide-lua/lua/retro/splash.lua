-- NIXVIM boot intro: cursor -> boot log -> stippled globe -> wordmark ->
-- dissolve to the X -> scatter. About 4 s; any key skips to the end.
local canvas = require("retro.canvas")
local hash = canvas.hash

local M = {}

local api = vim.api
local FPS = 30

-- Timeline (seconds, before speed scaling)
local T = {
  cursor = 0.2,
  log_end = 1.2,
  globe_end = 2.2,
  text_start = 2.0,
  text_end = 2.6,
  hold_end = 3.2,
  dissolve_end = 3.7,
  total = 4.0,
}

local function clamp(v, a, b)
  return math.max(a, math.min(b, v))
end

local function phase(t, a, b)
  return clamp((t - a) / (b - a), 0, 1)
end

local function ease(p)
  return 1 - (1 - p) ^ 3
end

-- ---------------------------------------------------------------------------
-- Boot log, built from the real config
-- ---------------------------------------------------------------------------

local function boot_lines()
  local v = vim.version()
  local lines = {
    { "NIXVIM KERNEL v" .. ("%d.%d.%d"):format(v.major, v.minor, v.patch), "BOOT" },
    { "Mounting " .. vim.fn.fnamemodify(vim.fn.getcwd(), ":~"), "OK" },
  }
  local seen = {}
  for _, p in ipairs(vim.api.nvim_list_runtime_paths()) do
    local name = p:match("/pack/[^/]+/start/([^/]+)$")
    if name and not seen[name] then
      seen[name] = true
      name = name:gsub("^vimplugin%-", ""):gsub("%-[%d%.]+.*$", "")
      table.insert(lines, { "Loading " .. name .. " module", "COMPLETE" })
    end
  end
  local ok, cfgs = pcall(function()
    return vim.tbl_keys(vim.lsp._enabled_configs or {})
  end)
  if ok then
    table.sort(cfgs)
    for _, s in ipairs(cfgs) do
      table.insert(lines, { "Linking LSP " .. s, "READY" })
    end
  end
  table.insert(lines, { "Colorscheme " .. (vim.g.colors_name or "default"), "APPLIED" })
  table.insert(lines, { "Calibrating phosphor matrix", "DONE" })
  return lines
end

local function draw_log(cv, t, log, t0)
  local p = phase(t, T.cursor, T.log_end)
  local n = math.floor(ease(p) * #log)
  local first = math.max(1, n - (cv.h - 4) + 1)
  local lines, hls = {}, {}
  local row = 1
  for i = first, n do
    -- steadily rising, slightly irregular stamps (~40-90 ms apart)
    local ms = i * 41 + math.floor(hash(i, 3, 0) * 50) + i * 7
    local ts = os.date("%H:%M:%S", t0 + math.floor(ms / 1000)) .. (".%03d"):format(ms % 1000)
    local stamp = "[" .. ts .. "] "
    local body = log[i][1] .. " ... "
    local status = log[i][2]
    lines[row + 1] = "  " .. stamp .. body .. status
    local b = 2
    table.insert(hls, { row, b, b + #stamp, "RetroDim" })
    table.insert(hls, { row, b + #stamp, b + #stamp + #body, "RetroMid" })
    table.insert(hls, { row, b + #stamp + #body, b + #stamp + #body + #status, "RetroBright" })
    row = row + 1
  end
  if n >= #log then
    local blink = math.floor(t * 4) % 2 == 0 and "█" or " "
    lines[row + 2] = "  > SYSTEM READY " .. blink
    table.insert(hls, { row + 1, 2, 2 + #"> SYSTEM READY " + #blink, "RetroBright" })
  end
  for i = 1, cv.h do
    lines[i] = lines[i] or ""
  end
  cv:put(lines, hls)
end

-- ---------------------------------------------------------------------------
-- Geometry: globe strokes and the NIXVIM wordmark, in dot space
-- ---------------------------------------------------------------------------

-- Letters as straight strokes in a unit box (x right, y down).
local GLYPHS = {
  N = { { 0, 0, 0, 1 }, { 1, 0, 1, 1 }, { 0, 0, 1, 1 } },
  I = { { 0.5, 0, 0.5, 1 } },
  X = { { 0, 0, 1, 1 }, { 1, 0, 0, 1 } },
  V = { { 0, 0, 0.5, 1 }, { 1, 0, 0.5, 1 } },
  M = { { 0, 0, 0, 1 }, { 1, 0, 1, 1 }, { 0, 0, 0.5, 0.62 }, { 1, 0, 0.5, 0.62 } },
}
local WORD = { "N", "I", "X", "V", "I", "M" }

local function seg_dist(px, py, x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  local l2 = dx * dx + dy * dy
  local t = l2 > 0 and clamp(((px - x1) * dx + (py - y1) * dy) / l2, 0, 1) or 0
  local qx, qy = x1 + t * dx - px, y1 + t * dy - py
  return math.sqrt(qx * qx + qy * qy)
end

local function build_scene(dw, dh)
  local cx, cy = dw / 2, dh / 2
  local b = math.min(dh * 0.40, dw * 0.40 / 1.65)
  local a = b * 1.65
  local band = b * 0.42 -- open band for the wordmark

  local strokes = {}
  -- sample a parametric curve into ordered points; skip points in the band
  local function curve(fn, t0, t1, n, cut)
    local pts = {}
    for i = 0, n do
      local t = t0 + (t1 - t0) * i / n
      local x, y = fn(t)
      if not (cut and math.abs(y - cy) < band) then
        table.insert(pts, { x, y })
      end
    end
    table.insert(strokes, pts)
  end
  local n = math.floor((a + b) * 4)
  -- outer ellipse (from the top, clockwise)
  curve(function(t)
    return cx + a * math.cos(t), cy + b * math.sin(t)
  end, -math.pi / 2, math.pi * 1.5, n)
  -- meridians: pairs of arcs, interrupted by the band
  for _, k in ipairs({ 0.58, 0.22 }) do
    curve(function(t)
      return cx + a * k * math.cos(t), cy + b * math.sin(t)
    end, -math.pi / 2, math.pi * 1.5, n, true)
  end
  -- latitude lines
  for _, s in ipairs({ -1, 1 }) do
    local y = cy + s * band
    local half = a * math.sqrt(1 - (band / b) ^ 2)
    curve(function(t)
      return cx - half + 2 * half * t, y
    end, 0, 1, math.floor(half * 2))
  end

  -- wordmark
  local th = band * 1.25 -- letter height
  local lw = th * 0.72
  local iw = th * 0.2
  local gap = th * 0.26
  local stroke = math.max(th * 0.17, 2)
  local total = 0
  for i, l in ipairs(WORD) do
    total = total + (l == "I" and iw or lw) + (i < #WORD and gap or 0)
  end
  local x0 = cx - total / 2
  local y0 = cy - th / 2
  local letters = {}
  for _, l in ipairs(WORD) do
    local w = l == "I" and iw or lw
    local segs = {}
    for _, s in ipairs(GLYPHS[l]) do
      table.insert(segs, { x0 + s[1] * w, y0 + s[2] * th, x0 + s[3] * w, y0 + s[4] * th })
    end
    local pts = {}
    for y = math.floor(y0 - stroke), math.ceil(y0 + th + stroke) do
      for x = math.floor(x0 - stroke), math.ceil(x0 + w + stroke) do
        for _, s in ipairs(segs) do
          if seg_dist(x, y, s[1], s[2], s[3], s[4]) <= stroke / 2 then
            table.insert(pts, { x, y })
            break
          end
        end
      end
    end
    table.insert(letters, { name = l, pts = pts, cx = x0 + w / 2, cy = cy })
    x0 = x0 + w + gap
  end
  return { strokes = strokes, letters = letters, keep = 3 } -- 3 = the X
end

-- ---------------------------------------------------------------------------
-- Frame drawing
-- ---------------------------------------------------------------------------

local function draw_scene(cv, t, scene, frame)
  cv:clear()
  local gp = ease(phase(t, T.log_end, T.globe_end))
  local tp = phase(t, T.text_start, T.text_end)
  local dp = phase(t, T.hold_end, T.dissolve_end)
  local sp = phase(t, T.dissolve_end, T.total)
  local jitter = frame % 3

  -- globe: strokes appear one after another
  local ns = #scene.strokes
  local globe_density = 0.72 * (1 - dp)
  for si, pts in ipairs(scene.strokes) do
    local local_p = clamp(gp * ns - (si - 1), 0, 1)
    local upto = math.floor(local_p * #pts)
    for i = 1, upto do
      local x, y = pts[i][1], pts[i][2]
      if dp > 0 then -- drift outward while dissolving
        x = x + (hash(x, y, 7) - 0.5) * dp * 30
        y = y + (hash(y, x, 9) - 0.5) * dp * 16
      end
      for d = 0, 1 do
        if hash(x + d, y, jitter) < globe_density then
          cv:dot(x + d, y, i > upto - 6 and 3 or 2)
        end
      end
    end
  end

  -- wordmark
  if tp > 0 then
    for li, letter in ipairs(scene.letters) do
      local keep = li == scene.keep
      local density = 0.88 * tp
      if not keep then
        density = density * (1 - dp)
      else
        density = density * (1 - sp * 0.9)
      end
      local scale = keep and (1 - sp * 0.8) or 1
      for _, p in ipairs(letter.pts) do
        local x = letter.cx + (p[1] - letter.cx) * scale
        local y = letter.cy + (p[2] - letter.cy) * scale
        if keep and sp > 0 then
          x = x + (hash(p[1], p[2], frame) - 0.5) * sp * 10
          y = y + (hash(p[2], p[1], frame) - 0.5) * sp * 6
        elseif dp > 0 then
          x = x + (hash(p[1], p[2], 3) - 0.5) * dp * 24
          y = y + (hash(p[2], p[1], 5) - 0.5) * dp * 12
        end
        local shimmer = (t > T.text_end and t < T.hold_end) and (hash(p[1], p[2], frame) < 0.04) or false
        if hash(p[1], p[2], 1) < density and not shimmer then
          cv:dot(x, y, 3)
        end
      end
    end
  end
  cv:render()
end

-- ---------------------------------------------------------------------------
-- Player
-- ---------------------------------------------------------------------------

local running

---Play the intro. opts.on_done runs when it ends or is skipped.
function M.play(opts)
  opts = opts or {}
  if running then
    return
  end
  local speed = tonumber(vim.g.nixvim_intro_speed) or 1
  local cv = canvas.open()
  local log = boot_lines()
  local scene = build_scene(cv:dot_size())
  local t0 = os.time()
  local start = vim.uv.hrtime()
  local frame = 0
  local timer = vim.uv.new_timer()
  local key_ns = api.nvim_create_namespace("retro_splash_keys")
  local done = false
  local augroup = api.nvim_create_augroup("RetroSplash", { clear = true })

  local function finish()
    if done then
      return
    end
    done = true
    running = nil
    timer:stop()
    timer:close()
    vim.on_key(nil, key_ns)
    pcall(api.nvim_del_augroup_by_id, augroup)
    cv:close()
    if opts.on_done then
      vim.schedule(opts.on_done)
    end
  end
  running = finish

  -- any key skips (and is swallowed so it doesn't act on the editor)
  vim.on_key(function()
    vim.schedule(finish)
    return ""
  end, key_ns)
  api.nvim_create_autocmd("ColorScheme", { group = augroup, callback = canvas.palette })
  api.nvim_create_autocmd("VimResized", { group = augroup, callback = vim.schedule_wrap(finish) })

  timer:start(
    0,
    math.floor(1000 / FPS),
    vim.schedule_wrap(function()
      if done then
        return
      end
      if not cv:valid() then
        return finish()
      end
      local t = (vim.uv.hrtime() - start) / 1e9 * speed
      frame = frame + 1
      if t >= T.total then
        return finish()
      end
      local ok, err = pcall(function()
        if t < T.cursor then
          local blink = math.floor(t * 10) % 2 == 0 and "█" or " "
          cv:put({ "", "  " .. blink }, { { 1, 2, 2 + #blink, "RetroBright" } })
        elseif t < T.log_end then
          draw_log(cv, t, log, t0)
        else
          draw_scene(cv, t, scene, frame)
        end
      end)
      if not ok then
        vim.notify("nixvim intro: " .. tostring(err), vim.log.levels.WARN)
        finish()
      end
    end)
  )
end

---Stop a running intro early.
function M.skip()
  if running then
    running()
  end
end

return M
