-- Screensaver scenes: discovery, loading and per-frame drawing.
--
-- Kinds that live side by side in lua/retro/scenes/ (contract: README.md there):
--   <name>.lua   procedural  { name, fps?, period?, init?(ctx), draw(cv, g, t, ctx) }
--                pixels      { mode = "pixels", …, draw(px, t, ctx) }  truecolor, own palette
--   <name>.json  baked       { name, fps, w, h, frames = { {line…}, … }, levels? }
-- Scenes are loaded from file every time, so an edited scene plays without a
-- restart, and :Screensaver <path> can play one that isn't bundled yet.
local canvas = require("retro.canvas")

local M = {}

local api = vim.api

local function files()
  local out = {}
  for _, ext in ipairs({ "lua", "json" }) do
    for _, f in ipairs(api.nvim_get_runtime_file("lua/retro/scenes/*." .. ext, true)) do
      local name = vim.fn.fnamemodify(f, ":t:r")
      out[name] = out[name] or f -- first on the runtimepath wins
    end
  end
  return out
end

---Sorted names of every bundled scene.
function M.list()
  local names = vim.tbl_keys(files())
  table.sort(names)
  return names
end

local function load_json(file)
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(file), "\n"))
  end)
  if not ok or type(data) ~= "table" or type(data.frames) ~= "table" or #data.frames == 0 then
    return nil, "bad baked scene " .. file
  end
  data.baked = true
  return data
end

---Load a scene by bundled name or file path. Returns scene or nil, err.
function M.load(name)
  local file = name and name:find("/") and name or files()[name]
  if not file or vim.fn.filereadable(file) == 0 then
    return nil, "no scene " .. tostring(name)
  end
  local sc, err
  if file:match("%.json$") then
    sc, err = load_json(file)
  else
    local chunk, lerr = loadfile(file)
    if not chunk then
      return nil, lerr
    end
    local ok, res = pcall(chunk)
    if not ok or type(res) ~= "table" or type(res.draw) ~= "function" then
      return nil, "scene " .. file .. " must return a table with draw(): " .. tostring(res)
    end
    sc = res
  end
  if not sc then
    return nil, err
  end
  sc.name = sc.name or vim.fn.fnamemodify(file, ":t:r")
  return sc
end

-- ---------------------------------------------------------------------------
-- Baked frames: centred, cropped or letterboxed; optional per-cell levels
-- ---------------------------------------------------------------------------

local function chars(s)
  local out = {}
  for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    out[#out + 1] = ch
  end
  return out
end

local function draw_baked(sc, cv, t)
  local n = #sc.frames
  local frame = sc.frames[math.floor(t * (sc.fps or 10)) % n + 1]
  local levels = sc.levels and sc.levels[math.floor(t * (sc.fps or 10)) % n + 1]
  local fw, fh = sc.w or 0, #frame
  for _, l in ipairs(frame) do
    fw = math.max(fw, vim.fn.strchars(l))
  end
  local ox = math.floor((cv.w - fw) / 2) -- negative = crop
  local oy = math.floor((cv.h - fh) / 2)
  local lines, hls = {}, {}
  for row = 0, cv.h - 1 do
    local src = frame[row - oy + 1]
    if not src then
      lines[row + 1] = ""
    else
      local cs = chars(src)
      local lv = levels and levels[row - oy + 1]
      local parts, byte = { string.rep(" ", math.max(ox, 0)) }, math.max(ox, 0)
      local run_lvl, run_start = 0, 0
      local first = math.max(1, 1 - ox)
      local last = math.min(#cs, cv.w - ox)
      for i = first, last do
        local ch = cs[i]
        local lvl = lv and tonumber(lv:sub(i, i)) or (ch == " " and 0 or 3)
        if lvl ~= run_lvl then
          if run_lvl > 0 then
            hls[#hls + 1] = { row, run_start, byte, canvas.levels[run_lvl] }
          end
          run_lvl, run_start = lvl, byte
        end
        parts[#parts + 1] = ch
        byte = byte + #ch
      end
      if run_lvl > 0 then
        hls[#hls + 1] = { row, run_start, byte, canvas.levels[run_lvl] }
      end
      lines[row + 1] = table.concat(parts)
    end
  end
  cv:put(lines, hls)
end

---Fresh per-size context for `sc` (runs its init). Rebuilt on resize.
---{ w, h, dw, dh, seed, hash, frame, d = draw helpers }
function M.ctx(sc, cv, seed)
  local dw, dh = cv:dot_size()
  local ctx = { w = cv.w, h = cv.h, dw = dw, dh = dh, seed = seed or math.random(1000), hash = canvas.hash, frame = 0 }
  ctx.d = require("retro.saver.draw").bind(cv, ctx)
  if sc.mode == "pixels" then
    local pixels = require("retro.saver.pixels")
    ctx.pw, ctx.ph = cv.w, cv.h * 2
    ctx.px = pixels.new(ctx.pw, ctx.ph)
    ctx.c = pixels
  end
  if sc.init then
    sc.init(ctx)
  end
  return ctx
end

---Draw one frame of `sc` at time `t` (seconds).
function M.draw(sc, cv, t, ctx)
  if sc.baked then
    return draw_baked(sc, cv, t)
  end
  if sc.mode == "pixels" then
    ctx.px.texts = {}
    sc.draw(ctx.px, t, ctx)
    return ctx.px:render(cv)
  end
  cv:clear()
  local g = canvas.grid(cv.w, cv.h)
  sc.draw(cv, g, t, ctx)
  cv:render(g:overlays())
end

return M
