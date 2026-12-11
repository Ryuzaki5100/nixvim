-- Tiny tween runner for the folder picker. One animation at a time: starting
-- a new one snaps the current one to its end first, so key mashing never
-- queues or desyncs. step(p) gets p in [0, 1]; done() runs after step(1).
local uv = vim.uv
local hash = require("retro.canvas").hash

local M = {}

local timer, cur
local idle_timer

local function now()
  return uv.hrtime() / 1e6
end

local function stop(t)
  if t then
    t:stop()
    if not t:is_closing() then
      t:close()
    end
  end
end

function M.busy()
  return cur ~= nil
end

---Jump the running animation to its end.
function M.finish()
  local c = cur
  if not c then
    return
  end
  cur = nil
  stop(timer)
  timer = nil
  local ok, err = pcall(c.step, 1)
  if ok and c.done then
    ok, err = pcall(c.done)
  end
  if not ok then
    vim.notify("retro: " .. tostring(err), vim.log.levels.ERROR)
  end
end

---Drop the running animation without drawing its end.
function M.cancel()
  cur = nil
  stop(timer)
  timer = nil
end

---Start an animation. A running one is replaced, not played out: its end
---frame would only be drawn over at once.
function M.run(ms, step, done)
  M.cancel()
  local speed = tonumber(vim.g.nixvim_intro_speed) or 1
  if vim.g.nixvim_picker_motion == false or ms <= 0 or speed <= 0 then
    step(1)
    if done then
      done()
    end
    return
  end
  local c = { dur = ms / speed, step = step, done = done, t0 = now() }
  cur = c
  step(0)
  timer = uv.new_timer()
  timer:start(16, 16, function()
    if c.queued then
      return
    end
    c.queued = true
    vim.schedule(function()
      c.queued = false
      if cur ~= c then
        return
      end
      local p = (now() - c.t0) / c.dur
      if p >= 1 then
        M.finish()
        return
      end
      local ok, err = pcall(c.step, p)
      if not ok then
        M.cancel()
        vim.notify("retro: " .. tostring(err), vim.log.levels.ERROR)
      end
    end)
  end)
end

---A slow background tick (star twinkle) that pauses while animating.
function M.idle(ms, fn)
  M.stop_idle()
  idle_timer = uv.new_timer()
  idle_timer:start(ms, ms, vim.schedule_wrap(function()
    if not cur then
      pcall(fn)
    end
  end))
end

function M.stop_idle()
  stop(idle_timer)
  idle_timer = nil
end

-- Easing -----------------------------------------------------------------------

function M.out_cubic(t)
  t = math.min(math.max(t, 0), 1)
  return 1 - (1 - t) ^ 3
end

---Overshoots ~15% then settles: the card's spring.
function M.out_back(t)
  t = math.min(math.max(t, 0), 1)
  local c1 = 2.4
  local c3 = c1 + 1
  return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
end

function M.lerp(a, b, t)
  return a + (b - a) * t
end

-- Decoding text ------------------------------------------------------------------

local GLYPHS = { "▓", "▒", "░", "#", "%", "&", "@", "*", "+", "=", "?", "/", "\\", "<", ">" }

---`text` resolving left to right as p goes 0 -> 1; the rest is scramble.
function M.decode(text, p, seed)
  if p >= 1 then
    return text
  end
  local n = vim.fn.strchars(text)
  local solved = math.max(math.floor(n * p), 0)
  local frame = math.floor(uv.hrtime() / 4e7)
  local out = { vim.fn.strcharpart(text, 0, solved) }
  for i = solved, n - 1 do
    if vim.fn.strcharpart(text, i, 1) == " " then
      out[#out + 1] = " "
    else
      out[#out + 1] = GLYPHS[math.floor(hash(i, seed or 0, frame) * #GLYPHS) + 1]
    end
  end
  return table.concat(out)
end

return M
