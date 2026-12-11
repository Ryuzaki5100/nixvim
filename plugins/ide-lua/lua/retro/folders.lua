-- Folder-card picker: a retro directory navigator. It starts in the folder
-- you launched from; only directories ever become cards (never files).
--
-- Three ways to see what's where:
--   the card       the selected folder, with its own subfolders as chips
--   the tab rail   every folder here, like labels in a filing drawer
--   the stars      this folder as a sun, subfolders as stars, theirs as moons
--
--   ← → / j k   choose            l / Tab        go inside
--   h / BS / -  go out (to /)     Enter          make it the working dir
--   f           cd + find files   /              jump to a folder below
--   ~           home              H              hidden folders on/off
--   t           theme             r              replay intro
--   ?           help              q / Esc        close
local canvas = require("retro.canvas")
local anim = require("retro.anim")
local card = require("retro.card")
local rail = require("retro.rail")
local stars = require("retro.stars")

local M = {}

local api = vim.api
local uv = vim.uv

local function dw(s)
  return vim.fn.strdisplaywidth(s)
end

local function rep(s, n)
  return n > 0 and string.rep(s, n) or ""
end

-- ---------------------------------------------------------------------------
-- History + filesystem
-- ---------------------------------------------------------------------------

local state_path = vim.fn.stdpath("state") .. "/folders.json"
local history

local function load_history()
  if history then
    return history
  end
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(state_path), "\n"))
  end)
  history = (ok and type(data) == "table") and data or {}
  return history
end

local function record(dir)
  load_history()[dir] = os.time()
  pcall(function()
    vim.fn.mkdir(vim.fn.fnamemodify(state_path, ":h"), "p")
    vim.fn.writefile({ vim.json.encode(history) }, state_path)
  end)
end

local function ago(t)
  local d = os.time() - t
  if d < 60 then
    return "JUST NOW"
  elseif d < 3600 then
    return math.floor(d / 60) .. "M AGO"
  elseif d < 86400 then
    return math.floor(d / 3600) .. "H AGO"
  end
  return math.floor(d / 86400) .. "D AGO"
end

local function is_dir(path)
  local st = uv.fs_stat(path) -- follows symlinks: a link to a file is skipped
  return st and st.type == "directory"
end

local S -- active picker state
local dcache = {} -- "<hidden>\0<limit>\0<dir>" -> subdirectories, reset on every open

-- Scan budgets: a frame must never stall on a huge folder (~/Library,
-- /nix/store). Cards list up to MAX_CARDS folders; peeks and star moons
-- only need a handful, so they stop early.
local MAX_CARDS = 2000
local PEEK = 60

---Subdirectories of `dir` (never files), sorted A-Z, at most `limit`.
---Returns the list and whether it was cut short. Cached per open.
local function subdirs(dir, limit)
  limit = limit or MAX_CARDS
  local hidden = S and S.hidden or false
  local key = tostring(hidden) .. "\0" .. limit .. "\0" .. dir
  local hit = dcache[key]
  if hit then
    return hit[1], hit[2]
  end
  local out, cut = {}, false
  local fs = uv.fs_scandir(dir)
  if fs then
    while true do
      if #out >= limit then
        cut = true
        break
      end
      local name, typ = uv.fs_scandir_next(fs)
      if not name then
        break
      end
      local full = vim.fs.joinpath(dir, name)
      local dirlike = typ == "directory" or (typ == "link" and is_dir(full))
      if dirlike and name ~= ".git" and (hidden or name:sub(1, 1) ~= ".") then
        out[#out + 1] = full
      end
    end
  end
  table.sort(out, function(a, b)
    return vim.fs.basename(a):lower() < vim.fs.basename(b):lower()
  end)
  dcache[key] = { out, cut }
  return out, cut
end

---"12", or "60+" when the scan stopped early.
local function count_label(dir)
  local kids, cut = subdirs(dir, PEEK)
  return #kids, cut and (#kids .. "+") or tostring(#kids)
end

local function parent(dir)
  local p = vim.fs.dirname(dir)
  return (p and p ~= "") and p or "/"
end

local function display_name(dir)
  if dir == "/" then
    return "/"
  end
  return vim.fs.basename(dir)
end

-- Git branch without spawning git: find .git upward and read HEAD.
local branch_cache = {}
local function read(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local t = f:read("*l")
  f:close()
  return t
end
local function branch(dir)
  local hit = branch_cache[dir]
  if hit ~= nil then
    return hit
  end
  local result = false
  local git = vim.fs.find(".git", { upward = true, path = dir, limit = 1 })[1]
  if git then
    local gitdir = git
    local st = uv.fs_stat(git)
    if st and st.type == "file" then -- worktree / submodule: "gitdir: <path>"
      local line = read(git) or ""
      local target = line:match("^gitdir:%s*(.-)%s*$")
      if target then
        gitdir = target:sub(1, 1) == "/" and target or vim.fs.joinpath(vim.fs.dirname(git), target)
      end
    end
    local head = read(vim.fs.joinpath(gitdir, "HEAD")) or ""
    local ref = head:match("^ref:%s*refs/heads/(.+)$")
    result = ref or (head:match("^%x+$") and ("@" .. head:sub(1, 7))) or false
  end
  branch_cache[dir] = result
  return result
end

-- ---------------------------------------------------------------------------
-- Model
-- ---------------------------------------------------------------------------

local function load_location(dir, select)
  S.location = dir
  S.cards = { dir }
  vim.list_extend(S.cards, (subdirs(dir)))
  S.index = 1
  if select then
    for i, c in ipairs(S.cards) do
      if c == select then
        S.index = i
        break
      end
    end
  end
  -- one card size per folder, so swaps don't jump around
  local widest = 0
  local labels = {}
  for i, c in ipairs(S.cards) do
    local name = display_name(c)
    widest = math.max(widest, dw(name))
    labels[i] = i == 1 and "·" or card.fit(name, 18)
  end
  S.inner = math.min(math.max(36, widest + 12), 56)
  S.rail = rail.layout(labels)
end

---Chip rows for the folders inside `dir`: ┌src┐ ┌docs┐ … +3 MORE
---`total` is the real folder count (kids may be a capped sample).
local function chip_rows(kids, total, width, max_rows)
  local rows, row, used, shown = {}, {}, 0, 0
  for _, k in ipairs(kids) do
    local chip = "┌" .. card.fit(display_name(k), 16) .. "┐"
    local w = dw(chip)
    if used > 0 and used + 1 + w > width then
      rows[#rows + 1] = row
      if #rows == max_rows then
        row = nil
        break
      end
      row, used = {}, 0
    end
    row[#row + 1] = { chip, w }
    used = used + (used > 0 and 1 or 0) + w
    shown = shown + 1
  end
  if row and #row > 0 then
    rows[#rows + 1] = row
  end
  local function width_of(r)
    local w = 0
    for i, c in ipairs(r) do
      w = w + c[2] + (i > 1 and 1 or 0)
    end
    return w
  end
  local rest = total - shown
  if rest > 0 and #rows > 0 then
    local last = rows[#rows]
    local more = "+" .. rest .. " MORE"
    -- drop chips off the end until the count fits (bounded: one per chip)
    while #last > 0 and width_of(last) + 1 + dw(more) > width do
      table.remove(last)
      rest = rest + 1
      more = "+" .. rest .. " MORE"
    end
    last[#last + 1] = { more, dw(more) }
  end
  local out = {}
  for i, r in ipairs(rows) do
    local parts = {}
    for j, c in ipairs(r) do
      parts[j] = c[1]
    end
    out[i] = table.concat(parts, " ")
  end
  return out
end

---Everything a card shows for `dir`, in the current folder's numbering.
local function make_card(dir)
  local idx
  for i, c in ipairs(S.cards) do
    if c == dir then
      idx = i
      break
    end
  end
  local name = display_name(dir)
  local tag = dir == S.location and "THIS FOLDER"
    or (idx and ("FOLDER " .. (idx - 1) .. " / " .. (#S.cards - 1)) or "FOLDER")
  local letter = vim.fn.strcharpart(name, 0, 1):upper()
  if dw(letter) ~= 1 then
    letter = "#"
  end
  local kids = subdirs(dir, PEEK)
  local nkids, nlabel = count_label(dir)
  local when = load_history()[dir]
  local info = {}
  local br = branch(dir)
  if br then
    info[#info + 1] = "⎇ " .. br
  end
  info[#info + 1] = nlabel == "1" and "1 FOLDER INSIDE" or (nlabel .. " FOLDERS INSIDE")

  local bot = {
    { text = "", prio = 9 },
    { text = when and ("OPENED " .. ago(when)) or "UNOPENED", group = "RetroBright", prio = 1 },
    { text = table.concat(info, "  ·  "), group = "RetroMid", prio = 4 },
  }
  if nkids == 0 then
    bot[#bot + 1] = { text = "EMPTY DRAWER", group = "RetroDim", prio = 2 }
  else
    local max_rows = (S.cv.h >= 30) and 2 or 1
    for k, r in ipairs(chip_rows(kids, nkids, S.inner - 4, max_rows)) do
      bot[#bot + 1] = { text = r, group = "RetroMid", prio = 2 + k * 0.5 }
    end
  end
  bot[#bot + 1] = { text = "", prio = 9 }

  return {
    dir = dir,
    letter = letter,
    top = {
      { text = tag, group = "RetroDim", prio = 3 },
      { text = "", prio = 8 },
      { text = name, group = "RetroBright", prio = 1, key = "name" },
      { text = vim.fn.fnamemodify(dir, ":~"), group = "RetroDim", prio = 2, tail = true },
    },
    bot = bot,
  }
end

---A card plus animation options; a partly decoded name while name_p < 1.
local function card_view(c, o)
  local v = {}
  for k, x in pairs(c) do
    v[k] = x
  end
  for k, x in pairs(o or {}) do
    v[k] = x
  end
  if o and o.name_p and o.name_p < 1 then
    v.top = {}
    for i, it in ipairs(c.top) do
      if it.key == "name" then
        v.top[i] = { text = anim.decode(it.text, o.name_p, #c.dir), group = it.group, prio = it.prio }
      else
        v.top[i] = it
      end
    end
  end
  return v
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------

local HELP = {
  "← → / j k   choose a folder",
  "l / Tab     go inside the selected folder",
  "h / BS / -  go out to the parent folder",
  "Enter       make it the working directory",
  "f           working directory + find files",
  "/           jump to any folder below",
  "~           home folder",
  "H           show hidden folders",
  "t           change theme",
  "r           replay the intro",
  "q / Esc     close",
  "",
  "card   the folder, with its folders as chips",
  "tabs   every folder here",
  "stars  folders here; moons are folders inside",
}

local function geometry()
  local W, H = S.cv.w, S.cv.h
  local stars_on = W >= 110 and H >= 24
  local cx = stars_on and math.floor(W * 0.34) or math.floor(W / 2)
  local inner = math.min(S.inner, W - 30)
  if stars_on then
    inner = math.min(inner, 2 * (cx - 14) - 2)
  end
  inner = math.max(inner, 20)
  local cy = math.floor((3 + H - 8) / 2)
  local L0 = cx - math.floor((inner + 2) / 2)
  local R0 = L0 + inner + 1
  local panel = stars_on and { c0 = R0 + 15, c1 = W - 3, r0 = 3, r1 = H - 9 } or nil
  if panel and panel.c1 - panel.c0 < 24 then
    panel = nil
  end
  return {
    W = W,
    H = H,
    cx = cx,
    cy = cy,
    inner = inner,
    L0 = L0,
    R0 = R0,
    panel = panel,
    max_top = math.max(cy - 5, 0),
    max_bot = math.max(H - 11 - cy, 0),
  }
end

local function rail_target()
  return rail.target(S.rail, S.index, S.cv.w)
end

local function centered(g, row, segs, W)
  local w = 0
  for _, s in ipairs(segs) do
    w = w + dw(s[1])
  end
  local col = math.floor((W - w) / 2)
  for _, s in ipairs(segs) do
    col = g:text(row, col, s[1], s[2])
  end
end

local function draw_crumb(g, G)
  local path = vim.fn.fnamemodify(S.location, ":~")
  local parts = vim.split(path, "/", { plain = true, trimempty = true })
  if path:sub(1, 1) == "/" then
    table.insert(parts, 1, "/")
  end
  local segs, w = {}, 0
  for i, p in ipairs(parts) do
    if i > 1 then
      segs[#segs + 1] = { " › ", "RetroDim" }
    end
    segs[#segs + 1] = { p, i == #parts and "RetroBright" or "RetroMid" }
    w = w + dw(p) + 3
  end
  if w > G.W - 8 then
    segs = { { card.fit_tail(path, G.W - 8), "RetroMid" } }
  end
  centered(g, 1, segs, G.W)
end

local function draw_clamps(g, G)
  local before, after = math.min(S.index - 1, 5), math.min(#S.cards - S.index, 5)
  local lb, rb = {}, {}
  for i = 1, 5 do
    lb[i] = i > 5 - before and "▬" or " "
    rb[i] = i <= after and "▬" or " "
  end
  g:text(G.cy, G.L0 - 12, table.concat(lb, " "), "RetroBright")
  g:text(G.cy, G.L0 + 3, "▐██▌", "RetroBright")
  g:text(G.cy, G.R0 - 6, "▐██▌", "RetroBright")
  g:text(G.cy, G.R0 + 4, table.concat(rb, " "), "RetroBright")
end

local function draw_help(g, G)
  local w = 0
  for _, h in ipairs(HELP) do
    w = math.max(w, dw(h))
  end
  w = w + 4
  local top = G.cy - math.floor(#HELP / 2) - 1
  local L = math.floor((G.W - w) / 2)
  g:text(top, L, "┌─ KEYS " .. rep("─", w - 9) .. "┐", "RetroMid")
  for i, h in ipairs(HELP) do
    g:text(top + i, L, "│ " .. rep(" ", w - 4) .. " │", "RetroMid")
    g:text(top + i, L + 2, h, "RetroBright")
  end
  g:text(top + #HELP + 1, L, "└" .. rep("─", w - 2) .. "┘", "RetroMid")
end

local FOOTER = {
  { "←→", "choose" },
  { "l", "inside" },
  { "h", "out" },
  { "enter", "work here" },
  { "f", "files" },
  { "/", "jump" },
  { "t", "theme" },
  { "r", "intro" },
  { "?", "help" },
  { "q", "close" },
}

local function draw()
  if not S or not S.cv:valid() then
    return
  end
  local cv = S.cv
  local G = geometry()
  local g = canvas.grid(G.W, G.H)
  cv:clear()
  local v = S.view

  draw_crumb(g, G)

  local c = v.card.live and card_view(make_card(S.cards[S.index])) or v.card
  card.draw(g, { cx = G.cx, cy = G.cy, inner = G.inner, max_top = G.max_top, max_bot = G.max_bot }, c)
  draw_clamps(g, G)

  if not v.rail_hidden then
    rail.draw(g, G.H - 7, S.rail, S.index, v.rail_off or rail_target(), G.W)
    centered(g, G.H - 4, {
      { "◂ ", "RetroDim" },
      { tostring(S.index), "RetroBright" },
      { " / " .. #S.cards, "RetroMid" },
      { " ▸", "RetroDim" },
    }, G.W)
  end

  if G.panel then
    local st = v.stars.live and { loc = S.location, sel = S.cards[S.index], p = 1 } or v.stars
    local kids = subdirs(st.loc)
    stars.draw(cv, g, G.panel, {
      children = kids,
      sel = st.sel,
      p = st.p,
      fade = st.fade,
      tick = S.tick,
      count = function(p)
        return #subdirs(p, 8) -- moons cap at 8 anyway
      end,
      name = display_name,
      center_sel = st.sel == st.loc,
      labels = true,
    })
  end

  if S.help then
    draw_help(g, G)
  end

  -- narrow screens drop the least needed hints first
  local keys, drop = vim.list_slice(FOOTER), { "r", "t", "/", "f", "h", "l" }
  local function width()
    local w = 0
    for _, k in ipairs(keys) do
      w = w + dw(k[1]) + dw(k[2]) + 4
    end
    return w
  end
  for _, d in ipairs(drop) do
    if width() <= G.W - 2 then
      break
    end
    for i, k in ipairs(keys) do
      if k[1] == d then
        table.remove(keys, i)
        break
      end
    end
  end
  local seg = {}
  for i, k in ipairs(keys) do
    if i > 1 then
      seg[#seg + 1] = { " · ", "RetroDim" }
    end
    seg[#seg + 1] = { k[1], "RetroBright" }
    seg[#seg + 1] = { " " .. k[2], "RetroMid" }
  end
  centered(g, G.H - 1, seg, G.W)

  cv:render(g:overlays())
end
M._draw = draw

---Back to the resting view: live card, live stars, rail centred.
local function settle()
  if not S then
    return
  end
  S.view = { card = { live = true }, stars = { live = true }, rail_off = rail_target() }
  draw()
end

-- ---------------------------------------------------------------------------
-- Motion
-- ---------------------------------------------------------------------------

local out_cubic, out_back, lerp = anim.out_cubic, anim.out_back, anim.lerp

---← →: the video's swap. The old card squashes toward the clamps leaving a
---ghost outline, then the new one springs out with its name decoding.
local function swap(d)
  anim.cancel()
  if #S.cards < 2 then
    return
  end
  local from = make_card(S.cards[S.index])
  local off0 = S.view.rail_off or rail_target()
  S.index = (S.index - 1 + d) % #S.cards + 1
  local to = make_card(S.cards[S.index])
  local off1 = rail_target()
  local sel = S.cards[S.index]
  anim.run(240, function(p)
    local v = S.view
    if p < 0.38 then
      v.card = card_view(from, { squash = 1 - 0.75 * out_cubic(p / 0.38), ghost = true })
    else
      local q = (p - 0.38) / 0.62
      v.card = card_view(to, { squash = 0.25 + 0.75 * out_back(q), ghost = q < 0.75, name_p = q * 1.4 })
    end
    v.rail_off = lerp(off0, off1, out_cubic(p))
    v.stars = { loc = S.location, sel = sel, p = 1 }
    draw()
  end, settle)
end

---Move to another folder. "in": the lid opens and the card zooms through,
---the old stars fly outward. "out": the card shrinks to a point and the old
---stars collapse into their sun. Then the new card springs out.
local function go(loc, select, mode)
  anim.cancel()
  local old_loc, old_sel = S.location, S.cards[S.index]
  local from = make_card(old_sel)
  load_location(loc, select)
  local to = make_card(S.cards[S.index])
  local sel = S.cards[S.index]
  local split = mode == "in" and 0.5 or 0.4
  anim.run(mode == "in" and 420 or 320, function(p)
    local v = S.view
    v.rail_off = rail_target()
    if p < split then
      v.rail_hidden = true
      if mode == "in" then
        if p < 0.28 then
          local q = p / 0.28
          v.card = card_view(from, { lid = out_cubic(q) })
          v.stars = { loc = old_loc, sel = old_sel, p = 1 + 0.4 * q }
        else
          local q = (p - 0.28) / 0.22
          v.card = card_view(from, { lid = 1, zoom = 1 + 0.6 * out_cubic(q), dim = true })
          v.stars = { loc = old_loc, sel = old_sel, p = 1.4 + 1.4 * q, fade = true }
        end
      else
        local q = out_cubic(p / split)
        v.card = card_view(from, { zoom = 1 - 0.95 * q, dim = q > 0.5 })
        v.stars = { loc = old_loc, sel = old_sel, p = 1 - q, fade = q > 0.6 }
      end
    else
      local q = (p - split) / (1 - split)
      v.rail_hidden = false
      v.card = card_view(to, { squash = 0.15 + 0.85 * out_back(q), ghost = q < 0.6, name_p = q * 1.4 })
      v.stars = { loc = S.location, sel = sel, p = out_cubic(q) }
    end
    draw()
  end, settle)
end

---Opening: the card springs out of the clamps and the sky draws in.
local function power_on()
  local to = make_card(S.cards[S.index])
  local sel = S.cards[S.index]
  S.view = { card = card_view(to, { squash = 0 }), stars = { loc = S.location, sel = sel, p = 0 }, rail_off = rail_target() }
  anim.run(380, function(p)
    local v = S.view
    v.card = card_view(to, { squash = 0.1 + 0.9 * out_back(p), dim = p < 0.4, name_p = p * 1.3 })
    v.stars = { loc = S.location, sel = sel, p = out_cubic(p) }
    v.rail_hidden = p < 0.3
    draw()
  end, settle)
end

-- ---------------------------------------------------------------------------
-- Actions
-- ---------------------------------------------------------------------------

local function close()
  if not S then
    return
  end
  anim.cancel()
  anim.stop_idle()
  local cv = S.cv
  S = nil
  pcall(api.nvim_del_augroup_by_name, "RetroFolders")
  cv:close()
end

---Re-root (or open) Neo-tree on `dir`, never creating a second tree.
function M.neotree(dir, focus)
  local ok = pcall(vim.cmd, ("Neotree filesystem %s dir=%s"):format(focus and "focus" or "show", vim.fn.fnameescape(dir)))
  return ok
end

local function choose(then_fn)
  local dir = S.cards[S.index]
  close()
  vim.cmd.cd(vim.fn.fnameescape(dir))
  record(dir)
  vim.schedule(function()
    M.neotree(dir, not then_fn)
    if then_fn then
      then_fn(dir)
    end
  end)
end

local function suspend_until_closed(open_fn)
  -- hide the picker while a Telescope picker runs, come back after
  local keep = { location = S.location, sel = S.cards[S.index], hidden = S.hidden }
  close()
  open_fn(function(target_loc, target_sel)
    M.open({ location = target_loc or keep.location, select = target_sel or keep.sel, hidden = keep.hidden })
  end)
  vim.schedule(function()
    local buf = api.nvim_get_current_buf()
    if vim.bo[buf].filetype == "TelescopePrompt" then
      api.nvim_create_autocmd({ "BufWipeout", "BufUnload" }, {
        buffer = buf,
        once = true,
        callback = function()
          vim.schedule(function()
            if not S and not M._resumed then
              M.open({ location = keep.location, select = keep.sel, hidden = keep.hidden })
            end
            M._resumed = nil
          end)
        end,
      })
    end
  end)
end

local function jump()
  local base = S.location
  local hidden = S.hidden
  suspend_until_closed(function(resume)
    local dirs = {}
    for name, typ in vim.fs.dir(base, {
      depth = 4,
      skip = function(n)
        return n ~= ".git" and n ~= "node_modules" and (hidden or n:sub(1, 1) ~= ".")
      end,
    }) do
      if typ == "directory" or (typ == "link" and is_dir(vim.fs.joinpath(base, name))) then
        table.insert(dirs, name)
      end
    end
    local pickers = require("telescope.pickers")
    local finders = require("telescope.finders")
    local conf = require("telescope.config").values
    local actions = require("telescope.actions")
    local st = require("telescope.actions.state")
    pickers
      .new(require("telescope.themes").get_dropdown({}), {
        prompt_title = "  Jump to folder",
        finder = finders.new_table({ results = dirs }),
        sorter = conf.generic_sorter({}),
        attach_mappings = function(bufnr)
          actions.select_default:replace(function()
            local sel = st.get_selected_entry()
            M._resumed = true
            actions.close(bufnr)
            if sel then
              local full = vim.fs.joinpath(base, sel[1])
              vim.schedule(function()
                resume(parent(full), full)
              end)
            else
              vim.schedule(resume)
            end
          end)
          return true
        end,
      })
      :find()
  end)
end

local function theme()
  suspend_until_closed(function()
    require("telescope.builtin").colorscheme({ enable_preview = true })
  end)
end

local function map_keys(buf)
  local function m(keys, fn)
    for _, k in ipairs(type(keys) == "table" and keys or { keys }) do
      vim.keymap.set("n", k, fn, { buffer = buf, nowait = true, silent = true })
    end
  end
  m({ "<Right>", "j", "<Down>" }, function()
    swap(1)
  end)
  m({ "<Left>", "k", "<Up>" }, function()
    swap(-1)
  end)
  m({ "l", "<Tab>" }, function()
    if S.index == 1 then
      -- inside "this folder" = its first subfolder
      swap(1)
      return
    end
    go(S.cards[S.index], nil, "in")
  end)
  m({ "h", "<BS>", "-" }, function()
    if S.location == "/" then
      return
    end
    go(parent(S.location), S.location, "out")
  end)
  m("<CR>", function()
    anim.finish()
    choose()
  end)
  m("f", function()
    anim.finish()
    choose(function()
      require("telescope.builtin").find_files()
    end)
  end)
  m("/", function()
    anim.finish()
    jump()
  end)
  m("~", function()
    go(vim.fs.normalize(vim.fn.expand("~")), nil, "in")
  end)
  m("H", function()
    anim.finish()
    local sel = S.cards[S.index]
    S.hidden = not S.hidden
    load_location(S.location, sel)
    settle()
  end)
  m("t", function()
    anim.finish()
    theme()
  end)
  m("r", function()
    anim.finish()
    local keep = { location = S.location, select = S.cards[S.index], hidden = S.hidden }
    close()
    require("retro.splash").play({
      on_done = function()
        M.open(keep)
      end,
    })
  end)
  m("?", function()
    anim.cancel()
    S.help = not S.help
    settle()
  end)
  m({ "q", "<Esc>" }, close)
end

---Open the picker. opts.location (default: cwd), opts.select, opts.hidden.
function M.open(opts)
  opts = opts or {}
  if S then
    return
  end
  dcache = {}
  local cv = canvas.open()
  S = { cv = cv, hidden = opts.hidden or false, tick = 0 }
  load_location(vim.fs.normalize(opts.location or vim.fn.getcwd()), opts.select)
  map_keys(cv.buf)

  local group = api.nvim_create_augroup("RetroFolders", { clear = true })
  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      canvas.palette()
      if S and not anim.busy() then
        draw()
      end
    end,
  })
  api.nvim_create_autocmd("VimResized", {
    group = group,
    callback = function()
      anim.finish()
      cv:resize()
      settle()
    end,
  })
  api.nvim_create_autocmd("WinLeave", {
    group = group,
    callback = function()
      -- leaving the picker window (e.g. :q, mouse) closes it cleanly
      if S and api.nvim_get_current_win() == cv.win then
        vim.schedule(function()
          if S and S.cv == cv and api.nvim_get_current_win() ~= cv.win then
            close()
          end
        end)
      end
    end,
  })

  -- stars twinkle and moons drift while the picker is idle
  anim.idle(180, function()
    if S and S.cv == cv then
      S.tick = S.tick + 1
      draw()
    end
  end)
  power_on()
end

---Neo-tree follows every working-directory change (one tree, re-rooted).
function M.follow_cwd()
  api.nvim_create_autocmd("DirChanged", {
    group = api.nvim_create_augroup("RetroNeotreeCwd", { clear = true }),
    pattern = "global",
    callback = function()
      local cwd = vim.fn.getcwd()
      local has_tree = false
      for _, w in ipairs(api.nvim_list_wins()) do
        if vim.bo[api.nvim_win_get_buf(w)].filetype == "neo-tree" then
          has_tree = true
        end
      end
      if not has_tree then
        return
      end
      local ok, mgr = pcall(require, "neo-tree.sources.manager")
      local root = ok and mgr.get_state("filesystem").path
      if root ~= cwd then
        vim.schedule(function()
          M.neotree(cwd, false)
        end)
      end
    end,
  })
end

return M
