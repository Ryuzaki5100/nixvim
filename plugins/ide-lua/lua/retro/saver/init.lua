-- Idle screensaver: after `idle_min` minutes without a key or click, an
-- animated scene (lua/retro/scenes/) plays on the retro canvas. Any key or
-- click dismisses it and is swallowed, so it never acts on the editor; the
-- window, cursor and insert/terminal mode come back as they were.
--
-- Settings live in stdpath("state")/screensaver.json, never in the repo:
--   { enabled = true, idle_min = 5, scene = "random" }
-- NVIM_SCREENSAVER=0 turns it off for a session.
--
--   :Screensaver [name|path]   play now (a path loads a scene file directly)
local canvas = require("retro.canvas")
local scenes = require("retro.saver.scenes")

local M = {}

local api, uv = vim.api, vim.uv
local path = vim.fn.stdpath("state") .. "/screensaver.json"
local DEFAULTS = { enabled = true, idle_min = 5, scene = "random" }
local IDLE_CHOICES = { 1, 2, 5, 10, 15, 30 }

local state
local idle_timer
local running -- finish() of the playing saver
local last_scene

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

local function load()
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end)
  state = vim.tbl_extend("force", DEFAULTS, (ok and type(data) == "table") and data or {})
end

local function save()
  pcall(function()
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.fn.writefile({ vim.json.encode(state) }, path)
  end)
end

local function active()
  return state.enabled and vim.env.NVIM_SCREENSAVER ~= "0" and #api.nvim_list_uis() > 0
end

-- ---------------------------------------------------------------------------
-- Idle timer
-- ---------------------------------------------------------------------------

local function arm()
  if not idle_timer then
    return
  end
  idle_timer:stop()
  if active() and not running then
    idle_timer:start(state.idle_min * 60 * 1000, 0, vim.schedule_wrap(M.on_idle))
  end
end

---Whether now is a safe moment to cover the editor.
local function can_start()
  local mode = api.nvim_get_mode()
  if mode.blocking or not vim.tbl_contains({ "n", "i", "t", "nt" }, mode.mode) then
    return false
  end
  if vim.fn.getcmdwintype() ~= "" or vim.fn.reg_recording() ~= "" then
    return false
  end
  -- floats (Telescope, the picker, glass, lspsaga, …) own their own focus
  if api.nvim_win_get_config(0).relative ~= "" then
    return false
  end
  for _, w in ipairs(api.nvim_list_wins()) do
    local ft = vim.bo[api.nvim_win_get_buf(w)].filetype
    if ft == "retro" or ft == "glass" then
      return false
    end
  end
  return true
end

function M.on_idle()
  if not active() or running then
    return
  end
  if can_start() then
    M.play()
  else
    arm() -- busy: try again after another idle period
  end
end

-- ---------------------------------------------------------------------------
-- Player
-- ---------------------------------------------------------------------------

local function pick(name)
  name = name or state.scene
  if name == "random" or not name then
    local names = scenes.list()
    if #names > 1 and last_scene then
      names = vim.tbl_filter(function(n)
        return n ~= last_scene
      end, names)
    end
    name = names[math.random(#names)]
  end
  return name
end

---Play a scene now. `name` is a bundled scene name or a path to a scene file;
---nil uses the saved choice (or a random one).
function M.play(name)
  if running then
    return
  end
  local sc, err = scenes.load(pick(name))
  if not sc then
    vim.notify("screensaver: " .. err, vim.log.levels.WARN)
    sc = assert(scenes.load("drift"))
  end
  last_scene = sc.name

  -- where to come back to
  local win = api.nvim_get_current_win()
  local mode = api.nvim_get_mode().mode
  local cursor = api.nvim_win_get_cursor(win)
  local eol = mode == "i" and cursor[2] >= #api.nvim_get_current_line()
  if mode == "i" then
    vim.cmd.stopinsert()
  end

  local cv = canvas.open()
  local fps = sc.fps or 15
  local start = uv.hrtime()
  local frame = 0
  local ctx
  local timer = uv.new_timer()
  local key_ns = api.nvim_create_namespace("retro_saver_keys")
  local augroup = api.nvim_create_augroup("RetroSaver", { clear = true })
  local done = false

  local function new_ctx()
    ctx = scenes.ctx(sc, cv)
  end

  local function finish()
    if done then
      return
    end
    done = true
    running = nil
    timer:stop()
    timer:close()
    vim.on_key(nil, key_ns)
    pcall(api.nvim_del_augroup_by_id, augroup)
    cv:close()
    if api.nvim_win_is_valid(win) then
      api.nvim_set_current_win(win)
      pcall(api.nvim_win_set_cursor, win, cursor)
      if mode == "i" then
        vim.cmd(eol and "startinsert!" or "startinsert")
      elseif mode == "t" and vim.bo.buftype == "terminal" then
        vim.cmd.startinsert()
      end
    end
    arm()
  end
  running = finish

  local function tick()
    if done then
      return
    end
    if not cv:valid() then
      return finish()
    end
    frame = frame + 1
    ctx.frame = frame
    local t = (uv.hrtime() - start) / 1e9
    local ok, e = pcall(scenes.draw, sc, cv, t, ctx)
    if not ok then
      vim.notify("screensaver scene " .. sc.name .. ": " .. tostring(e), vim.log.levels.WARN)
      finish()
    end
  end

  -- any key or click dismisses, and is swallowed
  vim.on_key(function()
    vim.schedule(finish)
    return ""
  end, key_ns)
  api.nvim_create_autocmd("ColorScheme", { group = augroup, callback = canvas.palette })
  api.nvim_create_autocmd("VimResized", {
    group = augroup,
    callback = function()
      cv:resize()
      new_ctx()
    end,
  })
  -- barely animate while the terminal isn't focused
  api.nvim_create_autocmd({ "FocusLost", "FocusGained" }, {
    group = augroup,
    callback = function(ev)
      local f = ev.event == "FocusLost" and 2 or fps
      timer:set_repeat(math.floor(1000 / f))
    end,
  })

  new_ctx()
  timer:start(0, math.floor(1000 / fps), vim.schedule_wrap(tick))
end

function M.stop()
  if running then
    running()
  end
end

-- ---------------------------------------------------------------------------
-- Palette helpers
-- ---------------------------------------------------------------------------

function M.set_idle()
  local items = vim.list_extend(vim.deepcopy(IDLE_CHOICES), { "off" })
  vim.ui.select(items, {
    prompt = ("Screensaver idle time (now %s)"):format(state.enabled and (state.idle_min .. " min") or "off"),
    format_item = function(i)
      return i == "off" and "off" or (i .. (i == 1 and " minute" or " minutes"))
    end,
  }, function(choice)
    if not choice then
      return
    end
    if choice == "off" then
      state.enabled = false
    else
      state.enabled, state.idle_min = true, choice
    end
    save()
    arm()
    vim.notify("Screensaver: " .. (state.enabled and ("after " .. state.idle_min .. " min idle") or "off"))
  end)
end

function M.choose_scene()
  local items = vim.list_extend({ "random" }, scenes.list())
  vim.ui.select(items, { prompt = "Screensaver scene (now " .. state.scene .. ")" }, function(choice)
    if not choice then
      return
    end
    state.scene = choice
    save()
    vim.defer_fn(function()
      M.play(choice)
    end, 50) -- let the picker close first
  end)
end

function M.toggle()
  state.enabled = not state.enabled
  save()
  arm()
  vim.notify("Screensaver " .. (state.enabled and ("on (" .. state.idle_min .. " min)") or "off"))
end

function M.preview()
  vim.defer_fn(function()
    M.play()
  end, 50)
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

function M.setup()
  load()
  math.randomseed(uv.hrtime())
  idle_timer = uv.new_timer()
  vim.on_key(function()
    if not running then
      arm()
    end
  end, api.nvim_create_namespace("retro_saver_idle"))
  arm()

  api.nvim_create_user_command("Screensaver", function(o)
    local arg = o.args ~= "" and o.args or nil
    if arg and arg:find("/") then
      arg = vim.fn.fnamemodify(vim.fn.expand(arg), ":p")
    end
    M.play(arg)
  end, {
    nargs = "?",
    complete = function(lead)
      return vim.tbl_filter(function(n)
        return n:find(lead, 1, true) == 1
      end, scenes.list())
    end,
    desc = "Play the idle screensaver now",
  })
end

return M
