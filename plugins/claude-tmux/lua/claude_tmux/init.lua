-- claude_tmux: run Claude Code in a real tmux pane next to Neovim.
--
-- `M.provider` is a claudecode.nvim custom terminal provider. Inside tmux it
-- puts Claude in a side split (survives `:q`, can be hidden/shown, and is
-- reachable with prefix-free Alt keys); outside tmux it delegates to the
-- snacks float provider. Everything that sends context goes through
-- claudecode's IDE websocket (`send_at_mention`), so Claude receives exact
-- `@file#Lx-y` mentions instead of keystrokes typed into the pane.
local M = {}

M.opts = {
  split_size = "40%", -- width of the Claude split
  claude_cmd = "claude",
}

local function in_tmux()
  return vim.env.TMUX ~= nil and vim.env.TMUX ~= "" and vim.fn.executable("tmux") == 1
end

---Run tmux synchronously; returns trimmed stdout and whether it succeeded.
local function tmux(args)
  local res = vim.system(vim.list_extend({ "tmux" }, args), { text = true }):wait()
  return vim.trim(res.stdout or ""), res.code == 0
end

-- ---------------------------------------------------------------------------
-- Pane state
-- ---------------------------------------------------------------------------

local pane = nil -- tmux pane id ("%12") of the Claude pane owned by this nvim

local function nvim_pane()
  return vim.env.TMUX_PANE
end

local function pane_alive(id)
  if not id then
    return false
  end
  local out, ok = tmux({ "display-message", "-p", "-t", id, "#{pane_id}" })
  return ok and out == id
end

local function window_of(id)
  return (tmux({ "display-message", "-p", "-t", id, "#{window_id}" }))
end

---Visible = the Claude pane sits in the same tmux window as this nvim.
local function pane_visible(id)
  return window_of(id) == window_of(nvim_pane())
end

local function pane_focused(id)
  local out = tmux({ "display-message", "-p", "-t", id, "#{pane_active}" })
  return out == "1" and pane_visible(id)
end

local function hide(id)
  -- Park the pane in a background window; the Claude process keeps running.
  tmux({ "break-pane", "-d", "-s", id, "-n", "claude" })
end

local function show(id, focus)
  local args = { "join-pane", "-h", "-l", M.opts.split_size, "-s", id, "-t", nvim_pane() }
  if not focus then
    table.insert(args, 2, "-d")
  end
  tmux(args)
end

---Split a new pane running `cmd` in `cwd`. Returns the pane id.
local function split(cmd, env, cwd, focus)
  local args = { "split-window", "-h", "-l", M.opts.split_size, "-c", cwd, "-P", "-F", "#{pane_id}" }
  if not focus then
    table.insert(args, "-d")
  end
  for k, v in pairs(env or {}) do
    vim.list_extend(args, { "-e", k .. "=" .. tostring(v) })
  end
  table.insert(args, "-t")
  table.insert(args, nvim_pane())
  table.insert(args, cmd)
  local id, ok = tmux(args)
  if not ok or id == "" then
    vim.notify("claude_tmux: failed to open tmux split", vim.log.levels.ERROR)
    return nil
  end
  -- Tag it so the tmux-side M-c binding can find it.
  tmux({ "set-option", "-p", "-t", id, "@claude", "1" })
  return id
end

-- ---------------------------------------------------------------------------
-- Scope helpers
-- ---------------------------------------------------------------------------

function M.root(buf)
  return vim.fs.root(buf or 0, ".git") or vim.fn.getcwd()
end

local function buf_path()
  local p = vim.api.nvim_buf_get_name(0)
  if p == "" or vim.bo.buftype ~= "" then
    return nil
  end
  return p
end

local function shell_quote(s)
  return "'" .. s:gsub("'", [['\'']]) .. "'"
end

-- ---------------------------------------------------------------------------
-- claudecode.nvim custom provider
-- ---------------------------------------------------------------------------

local function snacks()
  return require("claudecode.terminal.snacks")
end

local provider = {}
M.provider = provider

function provider.setup(cfg)
  if snacks().setup then
    snacks().setup(cfg)
  end
end

function provider.is_available()
  return true
end

function provider.open(cmd, env, cfg, focus)
  if not in_tmux() then
    return snacks().open(cmd, env, cfg, focus)
  end
  focus = focus ~= false
  if pane_alive(pane) then
    if not pane_visible(pane) then
      show(pane, focus)
    elseif focus then
      tmux({ "select-pane", "-t", pane })
    end
    return
  end
  local cwd = (cfg and cfg.cwd) or M.root()
  pane = split(cmd, env, cwd, focus)
end

function provider.close()
  if not in_tmux() then
    return snacks().close()
  end
  if pane_alive(pane) then
    tmux({ "kill-pane", "-t", pane })
  end
  pane = nil
end

function provider.simple_toggle(cmd, env, cfg)
  if not in_tmux() then
    return snacks().simple_toggle(cmd, env, cfg)
  end
  if pane_alive(pane) and pane_visible(pane) then
    hide(pane)
  else
    provider.open(cmd, env, cfg, true)
  end
end

function provider.focus_toggle(cmd, env, cfg)
  if not in_tmux() then
    return snacks().focus_toggle(cmd, env, cfg)
  end
  if pane_alive(pane) and pane_focused(pane) then
    hide(pane)
  else
    provider.open(cmd, env, cfg, true)
  end
end

function provider.toggle(cmd, env, cfg)
  return provider.simple_toggle(cmd, env, cfg)
end

function provider.ensure_visible()
  if not in_tmux() then
    return snacks().ensure_visible and snacks().ensure_visible()
  end
  if pane_alive(pane) and not pane_visible(pane) then
    show(pane, false)
  end
end

function provider.get_active_bufnr()
  if not in_tmux() then
    return snacks().get_active_bufnr()
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- User-facing actions (bound in plugins/claude-code.nix)
-- ---------------------------------------------------------------------------

local function mention(path, s, e)
  -- claudecode expects 0-based line numbers
  require("claudecode").send_at_mention(path, s and s - 1 or nil, e and e - 1 or nil, "claude_tmux")
end

---Toggle Claude: hide when focused, otherwise show/focus/launch.
function M.toggle()
  vim.cmd("ClaudeCodeFocus")
end

function M.send_file()
  local p = buf_path()
  if not p then
    return vim.notify("claude_tmux: buffer has no file", vim.log.levels.WARN)
  end
  mention(p)
end

function M.send_line()
  local p = buf_path()
  if not p then
    return vim.notify("claude_tmux: buffer has no file", vim.log.levels.WARN)
  end
  local l = vim.api.nvim_win_get_cursor(0)[1]
  mention(p, l, l)
end

function M.send_range(s, e)
  local p = buf_path()
  if not p then
    return vim.notify("claude_tmux: buffer has no file", vim.log.levels.WARN)
  end
  if s > e then
    s, e = e, s
  end
  mention(p, s, e)
end

function M.send_dir()
  local p = buf_path()
  mention(p and vim.fs.dirname(p) or vim.fn.getcwd())
end

---Send literal text to the running Claude pane (tmux) or snacks terminal and
---optionally submit it with Enter. Returns true when the text was delivered.
function M.send_text(text, opts)
  if type(text) ~= "string" or text == "" then
    return false
  end
  opts = opts or {}
  local submit = opts.submit ~= false
  if in_tmux() then
    if not pane_alive(pane) then
      return false
    end
    if not pane_visible(pane) then
      show(pane, true)
    else
      tmux({ "select-pane", "-t", pane })
    end
    local _, ok = tmux({ "send-keys", "-t", pane, "-l", "--", text })
    if not ok then
      return false
    end
    if submit then
      tmux({ "send-keys", "-t", pane, "Enter" })
    end
    return true
  end
  local ok_t, terminal = pcall(require, "claudecode.terminal")
  if not ok_t or type(terminal.send_to_terminal) ~= "function" then
    return false
  end
  local ok_s, res = pcall(terminal.send_to_terminal, text, {
    submit = submit,
    focus = opts.focus ~= false,
  })
  return ok_s and res == true
end

---`ga{motion}` operator: sends the motion's line range.
function M.operator(kind)
  if kind == nil then
    vim.o.operatorfunc = "v:lua.require'claude_tmux'.operator"
    return "g@"
  end
  M.send_range(vim.fn.line("'["), vim.fn.line("']"))
end

---Launch a *new* Claude rooted at a narrower scope, with the reference as the
---opening prompt. scope: "file" | "line" | "dir" | "range".
---`path_override` (optional) targets a specific file instead of the current buffer.
function M.fresh(scope, s, e, path_override)
  local p = path_override or buf_path()
  local dir = p and vim.fs.dirname(p) or vim.fn.getcwd()
  local ref
  if scope == "dir" or not p then
    ref = "@./"
  else
    local name = vim.fs.basename(p)
    if scope == "line" then
      local l = vim.api.nvim_win_get_cursor(0)[1]
      ref = ("@%s#L%d"):format(name, l)
    elseif scope == "range" then
      ref = ("@%s#L%d-%d"):format(name, math.min(s, e), math.max(s, e))
    else
      ref = "@" .. name
    end
  end
  local cmd = M.opts.claude_cmd .. " " .. shell_quote(ref .. " ")
  M.spawn(cmd, dir)
end

---`claude --continue` in the project root.
function M.continue()
  M.spawn(M.opts.claude_cmd .. " --continue", M.root())
end

---Start an extra Claude (not the IDE-managed one) in `cwd`. It still binds to
---this nvim through CLAUDE_CODE_SSE_PORT, so diffs/selection work.
function M.spawn(cmd, cwd)
  local env = { ENABLE_IDE_INTEGRATION = "true" }
  local ok, cc = pcall(require, "claudecode")
  if ok and cc.state and cc.state.port then
    env.CLAUDE_CODE_SSE_PORT = tostring(cc.state.port)
  end
  if in_tmux() then
    split(cmd, env, cwd, true)
  else
    local ok_s = pcall(function()
      Snacks.terminal.open(cmd, { cwd = cwd, env = env, win = { position = "float" } })
    end)
    if not ok_s then
      vim.cmd("tabnew | lcd " .. vim.fn.fnameescape(cwd))
      vim.fn.termopen(cmd, { env = env })
      vim.cmd("startinsert")
    end
  end
end

return M
