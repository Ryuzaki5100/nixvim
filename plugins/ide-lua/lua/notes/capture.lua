-- Quick capture from code and note links/backlinks. All capture actions
-- ensure the notes repo is ready (possibly opening the TUI setup form) before
-- writing anything.
local M = {}

local api = vim.api
local uv = vim.uv
local store = require("notes.store")
local state = require("notes.state")

local function ready(fn)
  require("notes.init").ensure(fn)
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO)
end

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- ---------------------------------------------------------------------------
-- Context helpers
-- ---------------------------------------------------------------------------

local function current_context()
  local buf = api.nvim_get_current_buf()
  local file = api.nvim_buf_get_name(buf)
  file = file ~= "" and vim.fs.normalize(file) or ""
  local row = api.nvim_win_get_cursor(0)[1]
  local root = vim.fs.root(buf, ".git") or vim.fn.getcwd()
  local rel
  if file ~= "" then
    rel = vim.fs.relpath(root, file) or vim.fn.fnamemodify(file, ":~")
  else
    rel = "[No Name]"
  end
  return {
    buf = buf,
    file = file,
    row = row,
    rel = rel,
    ft = vim.bo[buf].filetype,
    line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or "",
  }
end

---Current line (normal mode) or the visual selection lines.
local function capture_range()
  local c = current_context()
  local mode = api.nvim_get_mode().mode
  local l1, l2 = c.row, c.row
  if mode:match("[vV\22]") then
    local v = vim.fn.getpos("v")
    if v[2] and v[2] > 0 then
      l1 = math.min(v[2], c.row)
      l2 = math.max(v[2], c.row)
    end
  end
  local lines = api.nvim_buf_get_lines(c.buf, l1 - 1, l2, false)
  if #lines == 0 then
    lines = { "" }
  end
  c.l1, c.l2 = l1, l2
  return c, lines
end

local function ref_of(c, l1, l2)
  l1 = l1 or c.l1 or c.row
  l2 = l2 or c.l2 or l1
  return c.rel .. ":" .. l1 .. (l2 > l1 and ("-" .. l2) or "")
end

local function snippet_for(c, lines, l1, l2)
  local ref = ref_of(c, l1, l2)
  if #lines == 1 then
    local text = trim(lines[1])
    if text == "" then
      text = "(blank line)"
    end
    return "- " .. text .. "\n  `" .. ref .. "`"
  end
  local lang = (c.ft ~= "" and c.ft ~= "markdown") and c.ft or ""
  local body = table.concat(lines, "\n"):gsub("\n", "\n  ")
  return "- Selection from `" .. ref .. "`\n  ```" .. lang .. "\n  " .. body .. "\n  ```"
end

local function quoted_lines(c, lines, l1, l2)
  local ref = ref_of(c, l1, l2)
  if #lines == 1 then
    local line = trim(lines[1])
    return "> " .. line .. "\n\nSource: `" .. ref .. "`\n"
  end
  local lang = (c.ft ~= "" and c.ft ~= "markdown") and c.ft or ""
  return "```" .. lang .. "\n" .. table.concat(lines, "\n") .. "\n```\n\nSource: `" .. ref .. "`\n"
end

local function lines_text(c, lines)
  if #lines > 1 then
    local lang = (c.ft ~= "" and c.ft ~= "markdown") and c.ft or ""
    return "```" .. lang .. "\n" .. table.concat(lines, "\n") .. "\n```"
  end
  return "> " .. trim(lines[1] or "")
end

local function reload_if_open(path)
  local ok, editor = pcall(require, "notes.editor")
  if ok then
    editor.reload_from_disk(path)
  end
end

-- ---------------------------------------------------------------------------
-- Capture actions
-- ---------------------------------------------------------------------------

---Append the current line / visual selection to the inbox note.
function M.append_inbox()
  ready(function()
    local c, lines = capture_range()
    local snippet = snippet_for(c, lines)
    local path, err = store.append_inbox(snippet)
    if not path then
      notify("Notes: could not append to inbox: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    reload_if_open(path)
    notify("Notes: appended to inbox (" .. ref_of(c) .. ")", vim.log.levels.INFO)
  end)
end

---Start a new note from the visual selection or current line.
function M.new_from_selection()
  ready(function()
    local c, lines = capture_range()
    local base = c.file ~= "" and vim.fs.basename(c.file) or "selection"
    local default = "Note from " .. base
    vim.ui.input({ prompt = "Note title: ", default = default }, function(input)
      if input == nil then
        return
      end
      local title = trim(input)
      if title == "" then
        title = default
      end
      local body = "\n# " .. title .. "\n\n" .. quoted_lines(c, lines)
      local note, err = store.create({
        title = title,
        body = body,
        source_file = c.file ~= "" and c.file or nil,
        source_line = c.l1 or c.row,
      })
      if not note then
        notify("Notes: could not create note: " .. tostring(err), vim.log.levels.ERROR)
        return
      end
      require("notes.editor").open(note.path)
    end)
  end)
end

---Append the current line / selection to the open note or the last note.
function M.append_last()
  ready(function()
    local c, lines = capture_range()
    local editor = require("notes.editor")
    local target = editor.current_path()
    if not target then
      target = editor.last_path()
    end
    if not target then
      notify("Notes: no open or recent note to append to — use inbox or new note", vim.log.levels.WARN)
      return
    end
    if editor.is_active() then
      editor.save()
    end
    local snippet = "\n" .. snippet_for(c, lines)
    local ok, err = store.append_text(target, snippet)
    if not ok then
      notify("Notes: append failed: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    reload_if_open(target)
    local title = store.read(target)
    notify("Notes: appended to " .. (title and title.title or store.display(target)), vim.log.levels.INFO)
  end)
end

---Create a note anchored to the current file:line (jumps back with <leader>nJ).
function M.code_anchor()
  ready(function()
    local c, lines = capture_range()
    if c.file == "" then
      notify("Notes: current buffer is not a file", vim.log.levels.WARN)
      return
    end
    local first = trim(lines[1] or "")
    local default = first ~= "" and first:sub(1, 48) or ("Note on " .. vim.fs.basename(c.file) .. ":" .. c.row)
    vim.ui.input({ prompt = "Anchored note title: ", default = default }, function(input)
      if input == nil then
        return
      end
      local title = trim(input)
      if title == "" then
        title = default
      end
      local body = "\n# " .. title .. "\n\n" .. lines_text(c, lines) .. "\n\nSource: `" .. ref_of(c) .. "`\n"
      local note, err = store.create({
        title = title,
        body = body,
        source_file = c.file,
        source_line = c.l1 or c.row,
      })
      if not note then
        notify("Notes: could not create note: " .. tostring(err), vim.log.levels.ERROR)
        return
      end
      require("notes.editor").open(note.path)
      notify("Notes: anchored to " .. ref_of(c) .. " — <leader>nJ jumps back", vim.log.levels.INFO)
    end)
  end)
end

---Clipboard -> new note.
function M.clipboard()
  ready(function()
    local text = ""
    for _, reg in ipairs({ "+", "*" }) do
      local ok, v = pcall(vim.fn.getreg, reg)
      if ok and type(v) == "string" and trim(v) ~= "" then
        text = v
        break
      end
    end
    if trim(text) == "" then
      notify("Notes: clipboard is empty", vim.log.levels.WARN)
      return
    end
    local first = ""
    for _, line in ipairs(vim.split(text, "\n", { plain = true })) do
      if trim(line) ~= "" then
        first = trim(line)
        break
      end
    end
    local default = first ~= "" and first:sub(1, 48) or "Clipboard note"
    vim.ui.input({ prompt = "Note title: ", default = default }, function(input)
      if input == nil then
        return
      end
      local title = trim(input)
      if title == "" then
        title = default
      end
      local body = "\n# " .. title .. "\n\n" .. text:gsub("\r\n", "\n"):gsub("%s+$", "") .. "\n"
      local note, err = store.create({ title = title, body = body })
      if not note then
        notify("Notes: could not create note: " .. tostring(err), vim.log.levels.ERROR)
        return
      end
      require("notes.editor").open(note.path)
    end)
  end)
end

---Open (or create) today's daily note.
function M.daily()
  ready(function()
    local path = store.ensure_daily()
    local editor = require("notes.editor")
    local had_pos = state.position(path) ~= nil
    editor.open(path)
    if not had_pos and editor.is_active() and editor.current_path() == path then
      local win = editor.window()
      if win and api.nvim_win_is_valid(win) and api.nvim_win_get_cursor(win)[1] <= 1 then
        local lines = api.nvim_buf_get_lines(0, 0, -1, false)
        for i, l in ipairs(lines) do
          if l:match("^## Notes") then
            local target = math.min(i + 2, #lines)
            pcall(api.nvim_win_set_cursor, win, { target, 0 })
            break
          end
        end
      end
    end
  end)
end

-- ---------------------------------------------------------------------------
-- Links, backlinks, source jump, checkboxes
-- ---------------------------------------------------------------------------

---Open a picker restricted to notes that link to the current note.
function M.backlinks()
  ready(function()
    local editor = require("notes.editor")
    local path = editor.current_path()
    local buf = api.nvim_get_current_buf()
    if not path and vim.b[buf].nixvim_note then
      path = vim.fs.normalize(api.nvim_buf_get_name(buf))
      if vim.bo[buf].modified then
        api.nvim_buf_call(buf, function()
          pcall(vim.cmd, "silent! write")
        end)
      end
    end
    if not path then
      notify("Notes: open a note first", vim.log.levels.INFO)
      return
    end
    editor.save()
    local note = store.read(path)
    if not note then
      notify("Notes: cannot read the current note", vim.log.levels.ERROR)
      return
    end
    local backlinks = store.backlinks(note)
    if #backlinks == 0 then
      notify("Notes: no backlinks to " .. note.title, vim.log.levels.INFO)
      return
    end
    local restrict = {}
    for _, n in ipairs(backlinks) do
      restrict[n.path] = true
    end
    require("notes.picker").open({ restrict = restrict, title = "Backlinks · " .. note.title })
  end)
end

---Follow the [[wikilink]] under the cursor (or the first one on the line).
function M.follow_link()
  ready(function()
    local buf = api.nvim_get_current_buf()
    if not vim.b[buf].nixvim_note then
      notify("Notes: put the cursor on a [[wikilink]] inside a note", vim.log.levels.INFO)
      return
    end
    local line = api.nvim_get_current_line()
    local col = api.nvim_win_get_cursor(0)[2]
    local target
    local init = 1
    while true do
      local s, e, name = line:find("%[%[([^%]]+)%]%]", init)
      if not s then
        break
      end
      if col >= s - 1 and col <= e then
        target = name
        break
      end
      init = e + 1
    end
    if not target then
      target = line:match("%[%[([^%]]+)%]%]")
    end
    if not target then
      notify("Notes: no [[wikilink]] on this line", vim.log.levels.INFO)
      return
    end
    target = trim(target:match("^([^|#]+)") or target)
    local note = store.find_by_title(target)
    if not note then
      notify("Notes: no note titled '" .. target .. "'", vim.log.levels.WARN)
      return
    end
    local editor = require("notes.editor")
    if editor.is_active() then
      editor.save()
    end
    editor.open(note.path)
  end)
end

---Jump to the source file:line of a code-anchored note.
function M.jump_source()
  ready(function()
    require("notes.editor").jump_source()
  end)
end

---Toggle the first markdown checkbox on the current line of a note.
function M.toggle_checkbox()
  local buf = api.nvim_get_current_buf()
  if not vim.b[buf].nixvim_note then
    notify("Notes: open a note and put the cursor on a checkbox line", vim.log.levels.INFO)
    return
  end
  local row = api.nvim_win_get_cursor(0)[1]
  local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
  local s, e, mark = line:find("%[([ xX])%]")
  if not s then
    notify("Notes: no - [ ] checkbox on this line", vim.log.levels.INFO)
    return
  end
  local new = mark == " " and "x" or " "
  api.nvim_buf_set_text(buf, row - 1, s, row - 1, s + 1, { new })
end

return M
