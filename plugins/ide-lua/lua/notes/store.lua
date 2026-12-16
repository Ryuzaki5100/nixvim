-- Notes store: plain Markdown files with YAML frontmatter under the notes
-- root (~/notes by default). Handles parsing/rendering, tags (frontmatter +
-- inline #tags), wikilinks/backlinks, notes/notebooks, inbox, daily notes and
-- trash. All functions take/return normalised absolute paths.
local M = {}

local uv = vim.uv
local state = require("notes.state")

M.version = 0

function M.bump()
  M.version = M.version + 1
end

-- ---------------------------------------------------------------------------
-- Paths and small helpers
-- ---------------------------------------------------------------------------

function M.dir()
  return state.notes_dir()
end

function M.normalize(path)
  return vim.fs.normalize(path)
end

function M.rel(path)
  if not path then
    return ""
  end
  local d = M.dir()
  path = M.normalize(path)
  if path == d then
    return ""
  end
  if vim.startswith(path, d .. "/") then
    return path:sub(#d + 2)
  end
  return path
end

function M.rel_dir(path)
  local rel = M.rel(path)
  local dir = vim.fs.dirname(rel)
  if not dir or dir == "." then
    return ""
  end
  return dir
end

function M.now()
  return os.date("%Y-%m-%dT%H:%M:%S")
end

function M.trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.display(path)
  return state.display(path)
end

---Slug used for note filenames (title stays in frontmatter).
function M.slugify(title)
  local s = tostring(title or ""):lower()
  s = s:gsub("[^%w%s%-_]+", ""):gsub("%s+", "-"):gsub("%-+", "-")
  s = s:gsub("^%-+", ""):gsub("%-+$", "")
  if s == "" then
    s = "untitled"
  end
  if #s > 80 then
    s = s:sub(1, 80):gsub("%-+$", "")
  end
  return s
end

function M.normalize_tag(tag)
  tag = tostring(tag or ""):gsub("^#+", "")
  tag = M.trim(tag):gsub("%s+", "-")
  if tag == "" then
    return nil
  end
  return tag
end

function M.normalize_tags(list)
  local out, seen = {}, {}
  for _, t in ipairs(list or {}) do
    local n = M.normalize_tag(t)
    if n and not seen[n:lower()] then
      seen[n:lower()] = true
      out[#out + 1] = n
    end
  end
  return out
end

local function yaml_quote(s)
  s = tostring(s or "")
  return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n") .. '"'
end

local function unquote(s)
  s = M.trim(s)
  local q = s:sub(1, 1)
  if q == '"' and s:sub(-1) == '"' then
    return (s:sub(2, -2):gsub('\\"', '"'):gsub("\\n", "\n"):gsub("\\\\", "\\"))
  elseif q == "'" and s:sub(-1) == "'" then
    return (s:sub(2, -2):gsub("''", "'"))
  end
  return s
end

-- ---------------------------------------------------------------------------
-- Frontmatter
-- ---------------------------------------------------------------------------

local function split_list(inner)
  local out, cur, quote = {}, {}, nil
  for i = 1, #inner do
    local c = inner:sub(i, i)
    if quote then
      cur[#cur + 1] = c
      if c == quote then
        quote = nil
      end
    elseif c == '"' or c == "'" then
      quote = c
      cur[#cur + 1] = c
    elseif c == "," then
      local v = unquote(table.concat(cur))
      if v ~= "" then
        out[#out + 1] = v
      end
      cur = {}
    else
      cur[#cur + 1] = c
    end
  end
  local v = unquote(table.concat(cur))
  if v ~= "" then
    out[#out + 1] = v
  end
  return out
end

local function parse_inline_list(s)
  s = M.trim(s)
  if s:sub(1, 1) ~= "[" or s:sub(-1) ~= "]" then
    return nil
  end
  return split_list(s:sub(2, -2))
end

---Split a document into raw frontmatter text and body.
local function split_doc(text)
  text = tostring(text or ""):gsub("\r\n", "\n")
  local first_end = text:find("\n", 1, true)
  if not first_end then
    return "", text
  end
  if not text:sub(1, first_end - 1):match("^%-%-%-%s*$") then
    return "", text
  end
  local pos = first_end + 1
  while pos <= #text do
    local e = text:find("\n", pos, true) or (#text + 1)
    local line = text:sub(pos, e - 1)
    if line:match("^%-%-%-%s*$") or line:match("^%.%.%.%s*$") then
      local fm = text:sub(first_end + 1, pos - 2)
      local body = e <= #text and text:sub(e + 1) or ""
      return fm, body
    end
    pos = e + 1
  end
  return "", text
end

local function parse_frontmatter(fm)
  local meta = { tags = {}, extra = {} }
  local lines = vim.split(fm or "", "\n", { plain = true })
  local i = 1
  while i <= #lines do
    local line = lines[i]
    local key, val = line:match("^([%w_%-]+):%s*(.-)%s*$")
    if key then
      if val == "" then
        local list = {}
        local j = i + 1
        while j <= #lines do
          local item = lines[j]:match("^%s+%-%s+(.-)%s*$")
          if not item then
            break
          end
          list[#list + 1] = unquote(item)
          j = j + 1
        end
        if #list > 0 then
          if key == "tags" then
            meta.tags = M.normalize_tags(list)
          else
            local safe = {}
            for _, it in ipairs(list) do
              safe[#safe + 1] = yaml_quote(it)
            end
            meta.extra[#meta.extra + 1] = { key = key, raw = "[" .. table.concat(safe, ", ") .. "]" }
          end
          i = j
        else
          if key == "tags" then
            meta.tags = {}
          else
            meta.extra[#meta.extra + 1] = { key = key, raw = "" }
          end
          i = i + 1
        end
      else
        if key == "title" then
          meta.title = unquote(val)
        elseif key == "tags" then
          meta.tags = M.normalize_tags(parse_inline_list(val) or { unquote(val) })
        elseif key == "created" then
          meta.created = unquote(val)
        elseif key == "updated" then
          meta.updated = unquote(val)
        elseif key == "pinned" then
          meta.pinned = val:lower() == "true"
        elseif key == "source_file" then
          meta.source_file = unquote(val)
        elseif key == "source_line" then
          meta.source_line = tonumber(val)
        else
          meta.extra[#meta.extra + 1] = { key = key, raw = val }
        end
        i = i + 1
      end
    else
      i = i + 1
    end
  end
  return meta
end

local function title_from_body(body, fallback)
  local lines = vim.split(body or "", "\n", { plain = true })
  local in_code = false
  for _, line in ipairs(lines) do
    if line:match("^%s*```") or line:match("^%s*~~~") then
      in_code = not in_code
    elseif not in_code then
      local t = line:match("^%s*#%s+(.-)%s*$")
      if t and t ~= "" then
        return M.trim(t:gsub("%s+#+%s*$", ""))
      end
    end
  end
  for _, line in ipairs(lines) do
    local t = M.trim(line)
    if t ~= "" and not t:match("^%-%-%-+$") and not t:match("^```") then
      t = t:gsub("^[>%-%*%+]%s*", ""):gsub("^%d+[.)]%s*", "")
      t = t:gsub("^%[.%]%s*", "")
      if t ~= "" then
        return t:sub(1, 80)
      end
    end
  end
  return fallback or "untitled"
end

---Parse a note's full text. Returns { meta, body, title, had_frontmatter }.
function M.parse_content(text, fallback_title)
  local fm, body = split_doc(text)
  local meta = parse_frontmatter(fm)
  if type(meta.tags) ~= "table" then
    meta.tags = {}
  end
  local title = (meta.title and meta.title ~= "") and meta.title or title_from_body(body, fallback_title)
  return { meta = meta, body = body, title = title, had_frontmatter = fm ~= "" }
end

local function render_frontmatter(meta)
  meta = meta or {}
  local lines = { "---" }
  lines[#lines + 1] = "title: " .. yaml_quote(meta.title or "")
  local tags = M.normalize_tags(meta.tags or {})
  if #tags > 0 then
    local safe = {}
    for _, t in ipairs(tags) do
      if t:match("^[%w][%w_%-/]*$") then
        safe[#safe + 1] = t
      else
        safe[#safe + 1] = yaml_quote(t)
      end
    end
    lines[#lines + 1] = "tags: [" .. table.concat(safe, ", ") .. "]"
  else
    lines[#lines + 1] = "tags: []"
  end
  if meta.created and meta.created ~= "" then
    lines[#lines + 1] = "created: " .. yaml_quote(meta.created)
  end
  if meta.updated and meta.updated ~= "" then
    lines[#lines + 1] = "updated: " .. yaml_quote(meta.updated)
  end
  if meta.pinned == true then
    lines[#lines + 1] = "pinned: true"
  end
  if meta.source_file and meta.source_file ~= "" then
    lines[#lines + 1] = "source_file: " .. yaml_quote(meta.source_file)
    lines[#lines + 1] = "source_line: " .. tostring(tonumber(meta.source_line) or 1)
  end
  for _, extra in ipairs(meta.extra or {}) do
    if extra.key and extra.key ~= "" then
      lines[#lines + 1] = extra.key .. ": " .. tostring(extra.raw or "")
    end
  end
  lines[#lines + 1] = "---"
  return table.concat(lines, "\n")
end

---Render frontmatter + body to a file's full text.
function M.render(meta, body)
  body = body or ""
  return render_frontmatter(meta) .. "\n" .. body
end

---Write a note from metadata + body (creating parent dirs).
function M.write(path, meta, body)
  local dir = vim.fs.dirname(path)
  if dir and dir ~= "" then
    vim.fn.mkdir(dir, "p")
  end
  local text = M.render(meta, body)
  local f, err = io.open(path, "wb")
  if not f then
    return nil, err
  end
  f:write(text)
  f:close()
  M.bump()
  return true
end

-- ---------------------------------------------------------------------------
-- Tags, links and reading
-- ---------------------------------------------------------------------------

---Inline #tags in a note body (outside frontmatter/code): #word at the start
---of a line or after whitespace.
function M.inline_tags(body)
  local tags, seen = {}, {}
  local function add(t)
    local n = M.normalize_tag(t)
    if n and not seen[n:lower()] then
      seen[n:lower()] = true
      tags[#tags + 1] = n
    end
  end
  local in_code = false
  for _, line in ipairs(vim.split(body or "", "\n", { plain = true })) do
    if line:match("^%s*```") or line:match("^%s*~~~") then
      in_code = not in_code
    elseif not in_code then
      local clean = line:gsub("`[^`]*`", "")
      local trimmed = clean:gsub("^%s+", "")
      local head = trimmed:match("^#([%a][%w_%-/]*)")
      if head then
        add(head)
      end
      for t in clean:gmatch("%s#([%a][%w_%-/]*)") do
        add(t)
      end
    end
  end
  return tags
end

---Wikilink targets [[Title]], [[Title|alias]] or [[Title#heading]].
function M.wikilinks(body)
  local out, seen = {}, {}
  local in_code = false
  for _, line in ipairs(vim.split(body or "", "\n", { plain = true })) do
    if line:match("^%s*```") or line:match("^%s*~~~") then
      in_code = not in_code
    elseif not in_code then
      local clean = line:gsub("`[^`]*`", "")
      for target in clean:gmatch("%[%[([^%]]+)%]%]") do
        local name = vim.trim(target:match("^([^|#]+)") or target)
        if name ~= "" and not seen[name:lower()] then
          seen[name:lower()] = true
          out[#out + 1] = name
        end
      end
    end
  end
  return out
end

---Read one note. Returns nil if it cannot be opened.
function M.read(path)
  path = M.normalize(path)
  local f = io.open(path, "rb")
  if not f then
    return nil
  end
  local raw = f:read("*a") or ""
  f:close()
  local fallback = vim.fs.basename(path):gsub("%.md$", "")
  local parsed = M.parse_content(raw, fallback)
  local fm_tags = M.normalize_tags(parsed.meta.tags or {})
  local inline = M.inline_tags(parsed.body)
  local tags, seen = {}, {}
  for _, t in ipairs(fm_tags) do
    if not seen[t:lower()] then
      seen[t:lower()] = true
      tags[#tags + 1] = t
    end
  end
  for _, t in ipairs(inline) do
    if not seen[t:lower()] then
      seen[t:lower()] = true
      tags[#tags + 1] = t
    end
  end
  local st = uv.fs_stat(path)
  return {
    path = path,
    rel = M.rel(path),
    dir = M.rel_dir(path),
    title = parsed.title ~= "" and parsed.title or fallback,
    meta = parsed.meta,
    body = parsed.body,
    raw = raw,
    tags = tags,
    frontmatter_tags = fm_tags,
    inline_tags = inline,
    pinned = parsed.meta.pinned == true,
    created = parsed.meta.created,
    updated = parsed.meta.updated,
    source_file = parsed.meta.source_file,
    source_line = parsed.meta.source_line,
    mtime = st and st.mtime.sec or 0,
    mtime_nsec = st and st.mtime.nsec or 0,
  }
end

local SKIP_DIRS = {
  [".git"] = true,
  ["trash"] = true,
  ["node_modules"] = true,
  [".obsidian"] = true,
}

---All notes under the root (trash and hidden directories excluded).
function M.list()
  local root = M.dir()
  local out = {}
  if not uv.fs_stat(root) then
    return out
  end
  local stack = { { root, 0 } }
  while #stack > 0 and #out < 2000 do
    local item = table.remove(stack)
    local dir, depth = item[1], item[2]
    local fs = uv.fs_scandir(dir)
    if fs then
      while true do
        if #out >= 2000 then
          break
        end
        local name, typ = uv.fs_scandir_next(fs)
        if not name then
          break
        end
        local full = vim.fs.joinpath(dir, name)
        if typ == "directory" then
          if depth < 6 and not SKIP_DIRS[name] and name:sub(1, 1) ~= "." then
            stack[#stack + 1] = { full, depth + 1 }
          end
        elseif typ == "file" or typ == "link" then
          if name:match("%.md$") and name:sub(1, 1) ~= "." then
            local note = M.read(full)
            if note then
              out[#out + 1] = note
            end
          end
        end
      end
    end
  end
  return out
end

local list_cache = { t = 0, version = -1, items = {} }

---Short-lived cache for completion/help paths that run while typing.
function M.list_cached(ttl)
  local now = uv.now()
  local ttl = ttl or 1500
  if list_cache.version == M.version and (now - list_cache.t) < ttl then
    return list_cache.items
  end
  local notes = M.list()
  list_cache = { t = now, version = M.version, items = notes }
  return notes
end

-- ---------------------------------------------------------------------------
-- Tags cache
-- ---------------------------------------------------------------------------

local tags_cache = { t = 0, version = -1, tags = {} }

---[{ tag, key, count }] across all notes, most used first.
function M.tag_counts()
  local now = uv.now()
  if tags_cache.version == M.version and (now - tags_cache.t) < 2500 then
    return tags_cache.tags
  end
  local counts, display = {}, {}
  for _, n in ipairs(M.list()) do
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
  tags_cache = { t = now, version = M.version, tags = out }
  return out
end

-- ---------------------------------------------------------------------------
-- Creating / updating notes
-- ---------------------------------------------------------------------------

function M.unique_path(dir, stem)
  stem = stem ~= "" and stem or "untitled"
  local base = stem
  local p = vim.fs.joinpath(dir, base .. ".md")
  local n = 2
  while uv.fs_stat(p) do
    base = stem .. "-" .. n
    p = vim.fs.joinpath(dir, base .. ".md")
    n = n + 1
  end
  return p
end

local function safe_notebook(nb)
  if not nb or nb == "" then
    return ""
  end
  if nb:sub(1, 1) == "~" or nb:sub(1, 1) == "/" then
    return ""
  end
  local out = {}
  for _, p in ipairs(vim.split(nb, "/", { plain = true, trimempty = true })) do
    if p ~= "." and p ~= ".." and p ~= ".git" and p ~= "trash" and p ~= "" then
      out[#out + 1] = p
    end
  end
  return table.concat(out, "/")
end

---Create a new note. opts: title, body, tags, notebook, pinned, source_file,
---source_line, filename, created, updated. Returns the read note.
function M.create(opts)
  opts = opts or {}
  local title = M.trim(opts.title or "untitled")
  if title == "" then
    title = "untitled"
  end
  local nb = safe_notebook(opts.notebook)
  local dir = nb ~= "" and vim.fs.joinpath(M.dir(), nb) or M.dir()
  vim.fn.mkdir(dir, "p")
  local path
  if opts.filename then
    local name = vim.fs.basename(opts.filename):gsub("%.md$", "")
    path = M.unique_path(dir, name)
  else
    path = M.unique_path(dir, M.slugify(title))
  end
  local now = M.now()
  local meta = {
    title = title,
    tags = M.normalize_tags(opts.tags),
    created = opts.created or now,
    updated = opts.updated or now,
    pinned = opts.pinned == true,
    source_file = opts.source_file,
    source_line = opts.source_line,
    extra = {},
  }
  local body = opts.body
  if body == nil then
    body = "\n# " .. title .. "\n\n"
  end
  if body ~= "" and body:sub(1, 1) ~= "\n" then
    body = "\n" .. body
  end
  local ok, err = M.write(path, meta, body)
  if not ok then
    return nil, err
  end
  state.touch(path)
  return M.read(path)
end

---Update a note's metadata and/or body. opts: title, tags, pinned, body,
---source_file, source_line, touch. Returns ok, err
function M.save_note(path, opts)
  opts = opts or {}
  local note = M.read(path)
  if not note then
    return nil, "note not found"
  end
  local meta = vim.deepcopy(note.meta)
  if opts.title ~= nil then
    meta.title = opts.title
  end
  if opts.tags ~= nil then
    meta.tags = M.normalize_tags(opts.tags)
  end
  if opts.pinned ~= nil then
    meta.pinned = opts.pinned
  end
  if opts.source_file ~= nil then
    meta.source_file = opts.source_file ~= "" and opts.source_file or nil
  end
  if opts.source_line ~= nil then
    meta.source_line = opts.source_line
  end
  if opts.touch then
    meta.updated = M.now()
  end
  local body = opts.body ~= nil and opts.body or note.body
  return M.write(path, meta, body)
end

function M.toggle_pin(path)
  local note = M.read(path)
  if not note then
    return nil
  end
  local pinned = not note.pinned
  local meta = vim.deepcopy(note.meta)
  meta.pinned = pinned
  meta.updated = M.now()
  local ok, err = M.write(path, meta, note.body)
  if not ok then
    return nil, err
  end
  return pinned
end

---Append text to a note, touching its updated stamp.
function M.append_text(path, text, opts)
  opts = opts or {}
  local note = M.read(path)
  if not note then
    return nil, "note not found"
  end
  local body = note.body
  if body ~= "" and body:sub(-1) ~= "\n" then
    body = body .. "\n"
  end
  if not opts.raw then
    body = body .. "\n"
  end
  body = body .. text:gsub("\n+$", "") .. "\n"
  local meta = vim.deepcopy(note.meta)
  meta.updated = M.now()
  local ok, err = M.write(path, meta, body)
  if not ok then
    return nil, err
  end
  return true
end

-- ---------------------------------------------------------------------------
-- Inbox / daily / trash / rename
-- ---------------------------------------------------------------------------

function M.inbox_path()
  return vim.fs.joinpath(M.dir(), "inbox.md")
end

function M.ensure_inbox()
  local p = M.inbox_path()
  if uv.fs_stat(p) then
    return p
  end
  local note = M.create({
    title = "Inbox",
    tags = { "inbox" },
    filename = "inbox",
    body = "\n# Inbox\n\nQuick captures from code land here.\n",
  })
  if note then
    return note.path
  end
  return p
end

function M.append_inbox(text)
  local p = M.ensure_inbox()
  local ok, err = M.append_text(p, text)
  if not ok then
    return nil, err
  end
  return p
end

function M.daily_path(date)
  date = date or os.date("%Y-%m-%d")
  return vim.fs.joinpath(M.dir(), "daily", date .. ".md")
end

---Open/create today's daily note (or `date`), with a small template.
function M.ensure_daily(date)
  date = date or os.date("%Y-%m-%d")
  local p = M.daily_path(date)
  if uv.fs_stat(p) then
    return p
  end
  local body = "\n# " .. date .. "\n\n## Notes\n\n\n## Tasks\n- [ ] \n"
  local note = M.create({
    title = date,
    tags = { "daily" },
    notebook = "daily",
    filename = date,
    body = body,
    created = date .. "T00:00:00",
  })
  if note then
    return note.path
  end
  return p
end

function M.is_inbox(path)
  return vim.fs.basename(path) == "inbox.md" and M.rel_dir(path) == ""
end

function M.is_daily(path)
  return M.rel_dir(path):match("^daily$") ~= nil or M.rel(path):match("^daily/") ~= nil
end

---Move a note to trash/ (keeping a timestamped name on collision).
function M.trash(path)
  path = M.normalize(path)
  local root = M.dir()
  if not vim.startswith(path, root .. "/") then
    return nil, "note is outside the notes folder"
  end
  local trashdir = vim.fs.joinpath(root, "trash")
  vim.fn.mkdir(trashdir, "p")
  local base = vim.fs.basename(path)
  local target = vim.fs.joinpath(trashdir, base)
  if uv.fs_stat(target) then
    target = M.unique_path(trashdir, base:gsub("%.md$", "") .. "-" .. os.date("%Y%m%d-%H%M%S"))
  end
  local ok, err = uv.fs_rename(path, target)
  if not ok then
    return nil, err
  end
  state.forget(path)
  M.bump()
  return target
end

---Rename a note: new slug filename, frontmatter title, and wikilinks in
---other notes updated. Returns the new path.
function M.rename(path, new_title)
  path = M.normalize(path)
  new_title = M.trim(new_title or "")
  if new_title == "" then
    return nil, "empty title"
  end
  local note = M.read(path)
  if not note then
    return nil, "note not found"
  end
  local dir = vim.fs.dirname(path)
  local old_stem = vim.fs.basename(path):gsub("%.md$", "")
  local new_stem = M.slugify(new_title)
  local new_path = new_stem == old_stem and path or M.unique_path(dir, new_stem)
  local meta = vim.deepcopy(note.meta)
  meta.title = new_title
  meta.updated = M.now()
  local ok, err = M.write(new_path, meta, note.body)
  if not ok then
    return nil, err
  end
  if new_path ~= path then
    pcall(uv.fs_unlink, path)
  end
  M.bump()
  local old_title = note.title
  if old_title ~= new_title then
    local needles = {
      { "[[" .. old_title .. "]]", "[[" .. new_title .. "]]" },
      { "[[" .. old_title .. "|", "[[" .. new_title .. "|" },
      { "[[" .. old_title .. "#", "[[" .. new_title .. "#" },
    }
    for _, n in ipairs(M.list()) do
      if n.path ~= new_path then
        local body = n.body
        local changed = false
        for _, pair in ipairs(needles) do
          local s, e = body:find(pair[1], 1, true)
          while s do
            body = body:sub(1, s - 1) .. pair[2] .. body:sub(e + 1)
            changed = true
            s, e = body:find(pair[1], s + #pair[2], true)
          end
        end
        if changed then
          local m = vim.deepcopy(n.meta)
          m.updated = M.now()
          M.write(n.path, m, body)
        end
      end
    end
  end
  local r = state.recents()
  for i, p in ipairs(r) do
    if p == path then
      r[i] = new_path
    end
  end
  if state.get().last_note == path then
    state.set("last_note", new_path)
  end
  local pos = state.position(path)
  if pos then
    state.remember_position(new_path, pos)
  end
  state.touch(new_path)
  return new_path
end

-- ---------------------------------------------------------------------------
-- Links and backlinks
-- ---------------------------------------------------------------------------

function M.find_by_title(name, notes)
  name = M.trim(name or "")
  if name == "" then
    return nil
  end
  local key = name:lower()
  local slug = M.slugify(name)
  notes = notes or M.list()
  for _, n in ipairs(notes) do
    if n.title:lower() == key then
      return n
    end
  end
  for _, n in ipairs(notes) do
    local base = vim.fs.basename(n.path):gsub("%.md$", ""):lower()
    if base == key or base == slug or M.slugify(n.title) == slug then
      return n
    end
  end
  return nil
end

---Resolved wikilink notes and unresolved link names for a note.
function M.resolve_links(note, notes)
  notes = notes or M.list()
  local resolved, missing, seen = {}, {}, {}
  for _, name in ipairs(M.wikilinks(note.body)) do
    local target = M.find_by_title(name, notes)
    if target then
      if not seen[target.path] then
        seen[target.path] = true
        resolved[#resolved + 1] = target
      end
    else
      missing[#missing + 1] = name
    end
  end
  return resolved, missing
end

---Notes that link to `note`.
function M.backlinks(note, notes)
  notes = notes or M.list()
  local keys = {
    [note.title:lower()] = true,
    [vim.fs.basename(note.path):gsub("%.md$", ""):lower()] = true,
  }
  local out = {}
  for _, n in ipairs(notes) do
    if n.path ~= note.path then
      for _, link in ipairs(M.wikilinks(n.body)) do
        local lk = link:lower()
        if keys[lk] or M.slugify(link) == vim.fs.basename(note.path):gsub("%.md$", "") then
          out[#out + 1] = n
          break
        end
      end
    end
  end
  return out
end

return M
