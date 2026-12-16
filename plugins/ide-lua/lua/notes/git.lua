-- Git-backed notes: setup/init helpers and the palette sync/pull/status
-- commands. Commit/push only happens from explicit commands, never while
-- editing. Errors show git's own output plus a short hint.
local M = {}

local uv = vim.uv
local state = require("notes.state")

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function combine(out, err)
  out = trim(out)
  err = trim(err)
  if out ~= "" and err ~= "" then
    return out .. "\n" .. err
  end
  return out ~= "" and out or err
end

---Run git. opts.dir => `-C dir` and cwd; opts.cwd overrides cwd only.
---Returns code, stdout, stderr.
local function git(args, opts)
  opts = opts or {}
  local argv = { "git" }
  if opts.dir then
    vim.list_extend(argv, { "-C", opts.dir })
  end
  vim.list_extend(argv, args)
  local cwd = opts.cwd or opts.dir
  local ok, res = pcall(function()
    return vim.system(argv, { cwd = cwd, text = true }):wait()
  end)
  if not ok then
    return 1, "", tostring(res)
  end
  return res.code or 1, res.stdout or "", res.stderr or ""
end

function M.is_repo(dir)
  if not dir or dir == "" then
    return false
  end
  return uv.fs_stat(vim.fs.joinpath(dir, ".git")) ~= nil
end

function M.origin(dir)
  if not M.is_repo(dir) then
    return nil
  end
  local code, out = git({ "remote", "get-url", "origin" }, { dir = dir })
  if code ~= 0 then
    return nil
  end
  local url = trim(out)
  return url ~= "" and url or nil
end

---git init (creating dir if needed). Returns ok, err.
function M.init_at(dir)
  dir = vim.fs.normalize(vim.fn.expand(dir))
  if M.is_repo(dir) then
    return true
  end
  vim.fn.mkdir(dir, "p")
  local code, out, err = git({ "init", "-b", "main" }, { dir = dir })
  if code ~= 0 then
    -- older git without `-b`
    code, out, err = git({ "init" }, { dir = dir })
  end
  if code ~= 0 then
    return false, combine(out, err)
  end
  return true
end

---Add/update origin if a URL is given. Returns ok, err.
function M.set_origin(dir, url)
  if not url or trim(url) == "" then
    return true
  end
  url = trim(url)
  local code, out, err
  if M.origin(dir) then
    code, out, err = git({ "remote", "set-url", "origin", url }, { dir = dir })
  else
    code, out, err = git({ "remote", "add", "origin", url }, { dir = dir })
  end
  if code ~= 0 then
    return false, combine(out, err)
  end
  return true
end

---Clone a remote into `dir` (must not exist or be empty).
function M.clone_into(url, dir)
  url = trim(url or "")
  dir = vim.fs.normalize(vim.fn.expand(dir))
  if url == "" then
    return false, "Remote URL is required to clone"
  end
  local st = uv.fs_stat(dir)
  if st then
    if st.type ~= "directory" then
      return false, "Path exists and is not a directory: " .. dir
    end
    local fs = uv.fs_scandir(dir)
    local first = fs and uv.fs_scandir_next(fs) or nil
    if first then
      return false, "Directory exists and is not empty: " .. dir
    end
  end
  local parent = vim.fs.dirname(dir)
  vim.fn.mkdir(parent, "p")
  local code, out, err = git({ "clone", url, dir }, { cwd = parent })
  if code ~= 0 then
    return false, combine(out, err)
  end
  return true
end

---First notes use: a cloned repo is used as-is; a missing directory becomes
---a local repo; an existing non-repo directory opens the TUI setup popup.
function M.ensure_ready(cb)
  local dir = state.notes_dir()
  if M.is_repo(dir) then
    cb(true)
    return
  end
  local st = uv.fs_stat(dir)
  if not st then
    local ok, err = M.init_at(dir)
    if ok then
      vim.notify(
        "Notes: initialized local git repo at "
          .. state.display(dir)
          .. "\nAdd a remote with Notes: setup, or: git -C "
          .. vim.fn.fnameescape(dir)
          .. " remote add origin <github-url>",
        vim.log.levels.INFO
      )
      cb(true)
    else
      vim.notify("Notes: could not initialize repo at " .. dir .. "\n" .. tostring(err), vim.log.levels.ERROR)
      cb(false)
    end
    return
  end
  if st.type ~= "directory" then
    vim.notify("Notes: " .. dir .. " exists and is not a directory", vim.log.levels.ERROR)
    cb(false)
    return
  end
  -- existing directory that is not a repo: ask where/how to keep notes
  require("notes.setup").open({ on_done = cb })
end

---Explicit setup popup (palette command).
function M.setup(on_done)
  require("notes.setup").open({ on_done = on_done })
end

local function require_repo(dir)
  if not M.is_repo(dir) then
    vim.notify(
      "Notes: " .. state.display(dir) .. " is not a git repo. Run Notes: setup to initialize or clone one.",
      vim.log.levels.ERROR
    )
    return false
  end
  return true
end

local function require_origin(dir)
  local url = M.origin(dir)
  if not url then
    vim.notify(
      "Notes: no 'origin' remote in "
        .. state.display(dir)
        .. ".\nRun Notes: setup, or: git -C "
        .. vim.fn.fnameescape(dir)
        .. " remote add origin <github-url>",
      vim.log.levels.ERROR
    )
    return nil
  end
  return url
end

---Stage everything, commit with a timestamp if there are changes, push to origin.
function M.sync()
  local dir = state.notes_dir()
  if not require_repo(dir) then
    return false
  end
  if not require_origin(dir) then
    return false
  end
  local code, out, err = git({ "add", "-A" }, { dir = dir })
  if code ~= 0 then
    vim.notify("Notes sync: git add failed\n" .. combine(out, err), vim.log.levels.ERROR)
    return false
  end
  local changed = false
  local diff_code = select(1, git({ "diff", "--cached", "--quiet" }, { dir = dir }))
  if diff_code == 1 then
    changed = true
  end
  local has_head = select(1, git({ "rev-parse", "--verify", "HEAD" }, { dir = dir })) == 0
  if changed then
    local msg = "notes: sync " .. os.date("%Y-%m-%d %H:%M:%S")
    local c_code, c_out, c_err = git({ "commit", "-m", msg }, { dir = dir })
    if c_code ~= 0 then
      vim.notify(
        "Notes sync: commit failed\n"
          .. combine(c_out, c_err)
          .. "\nHint: set git user.name and user.email, or commit manually.",
        vim.log.levels.ERROR
      )
      return false
    end
    has_head = true
  end
  if not has_head then
    vim.notify("Notes sync: nothing to sync yet (no commits).", vim.log.levels.INFO)
    return false
  end
  local code_b, branch = git({ "symbolic-ref", "--short", "HEAD" }, { dir = dir })
  branch = code_b == 0 and trim(branch) or ""
  local push_args = { "push", "-u", "origin" }
  if branch ~= "" then
    push_args[#push_args + 1] = branch
  else
    push_args[#push_args + 1] = "HEAD"
  end
  local p_code, p_out, p_err = git(push_args, { dir = dir })
  if p_code ~= 0 then
    vim.notify(
      "Notes sync: push failed\n"
        .. combine(p_out, p_err)
        .. "\nHint: run Notes: pull first (remote may have newer commits).",
      vim.log.levels.ERROR
    )
    return false
  end
  vim.notify(
    "Notes synced to origin" .. (branch ~= "" and (" (" .. branch .. ")") or "") .. (changed and " · committed" or " · up to date"),
    vim.log.levels.INFO
  )
  return true
end

---Pull remote changes with rebase (autostash local edits).
function M.pull()
  local dir = state.notes_dir()
  if not require_repo(dir) then
    return false
  end
  if not require_origin(dir) then
    return false
  end
  local code, out, err = git({ "pull", "--rebase", "--autostash" }, { dir = dir })
  if code ~= 0 then
    vim.notify(
      "Notes pull failed\n" .. combine(out, err) .. "\nHint: resolve conflicts in a terminal, then run Notes: status.",
      vim.log.levels.ERROR
    )
    return false
  end
  local text = combine(out, err)
  if text:match("Already up to date") then
    vim.notify("Notes: already up to date", vim.log.levels.INFO)
  else
    vim.notify("Notes pulled\n" .. text, vim.log.levels.INFO)
  end
  return true
end

---Show branch/status (and remote) in a notification.
function M.status()
  local dir = state.notes_dir()
  if not require_repo(dir) then
    return false
  end
  local code, out, err = git({ "status", "--short", "--branch" }, { dir = dir })
  if code ~= 0 then
    vim.notify("Notes status failed\n" .. combine(out, err), vim.log.levels.ERROR)
    return false
  end
  local remote = M.origin(dir) or "(no origin remote)"
  local head_code, head_out = git({ "log", "-1", "--oneline" }, { dir = dir })
  local last = head_code == 0 and trim(head_out) or "(no commits yet)"
  local body = trim(out)
  if body == "" then
    body = "(clean)"
  end
  vim.notify(
    "Notes status · " .. state.display(dir) .. "\nRemote: " .. remote .. "\nLast commit: " .. last .. "\n" .. body,
    vim.log.levels.INFO
  )
  return true
end

return M
