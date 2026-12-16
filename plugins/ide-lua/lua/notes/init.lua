-- Notes: public entry points, :Notes commands and setup.
local M = {}

local api = vim.api

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO)
end

---Run `cb` once the notes repo is ready (may open the TUI setup form).
function M.ensure(cb)
  require("notes.git").ensure_ready(cb)
end

---Open the last note in an ordinary buffer; if the current buffer is a note,
---close it (standard :bdelete). If there is no last note, open the picker.
function M.toggle()
  M.ensure(function()
    local editor = require("notes.editor")
    if editor.is_active() then
      editor.close_current()
      return
    end
    local path = editor.last_path()
    if path then
      editor.open(path)
    else
      require("notes.picker").open()
    end
  end)
end

---Open a specific note path as a normal buffer.
function M.open(path, opts)
  if not path or path == "" then
    return
  end
  M.ensure(function()
    require("notes.editor").open(path, opts)
  end)
end

---Create a new note (prompts for a title unless opts.title is provided).
function M.new_note(opts)
  opts = opts or {}
  M.ensure(function()
    local store = require("notes.store")
    local editor = require("notes.editor")
    local function create(input)
      local title = trim(input)
      if title == "" then
        title = opts.title or "Note"
      end
      local note, err = store.create({
        title = title,
        tags = opts.tags,
        notebook = opts.notebook,
        body = opts.body,
        source_file = opts.source_file,
        source_line = opts.source_line,
      })
      if not note then
        notify("Notes: could not create note: " .. tostring(err), vim.log.levels.ERROR)
        return
      end
      editor.open(note.path)
      local win = editor.window()
      if win and api.nvim_win_is_valid(win) then
        local lines = api.nvim_buf_line_count(0)
        pcall(api.nvim_win_set_cursor, win, { lines, 0 })
      end
    end
    if opts.title ~= nil then
      create(opts.title)
    else
      local default = opts.default_title or "Note"
      vim.ui.input({ prompt = "New note title: ", default = default }, function(input)
        if input == nil then
          return
        end
        create(input)
      end)
    end
  end)
end

---Open the retro note picker.
function M.open_picker(opts)
  M.ensure(function()
    local editor = require("notes.editor")
    editor.save_all_notes()
    if editor.is_active() then
      editor.save()
    end
    require("notes.picker").open(opts)
  end)
end

function M.daily()
  require("notes.capture").daily()
end

function M.help()
  require("notes.help").open()
end

function M.setup_repo(cb)
  M.ensure(function(ok)
    if cb then
      cb(ok)
    end
  end)
end

function M.setup_popup()
  require("notes.setup").open({ on_done = function(ok)
    if ok then
      notify("Notes: setup complete", vim.log.levels.INFO)
    end
  end })
end

function M.sync()
  M.ensure(function()
    require("notes.editor").save_all_notes()
    require("notes.git").sync()
  end)
end

function M.pull()
  M.ensure(function()
    require("notes.editor").save_all_notes()
    require("notes.git").pull()
  end)
end

function M.status()
  M.ensure(function()
    require("notes.editor").save_all_notes()
    require("notes.git").status()
  end)
end

function M.toggle_render()
  require("notes.editor").toggle_render()
end

function M.jump_source()
  require("notes.capture").jump_source()
end

function M.backlinks()
  require("notes.capture").backlinks()
end

function M.follow_link()
  require("notes.capture").follow_link()
end

function M.toggle_checkbox()
  require("notes.capture").toggle_checkbox()
end

function M.setup()
  require("notes.editor").setup()
  require("notes.suggest").setup()

  local function cmd(name, fn, opts)
    opts = opts or {}
    opts.desc = opts.desc or ("Notes: " .. name)
    vim.api.nvim_create_user_command(name, fn, opts)
  end

  cmd("Notes", function()
    M.toggle()
  end, { desc = "Open the last note as a buffer (or close the current note)" })
  cmd("NotesNew", function()
    M.new_note()
  end)
  cmd("NotesPicker", function()
    M.open_picker()
  end)
  cmd("NotesDaily", function()
    M.daily()
  end)
  cmd("NotesHelp", function()
    M.help()
  end)
  cmd("NotesSetup", function()
    M.setup_popup()
  end)
  cmd("NotesSync", function()
    M.sync()
  end)
  cmd("NotesPull", function()
    M.pull()
  end)
  cmd("NotesStatus", function()
    M.status()
  end)
  cmd("NotesRestart", function()
    M.setup()
    notify("Notes: modules reloaded", vim.log.levels.INFO)
  end)
end

return M
