-- Persistent state for notes. Kept outside the repo, in
-- stdpath("state")/notes.json: notes root override, last note, recents and
-- per-note cursor positions.
local M = {}

local uv = vim.uv
local path = vim.fn.stdpath("state") .. "/notes.json"

local DEFAULTS = {
  dir = nil, -- custom notes root picked in Notes: setup
  last_note = nil,
  recents = {},
  positions = {},
}

local S

local function load()
  if S then
    return S
  end
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end)
  S = vim.tbl_extend("force", vim.deepcopy(DEFAULTS), (ok and type(data) == "table") and data or {})
  if type(S.recents) ~= "table" then
    S.recents = {}
  end
  if type(S.positions) ~= "table" then
    S.positions = {}
  end
  return S
end

function M.get()
  return load()
end

function M.save()
  pcall(function()
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.fn.writefile({ vim.json.encode(load()) }, path)
  end)
end

---Notes root: vim.g.nixvim_notes_dir, then the setup pick, then ~/notes.
function M.notes_dir()
  local g = vim.g.nixvim_notes_dir
  if type(g) == "string" and g ~= "" then
    return vim.fs.normalize(vim.fn.expand(g))
  end
  local s = load()
  if type(s.dir) == "string" and s.dir ~= "" then
    return vim.fs.normalize(vim.fn.expand(s.dir))
  end
  return vim.fs.normalize(vim.fn.expand("~/notes"))
end

function M.set_dir(dir)
  local s = load()
  s.dir = vim.fs.normalize(vim.fn.expand(dir))
  if type(vim.g.nixvim_notes_dir) == "string" and vim.g.nixvim_notes_dir ~= "" then
    vim.g.nixvim_notes_dir = s.dir
  end
  M.save()
end

function M.set(key, value)
  load()[key] = value
  M.save()
end

function M.recents()
  return load().recents
end

function M.touch(file)
  if not file or file == "" then
    return
  end
  file = vim.fs.normalize(file)
  local r = load().recents
  for i = #r, 1, -1 do
    if r[i] == file then
      table.remove(r, i)
    end
  end
  table.insert(r, 1, file)
  while #r > 100 do
    table.remove(r)
  end
  M.save()
end

function M.forget(file)
  if not file then
    return
  end
  file = vim.fs.normalize(file)
  local r = load().recents
  for i = #r, 1, -1 do
    if r[i] == file then
      table.remove(r, i)
      break
    end
  end
  local s = load()
  if s.last_note == file then
    s.last_note = nil
  end
  s.positions[file] = nil
  M.save()
end

function M.position(file)
  if not file then
    return nil
  end
  return load().positions[vim.fs.normalize(file)]
end

function M.remember_position(file, pos)
  if not file or not pos then
    return
  end
  load().positions[vim.fs.normalize(file)] = pos
  M.save()
end

function M.display(path)
  if not path or path == "" then
    return ""
  end
  local home = vim.fn.expand("~")
  if vim.startswith(path, home) then
    return "~" .. path:sub(#home + 1)
  end
  return path
end

return M
