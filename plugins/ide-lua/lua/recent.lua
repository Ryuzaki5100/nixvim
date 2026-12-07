-- Recent locations: an MRU list of files *with the exact cursor position* you
-- left them at, persisted across sessions.
--
--   <Tab>    switcher (Telescope, live preview at the remembered line)
--            Tab / S-Tab cycle, Enter jumps, C-d forgets an entry, type to filter
--   <S-Tab>  jump straight back to the previous location (instant toggle)
--
-- Opening a file any other way also restores the remembered position.
local M = {}

M.opts = { max = 150 }

local path = vim.fn.stdpath("state") .. "/recent_locations.json"
local list -- { { file=, lnum=, col=, time= }, ... } most recent first

local function load()
  if list then
    return list
  end
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end)
  list = (ok and type(data) == "table") and data or {}
  return list
end

local function save()
  pcall(function()
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.fn.writefile({ vim.json.encode(list) }, path)
  end)
end

local function trackable(buf)
  if vim.bo[buf].buftype ~= "" or not vim.bo[buf].buflisted then
    return nil
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" or name:match("^%w+://") or vim.fn.filereadable(name) == 0 then
    return nil
  end
  if vim.tbl_contains({ "gitcommit", "gitrebase", "help" }, vim.bo[buf].filetype) then
    return nil
  end
  return vim.fs.normalize(name)
end

local function index_of(file)
  for i, e in ipairs(load()) do
    if e.file == file then
      return i
    end
  end
end

---Record the cursor of the current window for its buffer. With `front_only`
---the entry is just moved to the front (BufEnter fires before the cursor is
---restored, so its position must not be trusted).
local function remember(move_to_front, front_only)
  local buf = vim.api.nvim_get_current_buf()
  local file = trackable(buf)
  if not file then
    return
  end
  local pos = vim.api.nvim_win_get_cursor(0)
  local i = index_of(file)
  local e = i and list[i] or { file = file }
  if not (front_only and i) then
    e.lnum, e.col = pos[1], pos[2]
  end
  e.time = os.time()
  if i then
    if move_to_front then
      table.remove(list, i)
      table.insert(list, 1, e)
    end
  else
    table.insert(list, move_to_front and 1 or #list + 1, e)
  end
  while #list > M.opts.max do
    table.remove(list)
  end
end

---Entries other than the current file, most recent first, still on disk.
local function others()
  local cur = vim.fs.normalize(vim.api.nvim_buf_get_name(0))
  local out = {}
  for _, e in ipairs(load()) do
    if e.file ~= cur and vim.uv.fs_stat(e.file) then
      table.insert(out, e)
    end
  end
  return out
end

function M.jump(e)
  local buf = vim.fn.bufnr(e.file)
  if buf > 0 and vim.api.nvim_buf_is_loaded(buf) then
    vim.api.nvim_set_current_buf(buf)
  else
    vim.cmd.edit(vim.fn.fnameescape(e.file))
  end
  local last = vim.api.nvim_buf_line_count(0)
  local lnum = math.min(math.max(e.lnum or 1, 1), last)
  local line = vim.api.nvim_buf_get_lines(0, lnum - 1, lnum, false)[1] or ""
  pcall(vim.api.nvim_win_set_cursor, 0, { lnum, math.min(e.col or 0, math.max(#line - 1, 0)) })
  vim.cmd("normal! zvzz")
end

---Instant toggle to the previous location.
function M.previous()
  remember(false)
  local e = others()[1]
  if not e then
    return vim.notify("No previous location", vim.log.levels.INFO)
  end
  M.jump(e)
end

function M.forget(file)
  local i = index_of(file)
  if i then
    table.remove(list, i)
    save()
  end
end

local function ago(t)
  local d = os.time() - (t or 0)
  if d < 60 then
    return "now"
  elseif d < 3600 then
    return math.floor(d / 60) .. "m"
  elseif d < 86400 then
    return math.floor(d / 3600) .. "h"
  end
  return math.floor(d / 86400) .. "d"
end

function M.pick()
  remember(false)
  local entries = others()
  if #entries == 0 then
    return vim.notify("No recent locations yet", vim.log.levels.INFO)
  end

  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local state = require("telescope.actions.state")
  local entry_display = require("telescope.pickers.entry_display")
  local ok_icons, devicons = pcall(require, "nvim-web-devicons")
  local cwd = vim.fn.getcwd()

  local displayer = entry_display.create({
    separator = " ",
    items = {
      { width = 2 },
      { width = 28 },
      { width = 6 },
      { remaining = true },
      { width = 4, right_justify = true },
    },
  })

  local function make_finder()
    return finders.new_table({
      results = others(),
      entry_maker = function(e)
        local name = vim.fs.basename(e.file)
        local dir = vim.fn.fnamemodify(vim.fs.dirname(e.file), ":~:.")
        if vim.startswith(e.file, cwd .. "/") then
          dir = vim.fs.dirname(e.file):sub(#cwd + 2)
          dir = dir == "" and "./" or dir
        end
        local icon, hl = "󰈔", "TelescopeResultsNormal"
        if ok_icons then
          icon, hl = devicons.get_icon(name, vim.fn.fnamemodify(name, ":e"), { default = true })
        end
        return {
          value = e,
          filename = e.file,
          lnum = e.lnum,
          col = (e.col or 0) + 1,
          ordinal = name .. " " .. dir,
          display = function()
            return displayer({
              { icon, hl },
              { name, "TelescopeResultsIdentifier" },
              { ":" .. e.lnum, "TelescopeResultsLineNr" },
              { dir, "TelescopeResultsComment" },
              { ago(e.time), "TelescopeResultsComment" },
            })
          end,
        }
      end,
    })
  end

  pickers
    .new({
      layout_strategy = "horizontal",
      layout_config = { width = 0.86, height = 0.62, preview_width = 0.55, prompt_position = "top" },
      sorting_strategy = "ascending",
    }, {
      prompt_title = "  Recent locations",
      results_title = "Tab ↓  S-Tab ↑  ⏎ jump  C-d forget  Esc/jk normal  q close",
      preview_title = "Preview",
      finder = make_finder(),
      sorter = conf.generic_sorter({}),
      previewer = conf.grep_previewer({}),
      attach_mappings = function(bufnr, map)
        actions.select_default:replace(function()
          local sel = state.get_selected_entry()
          actions.close(bufnr)
          if sel then
            M.jump(sel.value)
          end
        end)
        local to_normal = function()
          vim.cmd.stopinsert()
        end
        map("i", "<Esc>", to_normal)
        map("i", "jk", to_normal)
        map("n", "q", actions.close)
        for _, mode in ipairs({ "i", "n" }) do
          map(mode, "<Tab>", actions.move_selection_next)
          map(mode, "<S-Tab>", actions.move_selection_previous)
          map(mode, "<C-d>", function()
            local sel = state.get_selected_entry()
            if sel then
              M.forget(sel.value.file)
              state.get_current_picker(bufnr):refresh(make_finder(), { reset_prompt = false })
            end
          end)
        end
        return true
      end,
    })
    :find()
end

function M.setup(opts)
  M.opts = vim.tbl_extend("force", M.opts, opts or {})
  load()
  local g = vim.api.nvim_create_augroup("RecentLocations", { clear = true })
  vim.api.nvim_create_autocmd("BufEnter", {
    group = g,
    callback = function()
      remember(true, true)
    end,
  })
  vim.api.nvim_create_autocmd({ "BufLeave", "WinLeave", "FocusLost" }, {
    group = g,
    callback = function()
      remember(false)
    end,
  })
  vim.api.nvim_create_autocmd({ "VimLeavePre", "FocusLost" }, {
    group = g,
    callback = function()
      remember(false)
      save()
    end,
  })
  vim.api.nvim_create_autocmd("BufLeave", {
    group = g,
    callback = save,
  })
  -- Reopening a file any other way lands on the remembered position too.
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = g,
    callback = function(ev)
      local file = trackable(ev.buf)
      local i = file and index_of(file)
      if not i then
        return
      end
      local e = list[i]
      vim.api.nvim_create_autocmd("BufWinEnter", {
        buffer = ev.buf,
        once = true,
        callback = function()
          local cur = vim.api.nvim_win_get_cursor(0)
          if cur[1] == 1 and cur[2] == 0 and e.lnum <= vim.api.nvim_buf_line_count(ev.buf) then
            pcall(vim.api.nvim_win_set_cursor, 0, { e.lnum, e.col or 0 })
            vim.cmd("normal! zvzz")
          end
        end,
      })
    end,
  })
end

return M
