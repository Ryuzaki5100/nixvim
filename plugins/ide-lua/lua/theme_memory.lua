-- Colorscheme memory: whatever scheme you pick (:colorscheme, the palette,
-- the folder picker's `t`, Telescope) is saved the moment it applies and comes
-- back on the next start. Running instances follow the choice too.
--
-- State lives in stdpath("state")/colorscheme.json, never in the repo.
-- reset() forgets it and returns to the build-time / Ghostty default.
local M = {}

local uv = vim.uv
local path = vim.fn.stdpath("state") .. "/colorscheme.json"
local default_theme
local poll

local function read()
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end)
  return (ok and type(data) == "table") and data.name or nil
end

local function mtime()
  local st = uv.fs_stat(path)
  return st and (st.mtime.sec .. ":" .. st.mtime.nsec) or "-"
end

local last_seen

local function write(name)
  if read() == name then
    return
  end
  pcall(function()
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.fn.writefile({ vim.json.encode({ name = name }) }, path)
  end)
  last_seen = mtime()
end

local function installed(name)
  return vim.tbl_contains(vim.fn.getcompletion("", "color"), name)
end

---The saved scheme, or nil when it can't (or shouldn't) be used here.
local function usable(name)
  if not name or not installed(name) then
    return nil
  end
  -- "ghostty" mirrors the terminal; elsewhere it has nothing to mirror.
  if name == "ghostty" and not require("ghostty_theme").in_ghostty() then
    return nil
  end
  return name
end

---Another instance picked a scheme: follow it.
local function follow()
  local name = usable(read())
  if name and name ~= vim.g.colors_name then
    pcall(vim.cmd.colorscheme, name)
  end
end

function M.reset()
  pcall(os.remove, path)
  last_seen = mtime()
  require("ghostty_theme").setup_default(default_theme)
  vim.notify("Colorscheme reset to the default (" .. (vim.g.colors_name or default_theme) .. ")")
end

function M.setup(default)
  default_theme = default
  local name = usable(read())
  if not (name and pcall(vim.cmd.colorscheme, name)) then
    require("ghostty_theme").setup_default(default)
  end
  last_seen = mtime()

  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("ThemeMemory", { clear = true }),
    callback = function(ev)
      if ev.match and ev.match ~= "" then
        write(ev.match)
      end
    end,
  })

  -- Light polling (like ghostty_theme's watcher): an mtime change made by
  -- another instance switches this one too.
  poll = uv.new_timer()
  poll:start(1000, 1000, vim.schedule_wrap(function()
    local m = mtime()
    if m ~= last_seen then
      last_seen = m
      follow()
    end
  end))
end

return M
