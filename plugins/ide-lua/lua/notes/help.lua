-- Markdown & notes help: a scrollable retro overlay with the markdown
-- syntax cheat sheet, Notion-style suggestion triggers and note keymaps.
local M = {}

local api = vim.api
local canvas = require("retro.canvas")
local card = require("retro.card")

local S -- { cv, scroll }

local function dw(s)
  return vim.fn.strdisplaywidth(s)
end

local ENTRIES = {
  { kind = "head", text = "MARKDOWN SYNTAX" },
  { left = "# Heading 1   …   ###### Heading 6", right = "Headings" },
  { left = "**bold**   *italic*   ~~strike~~   `inline code`", right = "Inline styles" },
  { left = "- bullet   1. numbered   - [ ] task   - [x] done", right = "Lists & checkboxes" },
  { left = "> quote    > [!NOTE] callout", right = "Quote / callout" },
  { left = "```lang … ```", right = "Fenced code block" },
  { left = "| a | b | + | --- | --- | row", right = "Table (or /table)" },
  { left = "---", right = "Divider (or /divider)" },
  { left = "[text](https://example.com)   [[Note Title]]", right = "Links & wikilinks" },
  { left = "#tag in frontmatter or inline in the body", right = "Tags (picker filters by tag)" },
  { left = "source_file / source_line in frontmatter", right = "Code-anchored note; <leader>nJ jumps back" },

  { kind = "head", text = "MARKDOWN SUGGESTIONS WHILE TYPING (nvim-cmp)" },
  { left = "type head / h2 / todo / bold / link / code …", right = "LSP-like keyword suggestions appear as you type; Enter inserts" },
  { left = "<C-Space>", right = "Open the suggestion menu manually" },
  { left = "/", right = "Slash menu: type / at line start or after a space" },
  { left = "/h1  /h2  /h3  /todo  /bullet  /num", right = "Headings, task checkbox, lists" },
  { left = "/quote  /callout  /code  /table  /divider", right = "Blocks (snippets with placeholders)" },
  { left = "/date  /time  /now  /link  /note  /tag", right = "Insert date, link, wikilink, tag" },
  { left = "/bold  /italic  /strike  /inline", right = "Inline wrappers" },
  { left = "type /h1 then Space", right = "Shorthand expands automatically" },
  { left = "type [] then Space, or [x] then Space", right = "Turn shorthand into - [ ] / - [x]" },
  { left = "type #   ·   [[   ·   @", right = "Complete tags, [[wikilinks]], quick @ links" },
  { left = "type -  >  ```  |  at line start", right = "Inline block suggestions; fence languages" },
  { left = "Enter on a list item", right = "Continues bullets, numbered lists, - [ ] tasks" },

  { kind = "head", text = "NOTES ARE NORMAL NEOVIM BUFFERS" },
  { left = "<leader>nt", right = "Open the last note as a buffer, or close the current note buffer" },
  { left = "<leader>nn  nl  nd", right = "New note / retro picker / today's daily note" },
  { left = "<leader>nh  nm", right = "This markdown help / toggle rendered markdown" },
  { left = "<C-s>", right = "Save now (also autosaves when leaving the buffer)" },
  { left = "native q, ?, gg, splits, tabs, buffers …", right = "Left untouched; use normal Vim windows/tabs with notes" },

  { kind = "head", text = "CAPTURE, LINKS & SOURCE" },
  { left = "<leader>ni", right = "Append current line / visual selection to inbox" },
  { left = "<leader>nv", right = "New note from visual selection / current line" },
  { left = "<leader>nA", right = "Append line / selection to last/open note" },
  { left = "<leader>nk", right = "Code-anchored note at current file:line" },
  { left = "<leader>ny", right = "Clipboard → new note" },
  { left = "<leader>nJ  nB  nL", right = "Jump to source / backlinks picker / follow wikilink" },

  { kind = "head", text = "NOTE PICKER · RETRO CARD CATALOGUE" },
  { left = "h l ← → j k", right = "Move between notes (card springs + decodes)" },
  { left = "<CR>", right = "Open the selected note" },
  { left = "/", right = "Search titles, tags and full note text" },
  { left = "n  d d  r  p", right = "New / trash to trash/ (double d) / rename / pin" },
  { left = "[  ]   t   T   v", right = "Cycle scope, cycle tag, clear tag, preview toggle" },
  { left = "?  /  q  Esc", right = "Picker help / close" },

  { kind = "head", text = "AI INTEGRATION · CLAUDE CODE + OPENCODE" },
  { left = "<leader>nc", right = "Claude: mention the current/last note (opens/focuses Claude)" },
  { left = "<leader>nC", right = "Claude: ask a question about the note (mention + prompt)" },
  { left = "Palette: Notes: Claude: new session on note", right = "fresh Claude Code scoped to the note" },
  { left = "<leader>no", right = "OpenCode: append the note reference to the prompt (no submit)" },
  { left = "<leader>nO", right = "OpenCode: ask about the note (input prefilled with its reference)" },
  { left = "<leader>nP", right = "OpenCode: note prompts menu (summarize/explain/review/actions/links/tags)" },
  { left = "Picker C / O", right = "send the selected note to Claude / OpenCode" },
  { left = "Notes: quick capture: clipboard to new note", right = "paste an AI answer into a new note (<leader>ny)" },

  { kind = "head", text = "GIT & APP" },
  { left = "Notes: sync / pull / status / setup", right = "Palette → Notes: commit+push, rebase pull, status, TUI setup" },
  { left = "<leader>Q", right = "Quit NixVIM as a whole (prompts for unsaved buffers)" },
}

local function close()
  if not S then
    return
  end
  local s = S
  S = nil
  pcall(api.nvim_del_augroup_by_name, "NotesHelp")
  if s.cv then
    s.cv:close()
  end
end

local function draw()
  if not S or not S.cv:valid() then
    return
  end
  S.cv:clear()
  local cv = S.cv
  local W, H = cv.w, cv.h
  local g = canvas.grid(W, H)

  local title = "░▒▓ MARKDOWN & NOTES HELP ▓▒░"
  g:text(1, math.max(math.floor((W - dw(title)) / 2), 0), title, "RetroBright")
  local sub = "syntax · Notion-style suggestions · keys"
  g:text(2, math.max(math.floor((W - dw(sub)) / 2), 0), sub, "RetroDim")

  local panel = math.min(W - 6, 102)
  local x = math.max(math.floor((W - panel) / 2), 1)
  local right_w = math.min(46, math.floor(panel * 0.46))
  local left_w = panel - right_w - 5
  local left_x = x + 1
  local right_x = x + left_w + 3

  local top, bottom = 4, math.max(H - 4, 5)
  local rows = bottom - top + 1
  local max_scroll = math.max(#ENTRIES - rows, 0)
  S.scroll = math.max(math.min(S.scroll, max_scroll), 0)

  -- frame
  g:text(top - 1, x, "╭" .. string.rep("─", panel) .. "╮", "RetroMid")
  for r = top, bottom do
    g:text(r, x, "│", "RetroMid")
    g:text(r, x + panel + 1, "│", "RetroMid")
  end
  g:text(bottom + 1, x, "╰" .. string.rep("─", panel) .. "╯", "RetroMid")

  for i = 1, rows do
    local e = ENTRIES[S.scroll + i]
    if not e then
      break
    end
    local row = top + i - 1
    if e.kind == "head" then
      local label = " " .. e.text .. " "
      g:text(row, left_x + 1, label, "RetroBright")
      local used = dw(label)
      local start = left_x + 1 + used
      local stop = x + panel
      if start <= stop then
        g:text(row, start, string.rep("─", math.max(stop - start, 0)), "RetroDim")
      end
    else
      g:text(row, left_x + 1, card.fit(e.left or "", left_w), "RetroMid")
      local rtext = card.fit(e.right or "", right_w)
      g:text(row, right_x, rtext, "RetroDim")
    end
  end

  -- scrollbar
  if max_scroll > 0 then
    local bar_h = math.max(math.floor(rows * rows / #ENTRIES), 1)
    local bar_y = top + math.floor((rows - bar_h) * (S.scroll / max_scroll))
    for r = 0, bar_h - 1 do
      g:text(bar_y + r, x + panel + 2, "▐", "RetroBright")
    end
  end

  local footer = "j/k ↓↑ scroll  ·  d/u half page  ·  g/G top/end  ·  q / Esc close"
  local fg = math.max(math.floor((W - dw(footer)) / 2), 0)
  g:text(math.max(H - 2, 0), fg, footer, "RetroDim")
  local pos = (" %d / %d "):format(math.min(S.scroll + 1, #ENTRIES), #ENTRIES)
  g:text(math.max(H - 2, 0), math.max(W - dw(pos) - 2, 0), pos, "RetroMid")

  cv:render(g:overlays())
end

local function scroll_by(d)
  if not S then
    return
  end
  S.scroll = math.max(S.scroll + d, 0)
  draw()
end

local function map_keys(buf)
  local function m(keys, fn)
    for _, k in ipairs(type(keys) == "table" and keys or { keys }) do
      vim.keymap.set("n", k, fn, { buffer = buf, nowait = true, silent = true })
    end
  end
  local rows = math.max(S.cv.h - 9, 4)
  m({ "j", "<Down>" }, function()
    scroll_by(1)
  end)
  m({ "k", "<Up>" }, function()
    scroll_by(-1)
  end)
  m({ "<C-d>", "d" }, function()
    scroll_by(math.max(math.floor(rows / 2), 1))
  end)
  m({ "<C-u>", "u" }, function()
    scroll_by(-math.max(math.floor(rows / 2), 1))
  end)
  m("g", function()
    S.scroll = 0
    draw()
  end)
  m("G", function()
    S.scroll = #ENTRIES
    draw()
  end)
  m({ "q", "<Esc>" }, close)
  m("<ScrollWheelDown>", function()
    scroll_by(2)
  end)
  m("<ScrollWheelUp>", function()
    scroll_by(-2)
  end)
end

function M.open()
  if S then
    return
  end
  local cv = canvas.open()
  S = { cv = cv, scroll = 0 }
  map_keys(cv.buf)
  local group = api.nvim_create_augroup("NotesHelp", { clear = true })
  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      canvas.palette()
      if S then
        draw()
      end
    end,
  })
  api.nvim_create_autocmd("VimResized", {
    group = group,
    callback = function()
      if S then
        S.cv:resize()
        draw()
      end
    end,
  })
  api.nvim_create_autocmd("WinLeave", {
    group = group,
    callback = function()
      if S and api.nvim_get_current_win() == S.cv.win then
        vim.schedule(function()
          if S and api.nvim_get_current_win() ~= S.cv.win then
            close()
          end
        end)
      end
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = cv.buf,
    callback = function()
      if S and S.cv and S.cv.buf == cv.buf then
        S = nil
        pcall(api.nvim_del_augroup_by_name, "NotesHelp")
      end
    end,
  })
  draw()
end

function M.close()
  close()
end

return M
