-- Notion-style Markdown suggestions for note buffers:
--   * nvim-cmp source "notes": slash menu (/), headings, bullets/checkboxes,
--     quote/callouts, fenced code languages, tables, #tag completion,
--     [[wikilink]] completion and @ quick links.
--   * Notion shorthand rules: /h1 + Space expands to "# ", [] + Space to
--     "- [ ] ", and more; works only at the start of a line outside code.
--   * Insert-mode <CR>: confirms nvim-cmp when visible, continues bullet /
--     numbered / checkbox lists otherwise; native newline fallback.
local M = {}

local api = vim.api
local store = require("notes.store")

local K = { Text = 1, Keyword = 14, Snippet = 15, Reference = 18 }

-- ---------------------------------------------------------------------------
-- Helpers for note buffer state
-- ---------------------------------------------------------------------------

local function in_frontmatter(row, lines)
  if lines[1] ~= "---" then
    return false
  end
  for i = 2, #lines do
    if lines[i]:match("^%-%-%-%s*$") then
      return row <= i
    end
  end
  return false
end

local function in_code_block(row)
  local lines = api.nvim_buf_get_lines(0, 0, row - 1, false)
  local n = 0
  for _, l in ipairs(lines) do
    if l:match("^%s*```") or l:match("^%s*~~~") then
      n = n + 1
    end
  end
  return n % 2 == 1
end

local function current_context(buf)
  local row = api.nvim_win_get_cursor(0)[1]
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  if in_frontmatter(row, lines) then
    return nil
  end
  local col = api.nvim_win_get_cursor(0)[2]
  local line = lines[row] or ""
  return {
    row = row,
    col = col,
    line = line,
    before = line:sub(1, col),
    after = line:sub(col + 1),
  }
end

-- ---------------------------------------------------------------------------
-- Markdown command data
-- ---------------------------------------------------------------------------

local function snippet(body)
  return { text = body, snippet = true }
end

local function plain(body)
  return { text = body, snippet = false }
end

local SLASH = {
  { name = "h1", aliases = { "heading", "heading1" }, label = "/h1 · Heading 1", detail = "Markdown heading", insert = plain("# ") },
  { name = "h2", aliases = { "heading2" }, label = "/h2 · Heading 2", detail = "Markdown heading", insert = plain("## ") },
  { name = "h3", aliases = { "heading3" }, label = "/h3 · Heading 3", detail = "Markdown heading", insert = plain("### ") },
  { name = "h4", aliases = { "heading4" }, label = "/h4 · Heading 4", detail = "Markdown heading", insert = plain("#### ") },
  { name = "h5", aliases = { "heading5" }, label = "/h5 · Heading 5", detail = "Markdown heading", insert = plain("##### ") },
  { name = "h6", aliases = { "heading6" }, label = "/h6 · Heading 6", detail = "Markdown heading", insert = plain("###### ") },
  { name = "todo", aliases = { "task", "checkbox" }, label = "/todo · Todo checkbox", detail = "Checkbox item", insert = plain("- [ ] ") },
  { name = "bullet", aliases = { "list", "ul" }, label = "/bullet · Bullet list", detail = "Bullet item", insert = plain("- ") },
  { name = "num", aliases = { "numbered", "ol" }, label = "/num · Numbered list", detail = "Numbered item", insert = plain("1. ") },
  { name = "quote", aliases = { "blockquote" }, label = "/quote · Quote", detail = "Blockquote", insert = plain("> ") },
  { name = "callout", aliases = {}, label = "/callout · Callout", detail = "Obsidian-style callout", insert = snippet("> [!NOTE]\n> ${0}") },
  { name = "code", aliases = { "fence", "codeblock" }, label = "/code · Code block", detail = "Fenced code block", insert = snippet("```${1:lua}\n${0}\n```") },
  { name = "table", aliases = {}, label = "/table · Table 2×2", detail = "Markdown table", insert = snippet("| ${1:a} | ${2:b} |\n| --- | --- |\n| ${3:c} | ${4:d} |") },
  { name = "divider", aliases = { "hr", "rule" }, label = "/divider · Divider", detail = "Horizontal rule", insert = plain("---") },
  { name = "date", aliases = { "today" }, label = "/date · Today's date", detail = os.date("%Y-%m-%d"), insert = plain(os.date("%Y-%m-%d")) },
  { name = "time", aliases = {}, label = "/time · Current time", detail = os.date("%H:%M"), insert = plain(os.date("%H:%M")) },
  { name = "now", aliases = {}, label = "/now · Date + time", detail = os.date("%Y-%m-%d %H:%M"), insert = plain(os.date("%Y-%m-%d %H:%M")) },
  { name = "link", aliases = { "url" }, label = "/link · Markdown link", detail = "[text](url)", insert = snippet("[${1:text}](${0:url})") },
  { name = "note", aliases = { "wikilink" }, label = "/note · Wikilink to a note", detail = "[[Note Title]]", insert = snippet("[[${0}]]") },
  { name = "tag", aliases = {}, label = "/tag · Tag", detail = "#tag", insert = snippet("#${0:tag}") },
  { name = "bold", aliases = {}, label = "/bold · Bold", detail = "**text**", insert = snippet("**${1:bold}**${0}") },
  { name = "italic", aliases = { "italics" }, label = "/italic · Italic", detail = "*text*", insert = snippet("*${1:italic}*${0}") },
  { name = "strike", aliases = { "strikethrough" }, label = "/strike · Strikethrough", detail = "~~text~~", insert = snippet("~~${1:text}~~${0}") },
  { name = "inline", aliases = { "codeinline" }, label = "/inline · Inline code", detail = "`code`", insert = snippet("`${1:code}`${0}") },
}

local FENCE_LANGS = {
  "lua", "python", "javascript", "typescript", "bash", "sh", "zsh", "fish",
  "go", "rust", "c", "cpp", "java", "kotlin", "nix", "json", "yaml", "toml",
  "markdown", "sql", "html", "css", "lisp", "ocaml", "haskell", "ruby",
}

-- Notion shorthand rules applied when Space is pressed after the token.
-- Values: string or { lines = {...}, cur = { row, col } } (0-based relative).
local SHORT = {
  ["/h1"] = "# ",
  ["/h2"] = "## ",
  ["/h3"] = "### ",
  ["/h4"] = "#### ",
  ["/h5"] = "##### ",
  ["/h6"] = "###### ",
  ["/todo"] = "- [ ] ",
  ["/task"] = "- [ ] ",
  ["/bullet"] = "- ",
  ["/list"] = "- ",
  ["/num"] = "1. ",
  ["/numbered"] = "1. ",
  ["/quote"] = "> ",
  ["/divider"] = "---",
  ["/hr"] = "---",
  ["/date"] = function()
    return os.date("%Y-%m-%d") .. " "
  end,
  ["/time"] = function()
    return os.date("%H:%M") .. " "
  end,
  ["/now"] = function()
    return os.date("%Y-%m-%d %H:%M") .. " "
  end,
  ["/link"] = { lines = { "[]()" }, cur = { row = 0, col = 1 } },
  ["/note"] = { lines = { "[[]]" }, cur = { row = 0, col = 2 } },
  ["/bold"] = { lines = { "****" }, cur = { row = 0, col = 2 } },
  ["/italic"] = { lines = { "**" }, cur = { row = 0, col = 1 } },
  ["/strike"] = { lines = { "~~~~" }, cur = { row = 0, col = 2 } },
  ["/inline"] = { lines = { "``" }, cur = { row = 0, col = 1 } },
  ["/callout"] = { lines = { "> [!NOTE]", "> " }, cur = { row = 1, col = 2 } },
  ["/code"] = { lines = { "```lua", "", "```" }, cur = { row = 1, col = 0 } },
  ["/table"] = {
    lines = { "| a | b |", "| --- | --- |", "|  |  |" },
    cur = { row = 2, col = 2 },
  },
}

-- ---------------------------------------------------------------------------
-- Completion context detection
-- ---------------------------------------------------------------------------

---Detect a completion context from the text before the cursor.
---Returns { kind, raw, query, start0 } where start0 is the 0-based byte column
---of the text to replace, or nil.
local function detect(before)
  -- [[wikilink
  local s, q = before:match("()%[%[([^%]]*)$")
  if s then
    return { kind = "wikilink", raw = before:sub(s), query = q, start0 = s - 1 }
  end
  -- #tag (preceded by start or whitespace), but not heading # / ## at line start
  if not before:match("^%s*#+%s?$") then
    local p = before:find("#[%w_%-/]*$")
    if p then
      local before_hash = p > 1 and before:sub(p - 1, p - 1) or ""
      if p == 1 or before_hash:match("%s") or before_hash:match("[%(%[{]") then
        return { kind = "tag", raw = before:sub(p), query = before:sub(p + 1), start0 = p - 1 }
      end
    end
  end
  -- @ quick link (not emails)
  local at_s, at_q = before:match("()@([%w_%-/]*)$")
  if at_s then
    local prev = at_s > 1 and before:sub(at_s - 1, at_s - 1) or ""
    if at_s == 1 or prev:match("%s") or prev:match("[%(%[{]") then
      return { kind = "at", raw = before:sub(at_s), query = at_q, start0 = at_s - 1 }
    end
  end
  -- heading: only hashes at line start (no trailing space, so the menu closes
  -- once a heading prefix has been inserted)
  local hn = before:match("^%s*(#+)$")
  if hn then
    local indent = before:match("^(%s*)#") or ""
    return { kind = "heading", raw = hn, query = hn, start0 = #indent }
  end
  -- bullet marker alone
  local bm = before:match("^%s*([-*+])$")
  if bm then
    local indent = before:match("^(%s*)[-*+]") or ""
    return { kind = "bullet", raw = bm, query = bm, start0 = #indent }
  end
  -- quote marker alone
  local qm = before:match("^%s*(>+)$")
  if qm then
    local indent = before:match("^(%s*)>") or ""
    return { kind = "quote", raw = qm, query = qm, start0 = #indent }
  end
  -- fenced code block start (one or more backticks + partial language)
  local indent_bt, fence = before:match("^(%s*)(`+[%w_+%-]*)$")
  if fence and #fence >= 1 then
    return { kind = "fence", raw = fence, query = fence, start0 = #indent_bt }
  end
  -- table pipe at line start
  local indent_pipe, pipe = before:match("^(%s*)(|+)$")
  if pipe then
    return { kind = "table", raw = pipe, query = pipe, start0 = #indent_pipe }
  end
  -- slash command at line start or after whitespace
  local prefix, slash = before:match("^(.-)(/[%w%-_]*)$")
  if slash and (prefix == "" or prefix:match("%s$") or prefix:match("^%s+$")) then
    -- avoid URLs and paths (preceded by / or :)
    local prev = prefix:sub(-1)
    if prev ~= "/" and prev ~= ":" and prev ~= "." then
      return { kind = "slash", raw = slash, query = slash:sub(2), start0 = #prefix }
    end
  end
  -- LSP-like command/syntax suggestions while typing ordinary words
  -- ("head" -> headings, "todo" -> checkbox, "bold" -> **bold**, ...).
  local wpos = before:match("()%a[%w_%-]*$")
  if wpos then
    local prev = wpos > 1 and before:sub(wpos - 1, wpos - 1) or ""
    if wpos == 1 or prev:match("[%s%(%[{>]") then
      local word = before:sub(wpos)
      if #word >= 2 then
        return { kind = "word", raw = word, query = word, start0 = wpos - 1 }
      end
    end
  end
  return nil
end

---Build a completion item with an explicit replace range (UTF-8 bytes).
local function make_item(ctx, item)
  local ins = item.insert or {}
  local text = type(ins) == "table" and ins.text or tostring(ins)
  local is_snippet = type(ins) == "table" and ins.snippet or false
  return {
    label = item.label,
    kind = item.kind or K.Snippet,
    detail = item.detail,
    documentation = item.doc,
    filterText = item.filter or item.label,
    insertText = text,
    insertTextFormat = is_snippet and 2 or 1,
    textEdit = {
      newText = text,
      range = {
        start = { line = ctx.row0, character = ctx.start0 },
        ["end"] = { line = ctx.row0, character = ctx.end0 },
      },
    },
  }
end

local function sorted_notes()
  local notes = store.list_cached()
  table.sort(notes, function(a, b)
    if a.pinned ~= b.pinned then
      return a.pinned
    end
    if a.mtime ~= b.mtime then
      return a.mtime > b.mtime
    end
    return a.title:lower() < b.title:lower()
  end)
  return notes
end

local function collect_items(ctx_data)
  local before = ctx_data.before
  local d = detect(before)
  if not d then
    return nil
  end
  local ctx = {
    row0 = ctx_data.row0,
    start0 = d.start0,
    end0 = #before,
    raw = d.raw,
    query = d.query,
  }
  local items = {}
  local function add(label, insert, opts)
    opts = opts or {}
    opts.label = label
    opts.insert = insert
    opts.kind = opts.kind or K.Snippet
    items[#items + 1] = make_item(ctx, opts)
  end

  if d.kind == "slash" then
    local q = d.query:lower()
    for _, c in ipairs(SLASH) do
      local match = q == "" or c.name:find(q, 1, true) == 1
      if not match then
        for _, a in ipairs(c.aliases or {}) do
          if a:find(q, 1, true) == 1 then
            match = true
            break
          end
        end
      end
      if match then
        local alias_text = #(c.aliases or {}) > 0 and (" " .. table.concat(c.aliases, " ")) or ""
        add(c.label, c.insert, {
          kind = c.insert.snippet and K.Snippet or K.Keyword,
          detail = c.detail,
          filter = "/" .. c.name .. alias_text .. " " .. c.label,
          doc = c.detail,
        })
      end
    end
  elseif d.kind == "word" then
    local q = d.query:lower()
    for _, c in ipairs(SLASH) do
      local match = c.name:find(q, 1, true) == 1
      if not match then
        for _, a in ipairs(c.aliases or {}) do
          if a:find(q, 1, true) == 1 then
            match = true
            break
          end
        end
      end
      if match then
        local label = c.label:gsub("^/", "")
        local alias_text = #(c.aliases or {}) > 0 and (" " .. table.concat(c.aliases, " ")) or ""
        add(label, c.insert, {
          kind = c.insert.snippet and K.Snippet or K.Keyword,
          detail = c.detail,
          filter = c.name .. alias_text .. " " .. label,
          doc = c.detail,
        })
      end
    end
  elseif d.kind == "heading" then
    for n = 1, 6 do
      local mark = string.rep("#", n) .. " "
      add((string.rep("#", n) .. " Heading " .. n), plain(mark), {
        kind = K.Keyword,
        detail = "Heading level " .. n,
        filter = string.rep("#", n) .. " heading " .. n,
      })
    end
  elseif d.kind == "bullet" then
    local raw = d.raw
    add("- [ ] Todo checkbox", plain("- [ ] "), { kind = K.Keyword, detail = "Checkbox item", filter = raw .. " - [ ] todo checkbox" })
    add("- Bullet", plain("- "), { kind = K.Keyword, detail = "Bullet item", filter = raw .. " - bullet" })
    add("* Bullet", plain("* "), { kind = K.Keyword, detail = "Bullet item", filter = raw .. " * bullet" })
    add("+ Bullet", plain("+ "), { kind = K.Keyword, detail = "Bullet item", filter = raw .. " + bullet" })
    add("1. Numbered", plain("1. "), { kind = K.Keyword, detail = "Numbered item", filter = raw .. " 1 numbered" })
  elseif d.kind == "quote" then
    local raw = d.raw
    add("> Quote", plain("> "), { kind = K.Keyword, filter = raw .. " > quote" })
    add("> [!NOTE] Callout", snippet("> [!NOTE]\n> ${0}"), { detail = "Note callout", filter = raw .. " > [!note] callout" })
    add("> [!TIP] Callout", snippet("> [!TIP]\n> ${0}"), { detail = "Tip callout", filter = raw .. " > [!tip] callout" })
    add("> [!WARNING] Callout", snippet("> [!WARNING]\n> ${0}"), { detail = "Warning callout", filter = raw .. " > [!warning] callout" })
    add("> [!IMPORTANT] Callout", snippet("> [!IMPORTANT]\n> ${0}"), { detail = "Important callout", filter = raw .. " > [!important] callout" })
  elseif d.kind == "fence" then
    local lang_q = d.raw:gsub("^`+", ""):lower()
    for _, lang in ipairs(FENCE_LANGS) do
      if lang_q == "" or lang:sub(1, #lang_q) == lang_q then
        add("``` " .. lang .. " code block", snippet("```" .. lang .. "\n${0}\n```"), {
          detail = "Fenced code block",
          filter = "```" .. lang .. " code block",
        })
      end
    end
  elseif d.kind == "table" then
    local raw = d.raw
    add("Table 2×2", snippet("| ${1:a} | ${2:b} |\n| --- | --- |\n| ${3:c} | ${4:d} |"), {
      detail = "2 columns",
      filter = raw .. " table 2x2",
    })
    add("Table 3×3", snippet("| ${1:a} | ${2:b} | ${3:c} |\n| --- | --- | --- |\n| ${4:} | ${5:} | ${6:} |"), {
      detail = "3 columns",
      filter = raw .. " table 3x3",
    })
  elseif d.kind == "tag" then
    local q = d.query:lower()
    for _, tc in ipairs(store.tag_counts()) do
      if q == "" or tc.key:find(q, 1, true) == 1 then
        add("#" .. tc.tag, plain("#" .. tc.tag), {
          kind = K.Keyword,
          detail = tc.count .. (tc.count == 1 and " note" or " notes"),
          filter = "#" .. tc.tag,
          doc = "Tag used by " .. tc.count .. " notes",
        })
      end
    end
  elseif d.kind == "wikilink" or d.kind == "at" then
    local q = d.query:lower()
    local cur = vim.fs.normalize(api.nvim_buf_get_name(0))
    local at_mode = d.kind == "at"
    for _, n in ipairs(sorted_notes()) do
      if n.path ~= cur then
        local title = n.title
        local match = q == "" or title:lower():find(q, 1, true) ~= nil or q:sub(1, 1) == "" -- contains
        if match then
          local insert = "[[" .. title .. "]]"
          add(insert, plain(insert), {
            kind = K.Reference,
            detail = (n.dir ~= "" and n.dir or "notes") .. (n.pinned and " · pinned" or ""),
            filter = at_mode and ("@" .. title) or ("[[" .. title),
            doc = n.dir ~= "" and ("Notebook: " .. n.dir) or "Notes root",
          })
        end
      end
    end
  end
  return items
end

-- ---------------------------------------------------------------------------
-- nvim-cmp source
-- ---------------------------------------------------------------------------

local source = {}

source.get_trigger_characters = function()
  return { "/", "#", "[", "@", "-", "*", "+", ">", "`", "|", " " }
end

source.get_position_encoding_kind = function()
  return "utf-8"
end

source.complete = function(self, params, callback)
  local ok, err = pcall(function()
    local buf = params.context.bufnr
    if not (buf and vim.b[buf].nixvim_note) then
      callback({ items = {}, isIncomplete = false })
      return
    end
    local before = params.context.cursor_before_line or ""
    local row0 = params.context.cursor.line
    local row = row0 + 1
    -- no Markdown suggestions inside YAML frontmatter or fenced code blocks
    local first = api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    if first == "---" then
      local all = api.nvim_buf_get_lines(buf, 0, -1, false)
      if in_frontmatter(row, all) then
        callback({ items = {}, isIncomplete = true })
        return
      end
    end
    local prev = api.nvim_buf_get_lines(buf, 0, row - 1, false)
    local fences = 0
    for _, l in ipairs(prev) do
      if l:match("^%s*```") or l:match("^%s*~~~") then
        fences = fences + 1
      end
    end
    if fences % 2 == 1 then
      callback({ items = {}, isIncomplete = true })
      return
    end
    local items = collect_items({
      before = before,
      row0 = row0,
    })
    callback({ items = items or {}, isIncomplete = true })
  end)
  if not ok then
    vim.schedule(function()
      vim.notify("notes completion: " .. tostring(err), vim.log.levels.WARN)
    end)
    callback({ items = {}, isIncomplete = false })
  end
end

local function register_source()
  if M._registered then
    return
  end
  local ok, cmp = pcall(require, "cmp")
  if not ok then
    return
  end
  M._registered = true
  cmp.register_source("notes", source)
end

-- ---------------------------------------------------------------------------
-- Shorthand expansion + list continuation
-- ---------------------------------------------------------------------------

local function replace_before(buf, row, start_col0, end_col0, lines, cur_rel_row, cur_rel_col)
  local ok = pcall(api.nvim_buf_set_text, buf, row - 1, start_col0, row - 1, end_col0, lines)
  if not ok then
    return false
  end
  local new_row = row + (cur_rel_row or 0)
  local new_col = ((cur_rel_row or 0) == 0 and start_col0 or 0) + (cur_rel_col or 0)
  pcall(api.nvim_win_set_cursor, 0, { new_row, new_col })
  return true
end

local function apply_template(buf, row, start_col0, end_col0, indent, tpl)
  if type(tpl) == "function" then
    tpl = tpl()
  end
  if type(tpl) == "string" then
    return replace_before(buf, row, start_col0, end_col0, { tpl }, 0, #tpl)
  end
  if type(tpl) == "table" and tpl.lines then
    local lines = vim.deepcopy(tpl.lines)
    local cur = tpl.cur or { row = #lines - 1, col = #(lines[#lines] or "") }
    if indent ~= "" and #lines > 1 then
      for i = 2, #lines do
        lines[i] = indent .. lines[i]
      end
      if cur.row > 0 then
        cur.col = cur.col + #indent
      end
    end
    return replace_before(buf, row, start_col0, end_col0, lines, cur.row, cur.col)
  end
  return false
end

---Try to expand a Notion shorthand before the cursor when Space is pressed.
---Returns true when handled (the space is part of the replacement).
local function expand_shorthand()
  local buf = api.nvim_get_current_buf()
  if not vim.b[buf].nixvim_note then
    return false
  end
  local ctx = current_context(buf)
  if not ctx then
    return false
  end
  if in_code_block(ctx.row) then
    return false
  end
  local before = ctx.before
  -- raw checkbox shorthand: [] or [x]
  local indent, box = before:match("^(%s*)(%[[ xX]?%])$")
  if box then
    local checked = box:sub(2, 2):lower() == "x"
    local repl = checked and "- [x] " or "- [ ] "
    return replace_before(buf, ctx.row, #indent, #before, { repl }, 0, #repl)
  end
  -- slash shorthand at line start: /h1, /todo, /code, ...
  local ind, token = before:match("^(%s*)(/[%w%-_]+)$")
  if token then
    local tpl = SHORT[token:lower()]
    if tpl then
      return apply_template(buf, ctx.row, #ind, #before, ind, tpl)
    end
  end
  return false
end

---Continue a markdown list/checkbox on Enter. Returns true when handled.
local function continue_list()
  local buf = api.nvim_get_current_buf()
  if not vim.b[buf].nixvim_note then
    return false
  end
  local ctx = current_context(buf)
  if not ctx then
    return false
  end
  if in_code_block(ctx.row) then
    return false
  end
  -- only at end of line; mid-line Enter stays native
  if ctx.after ~= "" then
    return false
  end
  local before = ctx.before
  local indent, bullet, box, rest = before:match("^(%s*)([-*+]%s+%[([ xX])%]%s+)(.*)$")
  if bullet then
    if rest:match("^%s*$") then
      -- empty checkbox item: drop the marker, then newline
      replace_before(buf, ctx.row, #indent, #before, { "" }, 0, 0)
      api.nvim_feedkeys(api.nvim_replace_termcodes("<CR>", true, false, true), "ni", false)
    else
      local next_marker = indent .. bullet:sub(1, 1) .. " [ ] "
      api.nvim_feedkeys(api.nvim_replace_termcodes("<CR>" .. next_marker, true, false, true), "ni", false)
    end
    return true
  end
  local ind2, bul, body = before:match("^(%s*)([-*+]%s+)(.*)$")
  if bul then
    if body:match("^%s*$") then
      replace_before(buf, ctx.row, #ind2, #before, { "" }, 0, 0)
      api.nvim_feedkeys(api.nvim_replace_termcodes("<CR>", true, false, true), "ni", false)
    else
      local next_marker = ind2 .. bul
      api.nvim_feedkeys(api.nvim_replace_termcodes("<CR>" .. next_marker, true, false, true), "ni", false)
    end
    return true
  end
  local ind3, num, delim, body3 = before:match("^(%s*)(%d+)([.)])%s+(.*)$")
  if num then
    if body3:match("^%s*$") then
      replace_before(buf, ctx.row, #ind3, #before, { "" }, 0, 0)
      api.nvim_feedkeys(api.nvim_replace_termcodes("<CR>", true, false, true), "ni", false)
    else
      local next_marker = ind3 .. tostring(tonumber(num) + 1) .. delim .. " "
      api.nvim_feedkeys(api.nvim_replace_termcodes("<CR>" .. next_marker, true, false, true), "ni", false)
    end
    return true
  end
  return false
end

local function cmp_confirm()
  local ok, cmp = pcall(require, "cmp")
  if ok and cmp.visible and cmp.visible() then
    cmp.confirm({ select = true })
    return true
  end
  return false
end

---Install buffer-local insert mappings for notes.
function M.attach(buf)
  if vim.b[buf].nixvim_notes_keys_attached then
    return
  end
  vim.b[buf].nixvim_notes_keys_attached = true
  vim.keymap.set("i", "<CR>", function()
    if cmp_confirm() then
      return
    end
    if continue_list() then
      return
    end
    api.nvim_feedkeys(api.nvim_replace_termcodes("<CR>", true, false, true), "ni", false)
  end, { buffer = buf, silent = true, desc = "Confirm completion / continue markdown list" })

  vim.keymap.set("i", "<Space>", function()
    if expand_shorthand() then
      return
    end
    api.nvim_feedkeys(" ", "ni", false)
  end, { buffer = buf, silent = true, desc = "Markdown shorthand expansion" })
end

function M.setup()
  register_source()
end

-- Exposed for tests / future callers.
M._detect = detect
M._collect = function(before, row0)
  return collect_items({ before = before, row0 = row0 or 1 })
end

return M
