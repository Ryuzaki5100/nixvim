-- Notes ↔ AI assistant integrations (Claude Code + OpenCode).
-- Actions work on the current note buffer, or on the last/remembered note
-- when invoked from elsewhere (e.g. the command palette). Notes are saved
-- before sending so both assistants read up-to-date files from disk.
local M = {}

local uv = vim.uv
local store = require("notes.store")

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO)
end

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function resolve_path(preferred)
  local editor = require("notes.editor")
  local path = preferred or editor.current_path() or editor.last_path()
  if not path or path == "" then
    notify("Notes: no note open or remembered — open a note first", vim.log.levels.WARN)
    return nil
  end
  path = vim.fs.normalize(path)
  if not uv.fs_stat(path) then
    notify("Notes: note not found: " .. store.display(path), vim.log.levels.ERROR)
    return nil
  end
  editor.save_all_notes()
  return path
end

-- ---------------------------------------------------------------------------
-- Claude Code
-- ---------------------------------------------------------------------------

local function claude_mention(path)
  local ok, cc = pcall(require, "claudecode")
  if not ok then
    return false, "claudecode.nvim is not available"
  end
  local success, err = cc.send_at_mention(path, nil, nil, "notes")
  if not success and tostring(err):find("not running", 1, true) then
    pcall(vim.cmd, "ClaudeCodeStart")
    success, err = cc.send_at_mention(path, nil, nil, "notes")
  end
  return success, err
end

local function claude_send_question(question, tries)
  tries = tries or 0
  local ok, cc = pcall(require, "claudecode")
  if not ok then
    return false
  end
  local connected = false
  pcall(function()
    connected = cc.is_claude_connected()
  end)
  if not connected then
    if tries < 24 then
      vim.defer_fn(function()
        claude_send_question(question, tries + 1)
      end, 250)
    else
      notify("Notes: note mentioned in Claude — type your question in the Claude pane", vim.log.levels.INFO)
    end
    return false
  end
  local sent = false
  local ok_ct, ct = pcall(require, "claude_tmux")
  if ok_ct and ct.send_text then
    local ok_s, res = pcall(ct.send_text, question, { submit = true })
    sent = ok_s and res == true
  end
  if not sent then
    local ok_t, terminal = pcall(require, "claudecode.terminal")
    if ok_t and terminal.send_to_terminal then
      local ok_s, res = pcall(terminal.send_to_terminal, question, { submit = true, focus = true })
      sent = ok_s and res == true
    end
  end
  if sent then
    notify("Notes: asked Claude about the note", vim.log.levels.INFO)
  else
    notify("Notes: note mentioned in Claude — type your question in the Claude pane", vim.log.levels.INFO)
  end
  return sent
end

---Send the note reference to Claude Code (opens/focuses Claude).
function M.claude_send(path)
  path = resolve_path(path)
  if not path then
    return false
  end
  local success, err = claude_mention(path)
  if success then
    notify("Notes: sent " .. store.display(path) .. " to Claude", vim.log.levels.INFO)
  else
    notify("Notes: could not send to Claude: " .. tostring(err), vim.log.levels.ERROR)
  end
  return success
end

---Ask Claude a question about the note: mention the note, then submit the
---question to the Claude terminal once it is connected.
function M.claude_ask(path)
  path = resolve_path(path)
  if not path then
    return
  end
  local default = "Explain this note"
  vim.ui.input({ prompt = "Ask Claude about this note: ", default = default }, function(input)
    if input == nil then
      return
    end
    local question = trim(input)
    if question == "" then
      question = default
    end
    local editor = require("notes.editor")
    editor.save_all_notes()
    local success, err = claude_mention(path)
    if not success then
      notify("Notes: could not send to Claude: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    vim.defer_fn(function()
      claude_send_question(question)
    end, 150)
  end)
end

---Start a fresh Claude Code session scoped to the note.
function M.claude_new_session(path)
  path = resolve_path(path)
  if not path then
    return false
  end
  local ok, ct = pcall(require, "claude_tmux")
  if not ok or not ct.fresh then
    notify("Notes: claude_tmux is not available", vim.log.levels.ERROR)
    return false
  end
  local ok_f, err = pcall(ct.fresh, "file", nil, nil, path)
  if not ok_f then
    notify("Notes: could not start Claude session: " .. tostring(err), vim.log.levels.ERROR)
    return false
  end
  notify("Notes: started a new Claude session on " .. store.display(path), vim.log.levels.INFO)
  return true
end

-- ---------------------------------------------------------------------------
-- OpenCode
-- ---------------------------------------------------------------------------

local function opencode_ref(path)
  local ok, fmt = pcall(function()
    return require("opencode").format({ path = path })
  end)
  if ok and type(fmt) == "string" and fmt ~= "" then
    return fmt
  end
  return path
end

local function opencode_module()
  local ok, oc = pcall(require, "opencode")
  if not ok then
    notify("Notes: opencode.nvim is not available", vim.log.levels.ERROR)
    return nil
  end
  return oc
end

---Append the note file reference to the current OpenCode prompt (no submit).
function M.opencode_send(path)
  path = resolve_path(path)
  if not path then
    return false
  end
  local oc = opencode_module()
  if not oc then
    return false
  end
  local ref = opencode_ref(path)
  local ok, err = pcall(oc.prompt, ref .. " ")
  if not ok then
    notify("Notes: could not send to OpenCode: " .. tostring(err), vim.log.levels.ERROR)
    return false
  end
  notify("Notes: added " .. store.display(path) .. " to the OpenCode prompt (not submitted)", vim.log.levels.INFO)
  return true
end

---Ask OpenCode a question about the note (input pre-filled with its reference).
function M.opencode_ask(path)
  path = resolve_path(path)
  if not path then
    return false
  end
  local oc = opencode_module()
  if not oc then
    return false
  end
  local ref = opencode_ref(path)
  local ok, err = pcall(oc.ask, ref .. ": ")
  if not ok then
    notify("Notes: could not ask OpenCode: " .. tostring(err), vim.log.levels.ERROR)
    return false
  end
  return true
end

---OpenCode note prompts menu (summarize / explain / review / action items / links+tags / ask).
function M.opencode_prompts(path)
  path = resolve_path(path)
  if not path then
    return false
  end
  local oc = opencode_module()
  if not oc then
    return false
  end
  local ref = opencode_ref(path)
  local prompts = {
    ["Summarize note"] = "Summarize " .. ref,
    ["Explain note"] = "Explain " .. ref .. " and its context",
    ["Review note"] = "Review " .. ref .. " for correctness and readability",
    ["Extract action items"] = "Extract action items and open questions from " .. ref .. " as a markdown checklist",
    ["Suggest links + tags"] = "Suggest wikilinks and tags for " .. ref .. " based on its content",
    ["Ask about note…"] = ref .. ": ...",
  }
  local ok, err = pcall(oc.select, { prompts = prompts })
  if not ok then
    notify("Notes: could not open OpenCode prompts: " .. tostring(err), vim.log.levels.ERROR)
    return false
  end
  return true
end

return M
