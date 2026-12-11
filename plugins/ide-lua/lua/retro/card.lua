-- One folder card, drawn into a retro.canvas grid around a clamp row.
--
--   ┌──┐
-- ┌─┘N └──────────┐   top half: tag, name, path
-- │     nixvim     │
-- └────────────────┘
--   ▐██▌      ▐██▌     clamp row (drawn by the picker)
-- ┌────────────────┐   bottom half: opened, info, peek chips
-- │ ┌config┐ ┌lua┐ │
-- └───────────┐  ┌─┘
--             └──┘
--
-- Options: squash (rows shrink toward the clamps), zoom (width and height),
-- lid (the top border lifts open), ghost (dim full-size outline behind),
-- dim, outline (frame only).
local M = {}

local function dw(s)
  return vim.fn.strdisplaywidth(s)
end

local function rep(s, n)
  return n > 0 and string.rep(s, n) or ""
end

---Cut to `w` columns, keeping the head.
function M.fit(s, w)
  if w <= 0 then
    return ""
  end
  if dw(s) <= w then
    return s
  end
  local out = vim.fn.strcharpart(s, 0, w - 1)
  while dw(out) > w - 1 do
    out = vim.fn.strcharpart(out, 0, vim.fn.strchars(out) - 1)
  end
  return out .. "…"
end

---Cut to `w` columns, keeping the tail (paths).
function M.fit_tail(s, w)
  if w <= 0 then
    return ""
  end
  if dw(s) <= w then
    return s
  end
  local n = vim.fn.strchars(s)
  local out = vim.fn.strcharpart(s, n - (w - 1))
  while dw(out) > w - 1 do
    out = vim.fn.strcharpart(out, 1)
  end
  return "…" .. out
end

local BLANK = { text = "", prio = 99 }

---Keep `k` rows: the lowest prio first, in their original order. Asking for
---more rows than there are pads with blanks (the spring's overshoot).
function M.pick(items, k)
  local n = #items
  if k >= n then
    local out, extra = {}, k - n
    local pre = math.floor(extra / 2)
    for _ = 1, pre do
      out[#out + 1] = BLANK
    end
    for _, it in ipairs(items) do
      out[#out + 1] = it
    end
    for _ = 1, extra - pre do
      out[#out + 1] = BLANK
    end
    return out
  end
  local idx = {}
  for i = 1, n do
    idx[i] = i
  end
  table.sort(idx, function(a, b)
    local pa, pb = items[a].prio or 50, items[b].prio or 50
    if pa ~= pb then
      return pa < pb
    end
    return a < b
  end)
  local keep = {}
  for i = 1, k do
    keep[idx[i]] = true
  end
  local out = {}
  for i = 1, n do
    if keep[i] then
      out[#out + 1] = items[i]
    end
  end
  return out
end

---geo: { cx, cy, inner, max_top, max_bot }
---o:   { top, bot, letter, squash, zoom, lid, ghost, dim, outline, frame }
function M.draw(g, geo, o)
  -- the ghost only shows while the card is clearly smaller than it
  if o.ghost and (o.squash or 1) * (o.zoom or 1) < 0.8 then
    M.draw(g, geo, { top = o.top, bot = o.bot, letter = o.letter, outline = true, frame = "RetroDim" })
  end
  local frame = o.dim and "RetroDim" or (o.frame or "RetroMid")
  local z, s = o.zoom or 1, o.squash or 1
  if z < 0.12 then
    g:text(geo.cy, geo.cx, "◆", "RetroBright")
    return
  end
  local iw = math.max(6, math.min(math.floor(geo.inner * z + 0.5), g.w - 4))
  local kt = math.max(0, math.min(math.floor(#o.top * s * z + 0.5), geo.max_top))
  local kb = math.max(0, math.min(math.floor(#o.bot * s * z + 0.5), geo.max_bot))
  local L = geo.cx - math.floor((iw + 2) / 2)
  local R = L + iw + 1

  local function line(row, str, col)
    g:text(row, col or L, str, frame)
  end
  local function body(row, it)
    if o.outline then
      line(row, "│", L)
      line(row, "│", R)
      return
    end
    line(row, "│" .. rep(" ", iw) .. "│")
    if it and it.text ~= "" then
      local t = it.tail and M.fit_tail(it.text, iw - 2) or M.fit(it.text, iw - 2)
      g:text(row, L + 1 + math.floor((iw - dw(t)) / 2), t, o.dim and "RetroDim" or it.group or "RetroMid")
    end
  end

  -- top half, growing upward from the clamp row
  local b = geo.cy - 1
  line(b, "└" .. rep("─", iw) .. "┘")
  local rows = M.pick(o.top, kt)
  for j = 1, kt do
    body(b - kt - 1 + j, rows[j])
  end
  local t = b - kt - 1
  -- the lid: the top border lifts and spreads, like a folder flap opening
  local d = math.floor((o.lid or 0) * 3 + 0.5)
  for j = 1, d do
    local r = t - d + j
    line(r, "╲", L - d + j)
    line(r, "╱", R + d - j)
  end
  local lt, lL, lw = t - d, L - d, iw + 2 * d
  line(lt, "┌─┘" .. (o.letter or " ") .. " └" .. rep("─", lw - 5) .. "┐", lL)
  line(lt - 1, "┌──┐", lL + 2)

  -- bottom half, growing downward
  local bt = geo.cy + 1
  line(bt, "┌" .. rep("─", iw) .. "┐")
  local brows = M.pick(o.bot, kb)
  for j = 1, kb do
    body(bt + j, brows[j])
  end
  local bb = bt + kb + 1
  line(bb, "└" .. rep("─", iw - 5) .. "┐  ┌─┘")
  line(bb + 1, "└──┘", L + iw - 4)
end

return M
