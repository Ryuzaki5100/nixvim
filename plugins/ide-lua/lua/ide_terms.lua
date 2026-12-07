-- Three independent toggleterm terminals, each with its own layout and its
-- own shell session:  float (<M-x>), bottom (<M-b>), side (<M-s>).
local M = {}

local terms = {}

local layouts = {
  float = { direction = "float", count = 101 },
  bottom = { direction = "horizontal", count = 102 },
  side = { direction = "vertical", count = 103 },
}

local function get(kind)
  if not terms[kind] then
    local Terminal = require("toggleterm.terminal").Terminal
    local l = layouts[kind]
    terms[kind] = Terminal:new({
      direction = l.direction,
      count = l.count,
      display_name = kind,
      hidden = true, -- not part of toggleterm's numbered toggle set
      close_on_exit = true,
      on_open = function(t)
        vim.cmd("startinsert!")
        -- <Esc><Esc> leaves terminal mode without fighting shells' own Esc use.
        vim.keymap.set("t", "<Esc><Esc>", [[<C-\><C-n>]], { buffer = t.bufnr, desc = "Normal mode" })
      end,
    })
  end
  return terms[kind]
end

function M.toggle(kind)
  get(kind):toggle()
end

---Run a shell command in the bottom terminal (opening it if needed).
function M.run(cmd, kind)
  local t = get(kind or "bottom")
  if not t:is_open() then
    t:open()
  end
  t:send(cmd, false)
end

return M
