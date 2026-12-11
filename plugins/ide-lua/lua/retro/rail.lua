-- Cabinet tab rail: one rounded tab per card in the current folder, like the
-- labels in a filing drawer. The selected tab is lit and kept centred.
local M = {}

local function dw(s)
  return vim.fn.strdisplaywidth(s)
end

local function rep(s, n)
  return n > 0 and string.rep(s, n) or ""
end

function M.layout(labels)
  local xs, ws, x = {}, {}, 0
  for i, l in ipairs(labels) do
    local w = dw(l) + 4
    xs[i], ws[i] = x, w
    x = x + w + 1
  end
  return { xs = xs, ws = ws, total = math.max(x - 1, 0), labels = labels }
end

---Scroll offset that centres tab `sel` (or the whole rail when it fits).
function M.target(lay, sel, W)
  if lay.total <= W - 8 then
    return -math.floor((W - lay.total) / 2)
  end
  local o = lay.xs[sel] + lay.ws[sel] / 2 - W / 2
  return math.max(-4, math.min(o, lay.total - W + 4))
end

function M.draw(g, row, lay, sel, off, W)
  local lo, hi = 1, W - 2
  for i, l in ipairs(lay.labels) do
    local x = math.floor(lay.xs[i] - off + 0.5)
    local w = lay.ws[i]
    if x + w >= lo and x <= hi then
      local on = i == sel
      local far = math.abs(i - sel)
      local fg = on and "RetroBright" or (far <= 4 and "RetroMid" or "RetroDim")
      g:text(row, x, "╭" .. rep("─", w - 2) .. "╮", fg, lo, hi)
      g:text(row + 1, x, on and "│▌" or "│ ", fg, lo, hi)
      g:text(row + 1, x + 2, l, on and "RetroBright" or fg, lo, hi)
      g:text(row + 1, x + w - 2, on and "▐│" or " │", fg, lo, hi)
      g:text(row + 2, x, "╰" .. rep("─", w - 2) .. "╯", fg, lo, hi)
    end
  end
  -- more tabs off-screen
  if lay.total > 0 then
    if lay.xs[1] - off < lo then
      g:text(row + 1, 0, "◂", "RetroBright")
    end
    if lay.xs[#lay.xs] + lay.ws[#lay.ws] - off > hi + 1 then
      g:text(row + 1, W - 1, "▸", "RetroBright")
    end
  end
end

return M
