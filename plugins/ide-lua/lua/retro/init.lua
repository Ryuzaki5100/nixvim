-- Retro boot intro + folder picker. setup() wires the startup trigger:
-- a bare `nvim` (no file, no stdin, a real UI) plays the intro, then opens
-- the folder picker in the launch directory.
local M = {}

local stdin = false

function M.should_autoplay()
  return vim.fn.argc() == 0
    and not stdin
    and #vim.api.nvim_list_uis() > 0
    and vim.env.NVIM_INTRO ~= "0"
    and vim.g.nixvim_intro ~= false
end

---Intro, then the folder picker.
function M.boot()
  require("retro.splash").play({
    on_done = function()
      require("retro.folders").open()
    end,
  })
end

function M.setup()
  local group = vim.api.nvim_create_augroup("RetroBoot", { clear = true })
  vim.api.nvim_create_autocmd("StdinReadPre", {
    group = group,
    callback = function()
      stdin = true
    end,
  })
  vim.api.nvim_create_autocmd("VimEnter", {
    group = group,
    once = true,
    callback = function()
      if M.should_autoplay() then
        -- after other VimEnter work (theme resolution, plugins) settles
        vim.defer_fn(M.boot, 10)
      end
    end,
  })

  require("retro.folders").follow_cwd()

  vim.api.nvim_create_user_command("Splash", function()
    require("retro.splash").play()
  end, { desc = "Replay the NIXVIM intro" })
  vim.api.nvim_create_user_command("Folders", function(o)
    require("retro.folders").open({ location = o.args ~= "" and vim.fn.expand(o.args) or nil })
  end, { nargs = "?", complete = "dir", desc = "Folder picker" })
end

---Palette helper: flip the startup intro for this session.
function M.toggle_autoplay()
  vim.g.nixvim_intro = vim.g.nixvim_intro == false
  vim.notify("Startup intro " .. (vim.g.nixvim_intro and "on" or "off") .. " (this session; NVIM_INTRO=0 disables it)")
end

return M
