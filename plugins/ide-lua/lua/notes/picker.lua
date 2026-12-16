-- Retro full-screen note picker: index-card catalogue styled after the
-- folder picker. One card for the selected note, a live preview pane, a tab
-- rail of notes, clickable scopes/tags, live search, pin/rename/trash.
local M = {}

local api = vim.api
local uv = vim.uv
local canvas = require("retro.canvas")
local anim = require("retro.anim")
local card = require("retro.card")
local rail = require("retro.rail")
local store = require("notes.store")
local state = require("notes.state")

local P -- active picker state
local draw -- forward declaration (used by filter/animation helpers)

local function dw(s)
  return vim.fn.strdisplaywidth(s)
end

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO)
end

-- ---------------------------------------------------------------------------
-- Text wrapping / excerpts
-- ---------------------------------------------------------------------------

local function wrap_text(text, width, max_lines)
  local out = {}
  width = math.max(width, 4)
  text = tostring(text or ""):gsub("\r", ""):gsub("\t", "  ")
  local cur, cur_w = "", 0
  local function flush()
    if cur ~= "" then
      out[#out + 1] = cur
      cur, cur_w = "", 0
    end
  end
  for word in text:gmatch("%S+") do
    if #out >= max_lines then
      break
    end
    local ww = dw(word)
    if cur ~= "" and cur_w + 1 + ww > width then
      flush()
      if #out >= max_lines then
        break
      end
    end
    if ww > width then
      local n = vim.fn.strchars(word)
      local chunk, cw = "", 0
      for i = 0, n - 1 do
        local ch = vim.fn.strcharpart(word, i, 1)
        local cch = dw(ch)
        if cw + cch > width and chunk ~= "" then
          if cur ~= "" then
            flush()
            if #out >= max_lines then
              break
            end
          end
          out[#out + 1] = chunk
          chunk, cw = ch, cch
          if #out >= max_lines then
            break
          end
        else
          chunk = chunk .. ch
          cw = cw + cch
        end
      end
      if chunk ~= "" and #out < max_lines then
        if cur == "" then
          cur, cur_w = chunk, cw
        elseif cur_w + 1 + cw <= width then
          cur = cur .. " " .. chunk
          cur_w = cur_w + 1 + cw
        else
          flush()
          if #out < max_lines then
            cur, cur_w = chunk, cw
          end
        end
      end
    else
      if cur == "" then
        cur, cur_w = word, ww
      else
        cur = cur .. " " .. word
        cur_w = cur_w + 1 + ww
      end
    end
  end
  if cur ~= "" and #out < max_lines then
    out[#out + 1] = cur
  end
  return out
end

local function ago(sec)
  local d = os.time() - (sec or 0)
  if d < 60 then
    return "JUST NOW"
  elseif d < 3600 then
    return math.floor(d / 60) .. "M AGO"
  elseif d < 86400 then
    return math.floor(d / 3600) .. "H AGO"
  end
  return math.floor(d / 86400) .. "D AGO"
end

-- ---------------------------------------------------------------------------
-- Card model
-- ---------------------------------------------------------------------------

local function make_card(note, idx, total)
  if not note then
    return nil
  end
  local title = note.title
  local letter = vim.fn.strcharpart(title, 0, 1):upper()
  if dw(letter) ~= 1 then
    letter = "#"
  end
  local top = {
    {
      text = string.format("NOTE %d / %d%s", idx, total, note.pinned and "  ★ PINNED" or ""),
      group = "RetroDim",
      prio = 4,
    },
    { text = "", prio = 9 },
    { text = title, group = "RetroBright", prio = 1, key = "name" },
    {
      text = (note.dir ~= "" and (note.dir .. "/") or "notes/") .. vim.fs.basename(note.path),
      group = "RetroDim",
      prio = 2,
      tail = true,
    },
  }

  local words = select(2, (note.body or ""):gsub("%S+", ""))
  local links = #store.wikilinks(note.body)
  local anchor = ""
  if note.source_file and note.source_file ~= "" then
    anchor = "  ·  ⌖ " .. vim.fs.basename(note.source_file) .. ":" .. tostring(note.source_line or 1)
  end
  local bot = {
    { text = "", prio = 9 },
    {
      text = ago(note.mtime) .. "  ·  " .. words .. " words" .. (links > 0 and ("  ·  ↗ " .. links .. " links") or ""),
      group = "RetroMid",
      prio = 2,
    },
  }
  if #note.tags > 0 then
    local chips = {}
    for i, t in ipairs(note.tags) do
      if i > 4 then
        chips[#chips + 1] = "+" .. (#note.tags - 4)
        break
      end
      chips[#chips + 1] = "#" .. t
    end
    bot[#bot + 1] = { text = table.concat(chips, "  "), group = "RetroMid", prio = 2 }
  end
  if anchor ~= "" then
    bot[#bot + 1] = { text = card.fit(anchor:gsub("^  ·  ", ""), 40), group = "RetroDim", prio = 3 }
  end
  -- excerpt from the body
  local ex, in_code = {}, false
  for _, l in ipairs(vim.split(note.body or "", "\n", { plain = true })) do
    if #ex >= 3 then
      break
    end
    local t = trim(l)
    if t == "" or t:match("^```") or t:match("^~~~") then
      in_code = not in_code
    elseif not in_code then
      t = t:gsub("^#+%s*", ""):gsub("^>%s*", ""):gsub("^[-*+]%s+", ""):gsub("^%d+[.)]%s*", "")
      t = t:gsub("%[%[([^%]|]+)[^%]]*%]%]", "%1")
      for _, w in ipairs(wrap_text(t, 38, 3)) do
        ex[#ex + 1] = w
        if #ex >= 3 then
          break
        end
      end
    end
  end
  if #ex == 0 then
    ex[1] = "(empty note)"
  end
  for i, line in ipairs(ex) do
    bot[#bot + 1] = { text = line, group = "RetroMid", prio = 3 + i * 0.2 }
  end
  bot[#bot + 1] = { text = "", prio = 9 }
  return { top = top, bot = bot, letter = letter, dir = note.path }
end

local function view_of(c, opts)
  if not c then
    return nil
  end
  local v = { top = c.top, bot = c.bot, letter = c.letter, dir = c.dir }
  for k, val in pairs(opts or {}) do
    if not (k == "name_p" and val < 1) then
      v[k] = val
    end
  end
  if opts and opts.name_p and opts.name_p < 1 then
    v.top = {}
    for i, it in ipairs(c.top) do
      if it.key == "name" then
        v.top[i] = {
          text = anim.decode(it.text, opts.name_p, #c.dir),
          group = it.group,
          prio = it.prio,
        }
      else
        v.top[i] = it
      end
    end
  end
  return v
end

-- ---------------------------------------------------------------------------
-- Scopes / filtering
-- ---------------------------------------------------------------------------

local SCOPE_BASE = {
  { id = "all", label = "All" },
  { id = "pinned", label = "★ Pinned" },
  { id = "recents", label = "↺ Recents" },
  { id = "inbox", label = "Inbox" },
  { id = "daily", label = "Daily" },
}

local function recompute_scopes()
  local dirs = {}
  for _, n in ipairs(P.all) do
    if n.dir ~= "" and n.dir ~= "daily" then
      dirs[n.dir] = true
    end
  end
  local scopes = {}
  for _, s in ipairs(SCOPE_BASE) do
    scopes[#scopes + 1] = s
  end
  local names = {}
  for d in pairs(dirs) do
    names[#names + 1] = d
  end
  table.sort(names)
  for _, d in ipairs(names) do
    scopes[#scopes + 1] = { id = "nb:" .. d, label = d }
  end
  P.scopes = scopes
  local found = false
  for _, s in ipairs(scopes) do
    if s.id == P.scope then
      found = true
      break
    end
  end
  if not found then
    P.scope = "all"
  end
end

local function recompute_tags()
  local counts, display = {}, {}
  for _, n in ipairs(P.all) do
    for _, t in ipairs(n.tags) do
      local k = t:lower()
      counts[k] = (counts[k] or 0) + 1
      display[k] = display[k] or t
    end
  end
  local out = {}
  for k, c in pairs(counts) do
    out[#out + 1] = { tag = display[k], key = k, count = c }
  end
  table.sort(out, function(a, b)
    if a.count ~= b.count then
      return a.count > b.count
    end
    return a.key < b.key
  end)
  P.tags = out
end

local function scope_label(id)
  for _, s in ipairs(P.scopes or {}) do
    if s.id == id then
      return s.label
    end
  end
  return id
end

local function filter_items()
  local terms = {}
  for word in P.query:lower():gmatch("%S+") do
    terms[#terms + 1] = word
  end
  local recents = {}
  for i, p in ipairs(state.recents()) do
    recents[vim.fs.normalize(p)] = i
  end
  local out = {}
  for _, n in ipairs(P.all) do
    local ok = true
    if P.restrict and not P.restrict[n.path] then
      ok = false
    end
    local sc = P.scope
    if ok then
      if sc == "pinned" then
        ok = n.pinned
      elseif sc == "recents" then
        ok = recents[n.path] ~= nil
      elseif sc == "inbox" then
        ok = store.is_inbox(n.path)
      elseif sc == "daily" then
        ok = store.is_daily(n.path)
      elseif sc:match("^nb:") then
        local dir = sc:sub(4)
        ok = n.dir == dir or vim.startswith(n.dir, dir .. "/")
      end
    end
    if ok and P.tag then
      ok = false
      for _, t in ipairs(n.tags) do
        if t:lower() == P.tag:lower() then
          ok = true
          break
        end
      end
    end
    if ok and #terms > 0 then
      local hay = (n.title .. "\n" .. table.concat(n.tags, " ") .. "\n" .. (n.body or "")):lower()
      for _, term in ipairs(terms) do
        if not hay:find(term, 1, true) then
          ok = false
          break
        end
      end
    end
    if ok then
      out[#out + 1] = n
    end
  end
  if P.scope == "recents" and #terms == 0 then
    table.sort(out, function(a, b)
      local ra, rb = recents[a.path] or 1e9, recents[b.path] or 1e9
      if ra ~= rb then
        return ra < rb
      end
      return a.mtime > b.mtime
    end)
  else
    table.sort(out, function(a, b)
      if a.pinned ~= b.pinned then
        return a.pinned
      end
      if a.mtime ~= b.mtime then
        return a.mtime > b.mtime
      end
      return a.title:lower() < b.title:lower()
    end)
  end
  return out
end

local function rail_labels()
  local labels = {}
  for _, n in ipairs(P.items) do
    labels[#labels + 1] = card.fit(n.title, 14)
  end
  return rail.layout(labels)
end

local function rail_target()
  if not (P and P.cv and P.cv:valid() and P.rail) then
    return 0
  end
  return rail.target(P.rail, math.max(P.index, 1), P.cv.w)
end

local function reload_all()
  P.all = store.list()
  recompute_scopes()
  recompute_tags()
end

local function apply_filter(keep_path, animate)
  if not P then
    return
  end
  local prev = keep_path
  if not prev and P.items[P.index] then
    prev = P.items[P.index].path
  end
  local old_note = prev and P.items[P.index] or nil
  if prev and old_note and old_note.path ~= prev then
    old_note = nil
  end
  P.items = filter_items()
  P.rail = rail_labels()
  local idx = 1
  if prev then
    for i, n in ipairs(P.items) do
      if n.path == prev then
        idx = i
        break
      end
    end
  end
  if #P.items == 0 then
    idx = 0
  end
  P.index = idx
  P.preview_scroll = 0
  P.pending_delete = nil
  P.preview_cache = nil

  local new_note = P.items[P.index]
  local W = P.cv and P.cv:valid() and P.cv.w or 80
  local off1 = P.rail and rail.target(P.rail, math.max(P.index, 1), W) or 0
  if animate and old_note and new_note and old_note.path ~= new_note.path and P.cv and P.cv:valid() then
    local old_card = make_card(old_note, P.index, #P.items)
    local new_card = make_card(new_note, P.index, #P.items)
    local off0 = P.rail_off or off1
    anim.cancel()
    anim.run(240, function(p)
      if not P then
        return
      end
      local v = P.view
      if p < 0.38 then
        v.card = view_of(old_card, { squash = 1 - 0.75 * anim.out_cubic(p / 0.38), ghost = true })
      else
        local q = (p - 0.38) / 0.62
        v.card = view_of(new_card, {
          squash = 0.25 + 0.75 * anim.out_back(q),
          ghost = q < 0.75,
          name_p = q * 1.4,
        })
      end
      v.rail_off = anim.lerp(off0, off1, anim.out_cubic(p))
      draw()
    end, function()
      if P then
        P.rail_off = off1
        P.view = { card = make_card(P.items[P.index], P.index, #P.items) }
        draw()
      end
    end)
  else
    P.rail_off = off1
    P.view = { card = make_card(new_note, P.index, #P.items) }
    draw()
  end
end

-- ---------------------------------------------------------------------------
-- Geometry / drawing helpers
-- ---------------------------------------------------------------------------

local function geometry()
  if not (P and P.cv) then
    return nil
  end
  local W, H = P.cv.w, P.cv.h
  local preview_on = P.preview and W >= 88 and H >= 22
  local main_top = 3
  local rail_row = math.max(H - 6, main_top)
  local main_bot = math.max(rail_row - 2, main_top + 4)
  local left_w = math.floor(W * 0.46)
  local inner, cx, preview
  if preview_on then
    inner = math.min(44, math.max(left_w - 12, 24))
    cx = math.max(math.floor(left_w / 2), math.floor(inner / 2) + 3)
    preview = { c0 = left_w + 1, c1 = W - 2, r0 = main_top, r1 = main_bot }
  else
    inner = math.min(48, math.max(W - 16, 24))
    cx = math.floor(W / 2)
  end
  local cy = math.floor((main_top + main_bot) / 2) + 1
  return {
    W = W,
    H = H,
    cx = cx,
    cy = cy,
    inner = inner,
    main_top = main_top,
    main_bot = main_bot,
    max_top = math.max(cy - main_top - 2, 2),
    max_bot = math.max(main_bot - cy - 2, 2),
    preview = preview,
    rail_row = rail_row,
    tag_row = H - 3,
    search_row = H - 2,
    footer_row = H - 1,
  }
end

local function add_click(G, r0, r1, c0, c1, fn)
  if not P then
    return
  end
  c0 = math.max(c0, 0)
  c1 = math.min(c1, G.W - 1)
  if r0 > r1 or c0 > c1 then
    return
  end
  P.clicks[#P.clicks + 1] = { r0 = r0, r1 = r1, c0 = c0, c1 = c1, fn = fn }
end

local function preview_lines(note, width)
  local key = note.path .. ":" .. tostring(note.mtime) .. ":" .. tostring(width)
  if P.preview_cache and P.preview_cache.key == key then
    return P.preview_cache.lines
  end
  local out = {}
  local in_code = false
  local started = false
  local blanks = 0
  for _, raw in ipairs(vim.split(note.body or "", "\n", { plain = true })) do
    raw = raw:gsub("\r$", "")
    if raw:match("^%s*```") or raw:match("^%s*~~~") then
      in_code = not in_code
      out[#out + 1] = { text = card.fit(raw, width), group = "RetroDim" }
      blanks = 0
      started = true
    elseif trim(raw) == "" then
      if started and blanks == 0 and #out > 0 then
        out[#out + 1] = { text = "", group = "RetroMid" }
      end
      blanks = blanks + 1
    else
      started = true
      blanks = 0
      local style = "RetroMid"
      if in_code then
        style = "RetroDim"
      elseif raw:match("^%s*#") then
        style = "RetroBright"
      elseif raw:match("^%s*>") then
        style = "RetroDim"
      end
      for _, w in ipairs(wrap_text(raw, width, 99)) do
        out[#out + 1] = { text = w, group = style }
      end
    end
    if #out > 600 then
      break
    end
  end
  if #out == 0 then
    out[1] = { text = "(empty note)", group = "RetroDim" }
  end
  P.preview_cache = { key = key, lines = out }
  return out
end

local function draw_box(g, r0, c0, r1, c1, title, title_style)
  g:text(r0, c0, "╭─ " .. title .. " " .. string.rep("─", math.max(c1 - c0 - dw(title) - 4, 0)) .. "╮", "RetroMid")
  for r = r0 + 1, r1 - 1 do
    g:text(r, c0, "│", "RetroMid")
    g:text(r, c1, "│", "RetroMid")
  end
  g:text(r1, c0, "╰" .. string.rep("─", math.max(c1 - c0 - 1, 0)) .. "╯", "RetroMid")
  if title_style and title_style ~= "RetroMid" then
    g:text(r0, c0 + 3, title, title_style)
  end
end

local function centered(g, row, text, style, W)
  local x = math.max(math.floor((W - dw(text)) / 2), 0)
  g:text(row, x, text, style)
end

local function draw_help(g, G)
  local lines = {
    { "← → / j k", "move between notes (card springs + decodes)" },
    { "<CR>", "open the selected note" },
    { "/", "live search titles, tags and full note text" },
    { "n", "new note" },
    { "d", "trash note (press d twice to confirm)" },
    { "r", "rename note" },
    { "p", "pin / unpin note" },
    { "t / T", "cycle tag filter / clear tag filter" },
    { "C / O", "send selected note to Claude Code / OpenCode" },
    { "[ / ]", "cycle scope (All, Pinned, Recents, Inbox, Daily, notebooks)" },
    { "v", "toggle preview pane" },
    { "?", "toggle this help" },
    { "q / Esc", "close picker" },
  }
  local c0 = math.max(math.floor((G.W - 68) / 2), 2)
  local c1 = math.min(c0 + 68, G.W - 3)
  local r0 = math.max(G.main_top, 4)
  local r1 = math.min(G.main_bot, r0 + #lines + 4)
  draw_box(g, r0, c0, r1, c1, "PICKER KEYS", "RetroBright")
  for i, l in ipairs(lines) do
    local r = r0 + 2 + i - 1
    if r < r1 then
      g:text(r, c0 + 3, card.fit(l[1], 12), "RetroBright")
      g:text(r, c0 + 17, card.fit(l[2], c1 - c0 - 19), "RetroMid")
    end
  end
end

local function empty_state(g, G)
  local msg, sub
  if #P.all == 0 then
    msg = "NO NOTES YET"
    sub = "press n to write your first note"
  else
    msg = "NO MATCHES"
    sub = "adjust / search, t tag filter, [ ] scope"
  end
  local w = 48
  local c0 = math.max(math.floor((G.W - w) / 2), 1)
  local c1 = math.min(c0 + w, G.W - 2)
  local r0 = math.max(G.cy - 2, G.main_top + 1)
  draw_box(g, r0, c0, r0 + 4, c1, "NOTES", "RetroBright")
  centered(g, r0 + 2, card.fit(msg, w - 4), "RetroBright", G.W)
  centered(g, r0 + 3, card.fit(sub, w - 4), "RetroDim", G.W)
end

draw = function()
  if not (P and P.cv and P.cv:valid()) then
    return
  end
  local cv = P.cv
  local G = geometry()
  local W, H = G.W, G.H
  local g = canvas.grid(W, H)
  cv:clear()
  P.clicks = {}
  P.preview_rect = G.preview

  -- crumbs
  local crumbs = state.display(store.dir())
  if P.title then
    crumbs = crumbs .. " / " .. P.title
  else
    crumbs = crumbs .. " / " .. scope_label(P.scope)
  end
  if P.tag then
    crumbs = crumbs .. " / #" .. P.tag
  end
  g:text(0, 2, card.fit(crumbs, W - 4), "RetroDim")
  local count_txt = (" %d / %d "):format(#P.items, #P.all)
  g:text(0, math.max(W - dw(count_txt) - 2, 0), count_txt, "RetroMid")

  -- scope chips
  local x = 2
  for _, s in ipairs(P.scopes or {}) do
    local label = " " .. s.label .. " "
    local lw = dw(label)
    if x + lw > W - 2 then
      break
    end
    local active = s.id == P.scope
    g:text(1, x, label, active and "RetroBright" or "RetroMid")
    if active then
      g:text(2, x, string.rep("─", lw), "RetroMid")
    end
    local sid = s.id
    add_click(G, 1, 2, x, x + lw - 1, function()
      if not P then
        return
      end
      P.scope = sid
      P.index = 1
      apply_filter(nil, true)
    end)
    x = x + lw + 1
  end

  if P.help then
    draw_help(g, G)
  elseif #P.items == 0 then
    empty_state(g, G)
  else
    local note = P.items[P.index]
    -- card
    local v = P.view and P.view.card or make_card(note, P.index, #P.items)
    local half = math.floor(G.inner / 2)
    g:text(G.cy, math.max(G.cx - half - 5, 0), "▐██▌", "RetroBright")
    g:text(G.cy, math.min(G.cx + half + 2, W - 4), "▐██▌", "RetroBright")
    card.draw(g, {
      cx = G.cx,
      cy = G.cy,
      inner = G.inner,
      max_top = G.max_top,
      max_bot = G.max_bot,
    }, v)

    -- preview pane
    if G.preview then
      local pv = G.preview
      local pw = pv.c1 - pv.c0 - 1
      local inner_w = math.max(pw - 4, 10)
      local content_h = math.max(pv.r1 - pv.r0 - 1, 1)
      local lines = preview_lines(note, inner_w)
      local max_scroll = math.max(#lines - content_h, 0)
      P.preview_scroll = math.max(math.min(P.preview_scroll, max_scroll), 0)
      local index_txt = (" PREVIEW · %d%% "):format(max_scroll == 0 and 100 or math.floor(P.preview_scroll / max_scroll * 100))
      draw_box(g, pv.r0, pv.c0, pv.r1, pv.c1, index_txt, "RetroMid")
      for i = 1, content_h do
        local line = lines[P.preview_scroll + i]
        if not line then
          break
        end
        local row = pv.r0 + i
        g:text(row, pv.c0 + 2, card.fit(line.text, inner_w), line.group, pv.c0 + 2, pv.c0 + 1 + inner_w)
      end
      if max_scroll > 0 then
        local bar_h = math.max(math.floor(content_h * content_h / #lines), 1)
        local bar_y = pv.r0 + 1 + math.floor((content_h - bar_h) * (P.preview_scroll / max_scroll))
        for r = 0, bar_h - 1 do
          g:text(bar_y + r, pv.c1 - 1, "▐", "RetroDim")
        end
      end
    end
  end

  -- note tab rail
  if #P.items > 0 and P.rail then
    local off = P.rail_off or rail_target()
    local row = G.rail_row
    if row >= 3 and row + 2 < H then
      rail.draw(g, row, P.rail, P.index, off, W)
      for i, n in ipairs(P.items) do
        local tx = math.floor((P.rail.xs[i] or 0) - off + 0.5)
        local tw = P.rail.ws[i] or 0
        if tx + tw >= 1 and tx <= W - 2 then
          local idx = i
          add_click(G, row, row + 2, math.max(tx, 0), math.min(tx + tw - 1, W - 1), function()
            if not P or P.index == idx then
              return
            end
            if not P.items[idx] then
              return
            end
            local old_note = P.items[P.index]
            local new_note = P.items[idx]
            local old_card = make_card(old_note, P.index, #P.items)
            local new_card = make_card(new_note, idx, #P.items)
            local off0 = P.rail_off or 0
            P.index = idx
            P.pending_delete = nil
            P.preview_scroll = 0
            P.preview_cache = nil
            local off1 = rail.target(P.rail, idx, W)
            anim.cancel()
            anim.run(240, function(p)
              if not P then
                return
              end
              local vv = P.view
              if p < 0.38 then
                vv.card = view_of(old_card, { squash = 1 - 0.75 * anim.out_cubic(p / 0.38), ghost = true })
              else
                local q = (p - 0.38) / 0.62
                vv.card = view_of(new_card, {
                  squash = 0.25 + 0.75 * anim.out_back(q),
                  ghost = q < 0.75,
                  name_p = q * 1.4,
                })
              end
              vv.rail_off = anim.lerp(off0, off1, anim.out_cubic(p))
              draw()
            end, function()
              if P then
                P.rail_off = off1
                P.view = { card = make_card(P.items[P.index], P.index, #P.items) }
                draw()
              end
            end)
          end)
        end
      end
    end
  end

  -- tag filter bar
  if G.tag_row > G.main_top and #P.tags > 0 then
    local tx = 2
    g:text(G.tag_row, tx, "TAGS ", "RetroDim")
    tx = tx + 5
    for _, tc in ipairs(P.tags) do
      local label = "#" .. card.fit(tc.tag, 16)
      local lw = dw(label)
      if tx + lw > W - 4 then
        g:text(G.tag_row, tx, "…", "RetroDim")
        break
      end
      local active = P.tag and P.tag:lower() == tc.key
      g:text(G.tag_row, tx, label, active and "RetroBright" or "RetroMid")
      local key = tc.key
      add_click(G, G.tag_row, G.tag_row, tx, tx + lw - 1, function()
        if not P then
          return
        end
        P.tag = (P.tag and P.tag:lower() == key) and nil or key
        P.index = 1
        apply_filter(nil, true)
      end)
      tx = tx + lw + 2
    end
  end

  -- search line
  local sr = G.search_row
  if sr > 0 then
    g:text(sr, 2, " / ", "RetroBright")
    if P.query ~= "" then
      local qtext = " " .. P.query .. (P.searching and "▌" or "")
      g:text(sr, 5, card.fit(qtext, W - 24), "RetroBright")
      if not P.searching then
        g:text(sr, math.min(5 + dw(qtext) + 2, W - 4), "  / edit · BS clear", "RetroDim")
      end
    else
      local ph = P.searching and " ▌" or " search titles, tags and full note text"
      g:text(sr, 5, card.fit(ph, W - 24), "RetroDim")
    end
  end

  -- footer hints
  local fr = G.footer_row
  if fr > 0 then
    if P.pending_delete then
      local note = P.items[P.index]
      local t = note and card.fit(note.title, 24) or "note"
      centered(g, fr, "Delete '" .. t .. "' to trash? press d again · Esc cancels", "RetroBright", W)
    elseif not P.help then
      local parts = {
        { "←→", "move" },
        { "⏎", "open" },
        { "/", "search" },
        { "n", "new" },
        { "d", "trash" },
        { "r", "rename" },
        { "p", "pin" },
        { "t", "tag" },
        { "[ ]", "scope" },
        { "v", "preview" },
        { "?", "help" },
        { "q", "close" },
      }
      local drop = { "?", "v", "[ ]", "p", "r", "d", "n", "/" }
      local function total()
        local w = 0
        for _, k in ipairs(parts) do
          w = w + dw(k[1]) + dw(k[2]) + 4
        end
        return w
      end
      for _, d in ipairs(drop) do
        if total() <= W - 2 then
          break
        end
        for i, k in ipairs(parts) do
          if k[1] == d then
            table.remove(parts, i)
            break
          end
        end
      end
      local segs, w = {}, 0
      for i, k in ipairs(parts) do
        if i > 1 then
          segs[#segs + 1] = { " · ", "RetroDim" }
          w = w + 3
        end
        segs[#segs + 1] = { k[1], "RetroBright" }
        segs[#segs + 1] = { " " .. k[2], "RetroMid" }
        w = w + dw(k[1]) + dw(k[2]) + 1
      end
      local col = math.max(math.floor((W - w) / 2), 0)
      for _, s in ipairs(segs) do
        g:text(fr, col, s[1], s[2])
        col = col + dw(s[1])
      end
    end
  end

  cv:render(g:overlays())
end

-- ---------------------------------------------------------------------------
-- Selection / actions
-- ---------------------------------------------------------------------------

local function settle()
  if not P then
    return
  end
  P.preview_cache = nil
  P.view = { card = make_card(P.items[P.index], P.index, #P.items) }
  P.rail_off = rail_target()
  draw()
end

local function move(delta)
  if not P or P.help then
    return
  end
  local n = #P.items
  if n == 0 then
    return
  end
  local old_idx = P.index
  local new_idx = (old_idx - 1 + delta) % n + 1
  if new_idx == old_idx then
    return
  end
  local old_note = P.items[old_idx]
  local new_note = P.items[new_idx]
  local old_card = make_card(old_note, old_idx, n)
  local new_card = make_card(new_note, new_idx, n)
  local off0 = P.rail_off or 0
  local W = P.cv and P.cv:valid() and P.cv.w or 80
  local off1 = rail.target(P.rail, new_idx, W)
  P.index = new_idx
  P.pending_delete = nil
  P.preview_scroll = 0
  P.preview_cache = nil
  anim.cancel()
  anim.run(240, function(p)
    if not P then
      return
    end
    local v = P.view
    if p < 0.38 then
      v.card = view_of(old_card, { squash = 1 - 0.75 * anim.out_cubic(p / 0.38), ghost = true })
    else
      local q = (p - 0.38) / 0.62
      v.card = view_of(new_card, {
        squash = 0.25 + 0.75 * anim.out_back(q),
        ghost = q < 0.75,
        name_p = q * 1.4,
      })
    end
    v.rail_off = anim.lerp(off0, off1, anim.out_cubic(p))
    draw()
  end, function()
    if P then
      P.rail_off = off1
      P.view = { card = make_card(P.items[P.index], P.index, #P.items) }
      draw()
    end
  end)
end

local function close()
  if not P then
    return
  end
  local p = P
  P = nil
  anim.cancel()
  pcall(api.nvim_del_augroup_by_name, "NotesPicker")
  if p.cv then
    p.cv:close()
  end
end

local function open_selected()
  if not P then
    return
  end
  local note = P.items[P.index]
  if not note then
    return
  end
  local path = note.path
  close()
  vim.schedule(function()
    require("notes.editor").open(path)
  end)
end

local function new_note()
  close()
  vim.schedule(function()
    require("notes.init").new_note()
  end)
end

local function pin_selected()
  local note = P and P.items[P.index]
  if not note then
    return
  end
  P.pending_delete = nil
  local pinned, err = store.toggle_pin(note.path)
  if pinned == nil then
    notify("Notes: pin failed: " .. tostring(err), vim.log.levels.ERROR)
    return
  end
  require("notes.editor").reload_from_disk(note.path)
  reload_all()
  apply_filter(note.path, false)
end

local function delete_selected()
  local note = P and P.items[P.index]
  if not note then
    return
  end
  if P.pending_delete ~= note.path then
    P.pending_delete = note.path
    draw()
    return
  end
  P.pending_delete = nil
  local target, err = store.trash(note.path)
  if not target then
    notify("Notes: trash failed: " .. tostring(err), vim.log.levels.ERROR)
    return
  end
  require("notes.editor").handle_deleted(note.path)
  reload_all()
  apply_filter(nil, false)
  notify("Notes: moved '" .. note.title .. "' to trash", vim.log.levels.INFO)
end

local function rename_selected()
  local note = P and P.items[P.index]
  if not note then
    return
  end
  P.pending_delete = nil
  vim.ui.input({ prompt = "Rename note: ", default = note.title }, function(input)
    if not P or input == nil then
      return
    end
    input = trim(input)
    if input == "" or input == note.title then
      return
    end
    local new_path, err = store.rename(note.path, input)
    if not new_path then
      notify("Notes: rename failed: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    require("notes.editor").handle_renamed(note.path, new_path)
    if P then
      reload_all()
      apply_filter(new_path, true)
    end
  end)
end

local function cycle_tag(delta)
  if not P then
    return
  end
  local tags = P.tags or {}
  if #tags == 0 then
    notify("Notes: no tags yet", vim.log.levels.INFO)
    return
  end
  if delta == 0 or not P.tag then
    P.tag = delta == 0 and nil or tags[1].key
  else
    local cur = P.tag:lower()
    local idx
    for i, tc in ipairs(tags) do
      if tc.key == cur then
        idx = i
        break
      end
    end
    if not idx then
      P.tag = tags[1].key
    else
      local n = (idx - 1 + delta) % #tags + 1
      P.tag = tags[n].key
    end
  end
  P.index = 1
  apply_filter(nil, true)
end

local function cycle_scope(delta)
  if not P then
    return
  end
  local scopes = P.scopes or {}
  local cur
  for i, s in ipairs(scopes) do
    if s.id == P.scope then
      cur = i
      break
    end
  end
  cur = cur or 1
  local n = (cur - 1 + delta) % #scopes + 1
  P.scope = scopes[n].id
  P.index = 1
  apply_filter(nil, true)
end

local function scroll_preview(delta)
  if not P then
    return
  end
  P.preview_scroll = math.max(P.preview_scroll + delta, 0)
  draw()
end

local function search_prompt()
  if not P or P.help then
    return
  end
  P.pending_delete = nil
  local old = P.query
  local query = old
  P.searching = true
  while P do
    draw()
    pcall(vim.cmd, "redraw")
    local ch = vim.fn.getcharstr()
    if ch == "\27" or ch == "\3" then
      P.query = old
      P.searching = false
      P.index = 1
      apply_filter(nil, false)
      return
    elseif ch == "\r" or ch == "\n" then
      P.searching = false
      apply_filter(nil, false)
      return
    elseif ch == "\127" or ch == "\8" then
      if #query > 0 then
        local chars = vim.fn.strchars(query)
        query = vim.fn.strcharpart(query, 0, math.max(chars - 1, 0))
        P.query = query
        P.index = 1
        apply_filter(nil, false)
      end
    elseif ch == "\21" then
      query = ""
      P.query = ""
      P.index = 1
      apply_filter(nil, false)
    elseif ch ~= "" then
      query = query .. ch
      P.query = query
      P.index = 1
      apply_filter(nil, false)
    end
  end
  P.searching = false
end

-- ---------------------------------------------------------------------------
-- Input
-- ---------------------------------------------------------------------------

local function on_mouse()
  if not P then
    return
  end
  local m = vim.fn.getmousepos()
  if not (P.cv and m.winid == P.cv.win) then
    return
  end
  local row = (m.winrow or 1) - 1
  local col = (m.wincol or 1) - 1
  for _, c in ipairs(P.clicks) do
    if row >= c.r0 and row <= c.r1 and col >= c.c0 and col <= c.c1 then
      c.fn()
      return
    end
  end
end

local function on_wheel(dir)
  if not P or P.help then
    return
  end
  local G = geometry()
  if G and G.preview and P.preview_rect then
    local m = vim.fn.getmousepos()
    local row = (m.winrow or 1) - 1
    local col = (m.wincol or 1) - 1
    if row >= P.preview_rect.r0 and row <= P.preview_rect.r1 and col >= P.preview_rect.c0 and col <= P.preview_rect.c1 then
      scroll_preview(dir * 3)
      return
    end
  end
  move(dir)
end

local function map_keys(buf)
  local function m(keys, fn)
    for _, k in ipairs(type(keys) == "table" and keys or { keys }) do
      vim.keymap.set("n", k, fn, { buffer = buf, nowait = true, silent = true })
    end
  end
  local function wrap(fn)
    return function()
      if not P then
        return
      end
      fn()
    end
  end

  m({ "h", "k", "<Left>", "<Up>" }, wrap(function()
    move(-1)
  end))
  m({ "l", "j", "<Right>", "<Down>", "<Tab>" }, wrap(function()
    move(1)
  end))
  m("<S-Tab>", wrap(function()
    move(-1)
  end))
  m("<CR>", wrap(open_selected))
  m("n", wrap(function()
    if not P.help then
      new_note()
    end
  end))
  m("d", wrap(function()
    if not P.help then
      delete_selected()
    end
  end))
  m("r", wrap(function()
    if not P.help then
      rename_selected()
    end
  end))
  m("p", wrap(function()
    if not P.help then
      pin_selected()
    end
  end))
  m("t", wrap(function()
    if not P.help then
      cycle_tag(1)
    end
  end))
  m("T", wrap(function()
    if not P.help and P.tag then
      P.tag = nil
      P.index = 1
      apply_filter(nil, true)
    end
  end))
  m("[", wrap(function()
    cycle_scope(-1)
  end))
  m("]", wrap(function()
    cycle_scope(1)
  end))
  m("v", wrap(function()
    if P.help then
      return
    end
    P.preview = not P.preview
    apply_filter(nil, false)
  end))
  m("/", wrap(function()
    if P.help then
      return
    end
    search_prompt()
  end))
  m("<BS>", wrap(function()
    if P.query ~= "" then
      P.query = ""
      P.index = 1
      apply_filter(nil, false)
    end
  end))
  m("<C-u>", wrap(function()
    if P.query ~= "" then
      P.query = ""
      P.index = 1
      apply_filter(nil, false)
    end
  end))
  m("C", function()
    if not P or P.help then
      return
    end
    local note = P.items[P.index]
    if note then
      P.pending_delete = nil
      require("notes.ai").claude_send(note.path)
    end
  end)
  m("O", function()
    if not P or P.help then
      return
    end
    local note = P.items[P.index]
    if note then
      P.pending_delete = nil
      require("notes.ai").opencode_send(note.path)
    end
  end)
  m("?", function()
    if not P then
      return
    end
    P.pending_delete = nil
    P.help = not P.help
    draw()
  end)
  m({ "q", "<Esc>" }, function()
    if not P then
      return
    end
    if P.help then
      P.help = false
      draw()
      return
    end
    if P.pending_delete then
      P.pending_delete = nil
      draw()
      return
    end
    close()
  end)
  m("<LeftMouse>", on_mouse)
  m("<2-LeftMouse>", on_mouse)
  m("<ScrollWheelUp>", function()
    on_wheel(-1)
  end)
  m("<ScrollWheelDown>", function()
    on_wheel(1)
  end)
end

-- ---------------------------------------------------------------------------
-- Open
-- ---------------------------------------------------------------------------

---Open the picker. opts: restrict = { [path]=true }, title = string.
function M.open(opts)
  opts = opts or {}
  if P then
    return
  end
  canvas.palette()
  local cv = canvas.open()
  P = {
    cv = cv,
    all = {},
    items = {},
    index = 0,
    query = "",
    scope = "all",
    tag = nil,
    scopes = {},
    tags = {},
    preview = true,
    preview_scroll = 0,
    restrict = opts.restrict,
    title = opts.title,
    clicks = {},
    help = false,
    pending_delete = nil,
    searching = false,
    rail_off = 0,
    preview_cache = nil,
  }
  reload_all()
  P.items = filter_items()
  P.rail = rail_labels()
  P.index = #P.items > 0 and 1 or 0
  map_keys(cv.buf)

  local group = api.nvim_create_augroup("NotesPicker", { clear = true })
  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      canvas.palette()
      if P and not anim.busy() then
        draw()
      end
    end,
  })
  api.nvim_create_autocmd("VimResized", {
    group = group,
    callback = function()
      if not P then
        return
      end
      anim.finish()
      P.cv:resize()
      P.rail_off = rail_target()
      apply_filter(nil, false)
    end,
  })
  api.nvim_create_autocmd("WinLeave", {
    group = group,
    callback = function()
      if P and api.nvim_get_current_win() == P.cv.win then
        vim.schedule(function()
          if P and api.nvim_get_current_win() ~= P.cv.win then
            close()
          end
        end)
      end
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = cv.buf,
    callback = function()
      if P and P.cv and P.cv.buf == cv.buf then
        P = nil
        anim.cancel()
        pcall(api.nvim_del_augroup_by_name, "NotesPicker")
      end
    end,
  })

  if #P.items == 0 then
    draw()
    return
  end
  -- power-on: card springs out of the clamps, title decodes in
  local note = P.items[1]
  local c0 = make_card(note, 1, #P.items)
  P.rail_off = rail_target()
  P.view = { card = view_of(c0, { squash = 0.1, dim = true, name_p = 0 }) }
  anim.cancel()
  anim.run(340, function(p)
    if not P then
      return
    end
    P.view.card = view_of(c0, {
      squash = 0.1 + 0.9 * anim.out_back(p),
      dim = p < 0.4,
      name_p = p * 1.3,
    })
    draw()
  end, settle)
end

function M.close()
  close()
end

return M
