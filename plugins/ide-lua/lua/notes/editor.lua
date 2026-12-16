-- Notes are ordinary Neovim file buffers: they open in the current window like
-- any other file (use native :split / :vsplit / :tabnew / bufferline / :q).
-- There is no custom float, side, bottom or full-screen note window.
--
-- Buffer-local niceties only: calm Markdown window options, <C-s> save,
-- autosave on buffer leave, list continuation + Notion shorthand + nvim-cmp
-- suggestions (notes/suggest.lua), raw Markdown by default (render-markdown
-- toggle), and code-anchor helpers.
local M = {}

local api = vim.api
local uv = vim.uv
local state = require("notes.state")
local store = require("notes.store")

local group_name = "NotesEditor"
local buf_group_name = "NotesEditorBufs"

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO)
end

local function is_note_buf(buf)
  return buf and api.nvim_buf_is_valid(buf) and vim.b[buf].nixvim_note == true
end

local function note_path_of(buf)
  buf = buf or api.nvim_get_current_buf()
  if not is_note_buf(buf) then
    return nil
  end
  local name = api.nvim_buf_get_name(buf)
  if name == "" then
    return nil
  end
  return vim.fs.normalize(name)
end

-- ---------------------------------------------------------------------------
-- Render-markdown toggle (raw Markdown by default)
-- ---------------------------------------------------------------------------

local function set_rendered(buf, rendered)
  pcall(function()
    local mgr = require("render-markdown.core.manager")
    if not mgr.attached(buf) then
      pcall(mgr.attach, buf)
    end
    if mgr.attached(buf) then
      mgr.set_buf(buf, rendered)
    end
  end)
  if api.nvim_buf_is_valid(buf) then
    vim.b[buf].nixvim_note_rendered = rendered
  end
end

local function apply_render_state(buf)
  if not api.nvim_buf_is_valid(buf) then
    return
  end
  set_rendered(buf, vim.b[buf].nixvim_note_rendered == true)
end

-- ---------------------------------------------------------------------------
-- Saving / views
-- ---------------------------------------------------------------------------

local function save_buf(buf, silent)
  if not (buf and api.nvim_buf_is_valid(buf)) then
    return
  end
  if vim.bo[buf].buftype ~= "" or not vim.bo[buf].modified then
    return
  end
  if api.nvim_buf_get_name(buf) == "" then
    return
  end
  local ok, err = pcall(api.nvim_buf_call, buf, function()
    vim.cmd("silent! write")
  end)
  if not ok and not silent then
    notify("Notes: save failed: " .. tostring(err), vim.log.levels.ERROR)
  end
end

local function capture_view()
  local view = vim.fn.winsaveview()
  return {
    lnum = view.lnum,
    col = view.col,
    topline = view.topline,
    leftcol = view.leftcol or 0,
  }
end

local function restore_view(pos)
  if not pos then
    return
  end
  pcall(vim.fn.winrestview, {
    lnum = pos.lnum or 1,
    col = pos.col or 0,
    topline = pos.topline or 1,
    leftcol = pos.leftcol or 0,
  })
end

local function calm_window()
  local wo = vim.wo[0]
  wo.wrap = true
  wo.linebreak = true
  wo.number = false
  wo.relativenumber = false
  wo.cursorline = false
end

-- ---------------------------------------------------------------------------
-- Note buffer: options, mappings and autocmds
-- ---------------------------------------------------------------------------

local function attach_buffer(buf)
  if vim.b[buf].nixvim_note_attached then
    return
  end
  vim.b[buf].nixvim_note_attached = true
  vim.b[buf].nixvim_note = true
  vim.bo[buf].buftype = ""
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = true
  vim.bo[buf].textwidth = 0
  if vim.bo[buf].filetype ~= "markdown" then
    vim.bo[buf].filetype = "markdown"
  end

  -- <C-s> saves without leaving insert mode
  local function save_now()
    save_buf(buf)
  end
  vim.keymap.set({ "n", "i" }, "<C-s>", save_now, { buffer = buf, silent = true, desc = "Save note" })

  -- Markdown editing helpers (list continuation, shorthand rules, cmp glue)
  require("notes.suggest").attach(buf)

  local group = api.nvim_create_augroup(buf_group_name, { clear = false })

  -- nvim-autopairs auto-closes "[" (which breaks [[wikilink]] completion and
  -- Notion [] shorthand). Drop only the "[" insert mapping in note buffers.
  local function drop_bracket_autopair()
    pcall(api.nvim_buf_del_keymap, buf, "i", "[")
  end
  vim.schedule(drop_bracket_autopair)
  api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "FileType", "InsertEnter" }, {
    group = group,
    buffer = buf,
    callback = function()
      vim.schedule(drop_bracket_autopair)
    end,
  })

  api.nvim_create_autocmd("BufWritePost", {
    group = group,
    buffer = buf,
    callback = function()
      local name = api.nvim_buf_get_name(buf)
      if name ~= "" then
        state.touch(vim.fs.normalize(name))
      end
    end,
  })
  api.nvim_create_autocmd("BufLeave", {
    group = group,
    buffer = buf,
    callback = function()
      if vim.bo[buf].modified then
        save_buf(buf, true)
      end
      local name = api.nvim_buf_get_name(buf)
      if name ~= "" and api.nvim_get_current_buf() == buf then
        state.remember_position(vim.fs.normalize(name), capture_view())
      end
    end,
  })
  api.nvim_create_autocmd("BufEnter", {
    group = group,
    buffer = buf,
    callback = function()
      local name = api.nvim_buf_get_name(buf)
      if name == "" then
        return
      end
      name = vim.fs.normalize(name)
      if state.get().last_note ~= name then
        state.set("last_note", name)
      end
      if api.nvim_get_current_buf() == buf then
        calm_window()
        apply_render_state(buf)
      end
    end,
  })
end

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

function M.is_active()
  return note_path_of(api.nvim_get_current_buf()) ~= nil
end

function M.window()
  if M.is_active() then
    return api.nvim_get_current_win()
  end
  return nil
end

function M.current_path()
  return note_path_of(api.nvim_get_current_buf())
end

function M.current_buf()
  local buf = api.nvim_get_current_buf()
  if is_note_buf(buf) then
    return buf
  end
  return nil
end

function M.last_path()
  local p = state.get().last_note
  if p and p ~= "" and uv.fs_stat(p) then
    return p
  end
  return nil
end

---Open a note as an ordinary Neovim buffer in the current window.
function M.open(path, _opts)
  path = vim.fs.normalize(path)
  if not uv.fs_stat(path) then
    notify("Notes: cannot open " .. store.display(path), vim.log.levels.ERROR)
    return false
  end
  if M.current_path() == path then
    return true
  end
  local ok, err = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(path))
  if not ok then
    notify("Notes: could not open " .. store.display(path) .. "\n" .. tostring(err), vim.log.levels.ERROR)
    return false
  end
  local buf = api.nvim_get_current_buf()
  attach_buffer(buf)
  calm_window()
  apply_render_state(buf)
  state.set("last_note", path)
  state.touch(path)
  local pos = state.position(path)
  if pos then
    restore_view(pos)
  end
  return true
end

---Close the current note buffer (used by the toggle key).
function M.close_current()
  if not M.is_active() then
    return false
  end
  save_buf(api.nvim_get_current_buf())
  pcall(vim.cmd, "bdelete")
  return true
end

function M.hide()
  return M.close_current()
end

---Save the current note buffer (all modified note buffers via save_all_notes).
function M.save()
  local buf = api.nvim_get_current_buf()
  if is_note_buf(buf) then
    save_buf(buf)
  end
end

function M.save_current()
  M.save()
end

---Save every modified note buffer (open notes, splits, tabs).
function M.save_all_notes()
  for _, b in ipairs(api.nvim_list_bufs()) do
    if is_note_buf(b) and api.nvim_buf_is_loaded(b) and vim.bo[b].modified then
      save_buf(b, true)
    end
  end
end

---Toggle rendered markdown (render-markdown.nvim) for the current note.
function M.toggle_render()
  local buf = api.nvim_get_current_buf()
  if not is_note_buf(buf) then
    notify("Notes: open a note first", vim.log.levels.INFO)
    return
  end
  local rendered = vim.b[buf].nixvim_note_rendered == true
  set_rendered(buf, not rendered)
  notify("Notes: " .. (rendered and "raw markdown" or "rendered markdown"), vim.log.levels.INFO)
end

---Jump to a code-anchored note's source file:line (opens it in the current
---window like any other file; the note stays in the buffer list).
function M.jump_source()
  local buf = api.nvim_get_current_buf()
  if not is_note_buf(buf) then
    notify("Notes: open a note first", vim.log.levels.INFO)
    return false
  end
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local parsed = store.parse_content(table.concat(lines, "\n"), "")
  local src = parsed.meta.source_file
  local lnum = parsed.meta.source_line or 1
  if not src or src == "" then
    notify("Notes: this note is not anchored to a source file", vim.log.levels.INFO)
    return false
  end
  if not uv.fs_stat(src) then
    notify("Notes: source file is missing: " .. src, vim.log.levels.WARN)
    return false
  end
  if vim.bo[buf].modified then
    save_buf(buf)
  end
  pcall(vim.cmd, "edit " .. vim.fn.fnameescape(src))
  local maxl = api.nvim_buf_line_count(0)
  pcall(api.nvim_win_set_cursor, 0, { math.min(math.max(lnum, 1), maxl), 0 })
  vim.cmd("normal! zvzz")
  return true
end

---Reload a note buffer from disk if it is loaded.
function M.reload_from_disk(path)
  path = vim.fs.normalize(path)
  local buf = vim.fn.bufnr(path)
  if buf <= 0 or not api.nvim_buf_is_loaded(buf) then
    return
  end
  if vim.bo[buf].modified then
    save_buf(buf, true)
  end
  local showing = api.nvim_get_current_buf() == buf
  local view = showing and capture_view() or nil
  pcall(api.nvim_buf_call, buf, function()
    vim.cmd("silent! edit!")
  end)
  if showing then
    restore_view(view)
  end
end

---A note was renamed on disk: follow it in any loaded note buffer.
function M.handle_renamed(old_path, new_path)
  old_path, new_path = vim.fs.normalize(old_path), vim.fs.normalize(new_path)
  local buf = vim.fn.bufnr(old_path)
  if buf > 0 and api.nvim_buf_is_valid(buf) then
    if vim.bo[buf].modified and uv.fs_stat(old_path) then
      save_buf(buf, true)
    end
    local showing = api.nvim_get_current_buf() == buf
    local view = showing and capture_view() or nil
    pcall(api.nvim_buf_set_name, buf, new_path)
    vim.bo[buf].modified = false
    pcall(api.nvim_buf_call, buf, function()
      vim.cmd("silent! edit!")
    end)
    if showing then
      restore_view(view)
    end
  end
  if state.get().last_note == old_path then
    state.set("last_note", new_path)
  end
  state.touch(new_path)
end

---A note was moved to trash: wipe its buffer if loaded.
function M.handle_deleted(path)
  path = vim.fs.normalize(path)
  local buf = vim.fn.bufnr(path)
  if buf > 0 and api.nvim_buf_is_valid(buf) then
    pcall(api.nvim_buf_delete, buf, { force = true })
  end
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

function M.setup()
  api.nvim_create_augroup(group_name, { clear = true })
  api.nvim_create_augroup(buf_group_name, { clear = true })
end

return M
