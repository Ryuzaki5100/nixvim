-- Notes setup form: a retro floating TUI prompt for choosing the notes
-- folder and initializing / cloning its git repo. Used when ~/notes exists
-- but is not a repo, and from the palette ("Notes: setup").
local M = {}

local api = vim.api
local uv = vim.uv
local state = require("notes.state")

local F -- open form: { buf, win, on_done, lines }

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function display_dir(s)
  return state.display(vim.fs.normalize(vim.fn.expand(s)))
end

local function form_lines()
  local dir = state.notes_dir()
  local path = state.display(dir)
  local folder = vim.fs.basename(dir)
  if folder == "" then
    folder = "notes"
  end
  return {
    "  Notes are plain Markdown files in a git repo.",
    "  Sync from the palette: Notes: sync / pull / status.",
    "",
    "  Path:       " .. path,
    "  Folder:     " .. folder,
    "  Remote URL: ",
    "",
    "  [r] init repo at Path (optional origin)",
    "  [n] new folder: Path's parent + Folder, then init",
    "  [c] clone Remote URL into Path (empty/missing only)",
    "  [s] use existing repo at Path",
    "",
    "  j/k move · e / Enter edit field · Esc leaves insert",
    "  q close",
  }
end

local function field(name)
  if not (F and api.nvim_buf_is_valid(F.buf)) then
    return nil
  end
  local prefix = "^%s*" .. vim.pesc(name) .. ":%s*(.-)%s*$"
  for _, line in ipairs(api.nvim_buf_get_lines(F.buf, 0, -1, false)) do
    local v = line:match(prefix)
    if v then
      return v
    end
  end
  return nil
end

local function expand(path)
  path = trim(path)
  if path == "" then
    return nil
  end
  return vim.fs.normalize(vim.fn.expand(path))
end

local function status(msg, level)
  vim.notify("Notes setup: " .. msg, level or vim.log.levels.WARN)
end

local function close(ok)
  if not F then
    return
  end
  local f = F
  F = nil
  pcall(api.nvim_del_augroup_by_name, "NotesSetup")
  if api.nvim_win_is_valid(f.win) then
    api.nvim_win_close(f.win, true)
  end
  if f.on_done then
    vim.schedule(function()
      f.on_done(ok == true)
    end)
  end
end

local function finish(path)
  state.set_dir(path)
  vim.notify("Notes location set to " .. state.display(path), vim.log.levels.INFO)
  close(true)
end

local function apply_init()
  local path = expand(field("Path"))
  if not path then
    status("Path is empty")
    return
  end
  local url = trim(field("Remote URL") or "")
  local git = require("notes.git")
  local ok, err = git.init_at(path)
  if not ok then
    status("git init failed: " .. tostring(err), vim.log.levels.ERROR)
    return
  end
  if url ~= "" then
    local rok, rerr = git.set_origin(path, url)
    if not rok then
      status("could not set origin: " .. tostring(rerr), vim.log.levels.ERROR)
      return
    end
  end
  finish(path)
end

local function apply_new()
  local base_path = expand(field("Path"))
  if not base_path then
    status("Path is empty")
    return
  end
  local folder = trim(field("Folder") or "")
  if folder == "" or folder:find("/", 1, true) then
    status("Folder must be a simple name (no slashes)")
    return
  end
  local target = vim.fs.joinpath(vim.fs.dirname(base_path), folder)
  if uv.fs_stat(target) then
    status("target exists: " .. display_dir(target) .. " — edit Folder to a new name, or press r/s")
    return
  end
  local url = trim(field("Remote URL") or "")
  local git = require("notes.git")
  local ok, err = git.init_at(target)
  if not ok then
    status("could not create repo: " .. tostring(err), vim.log.levels.ERROR)
    return
  end
  if url ~= "" then
    local rok, rerr = git.set_origin(target, url)
    if not rok then
      status("could not set origin: " .. tostring(rerr), vim.log.levels.ERROR)
      return
    end
  end
  finish(target)
end

local function apply_clone()
  local path = expand(field("Path"))
  if not path then
    status("Path is empty")
    return
  end
  local url = trim(field("Remote URL") or "")
  local git = require("notes.git")
  local ok, err = git.clone_into(url, path)
  if not ok then
    status("clone failed: " .. tostring(err), vim.log.levels.ERROR)
    return
  end
  finish(path)
end

local function apply_existing()
  local path = expand(field("Path"))
  if not path then
    status("Path is empty")
    return
  end
  local git = require("notes.git")
  if not git.is_repo(path) then
    status("not a git repo: " .. display_dir(path) .. " — press r to init or c to clone", vim.log.levels.WARN)
    return
  end
  local url = trim(field("Remote URL") or "")
  if url ~= "" then
    local ok, err = git.set_origin(path, url)
    if not ok then
      status("could not set origin: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
  end
  finish(path)
end

local function edit_field()
  if not F or not api.nvim_win_is_valid(F.win) then
    return
  end
  local row = api.nvim_win_get_cursor(F.win)[1]
  local line = api.nvim_buf_get_lines(F.buf, row - 1, row, false)[1] or ""
  if line:match("^%s*Path:") or line:match("^%s*Folder:") or line:match("^%s*Remote%s+URL:") then
    api.nvim_win_set_cursor(F.win, { row, #line })
    vim.cmd("startinsert!")
  else
    vim.notify("Notes setup: put the cursor on a field line first", vim.log.levels.INFO)
  end
end

local function map_keys(buf)
  local function m(keys, fn)
    for _, k in ipairs(type(keys) == "table" and keys or { keys }) do
      vim.keymap.set("n", k, fn, { buffer = buf, nowait = true, silent = true })
    end
  end
  m({ "e", "<CR>" }, edit_field)
  m("r", apply_init)
  m("n", apply_new)
  m("c", apply_clone)
  m("s", apply_existing)
  m({ "q", "<Esc>" }, function()
    close(false)
  end)
  -- click in the form simply positions the cursor (native mouse handles it)
end

function M.open(opts)
  opts = opts or {}
  if F then
    api.nvim_set_current_win(F.win)
    return
  end
  local canvas = require("retro.canvas")
  canvas.palette()
  local lines = form_lines()
  local width, height = 0, #lines
  for _, l in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(l))
  end
  width = math.min(math.max(width + 2, 58), math.max(vim.o.columns - 6, 20))
  local row = math.max(math.floor((vim.o.lines - height) / 2) - 1, 0)
  local col = math.max(math.floor((vim.o.columns - width) / 2), 0)

  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "notes_setup"
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = true

  local win = api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = { { " ░▒▓ NOTES SETUP ▓▒░ ", "RetroBright" } },
    title_pos = "center",
    zindex = 240,
  })
  local wo = vim.wo[win]
  wo.winhighlight = "Normal:RetroBg,NormalFloat:RetroBg,FloatBorder:RetroMid,FloatTitle:RetroBright,EndOfBuffer:RetroBg,CursorLine:RetroMid"
  wo.wrap = false
  wo.number = false
  wo.relativenumber = false
  wo.cursorline = true
  wo.signcolumn = "no"
  wo.foldcolumn = "0"
  wo.list = false
  wo.spell = false
  wo.scrolloff = 0

  F = { buf = buf, win = win, on_done = opts.on_done }
  map_keys(buf)
  api.nvim_win_set_cursor(win, { 4, 0 })

  local group = api.nvim_create_augroup("NotesSetup", { clear = true })
  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      canvas.palette()
      if F and api.nvim_win_is_valid(F.win) then
        pcall(api.nvim_win_set_config, F.win, {
          title = { { " ░▒▓ NOTES SETUP ▓▒░ ", "RetroBright" } },
        })
      end
    end,
  })
  api.nvim_create_autocmd("WinLeave", {
    group = group,
    callback = function()
      if F and api.nvim_get_current_win() == F.win then
        vim.schedule(function()
          if F and api.nvim_get_current_win() ~= F.win then
            close(false)
          end
        end)
      end
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = buf,
    callback = function()
      if F and F.buf == buf then
        F = nil
        pcall(api.nvim_del_augroup_by_name, "NotesSetup")
      end
    end,
  })
end

return M
