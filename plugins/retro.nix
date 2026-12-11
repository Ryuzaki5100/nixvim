# Retro boot intro + folder picker (Lua in plugins/ide-lua/lua/retro/).
#
# A bare `nvim` plays a ~4 s NIXVIM intro in the style of a vintage
# terminal (boot log, stippled globe, wordmark, dissolve), drawn entirely in
# the active colorscheme, then opens the folder-card picker in the launch
# directory. Any key skips the intro. NVIM_INTRO=0 turns it off.
#
#   :Splash            replay the intro
#   :Folders [dir]     folder picker      <leader>fp
{
  extraConfigLua = ''
    require("retro").setup()
  '';

  keymaps = [
    {
      mode = "n";
      key = "<leader>fp";
      action.__raw = "function() require('retro.folders').open() end";
      options.desc = "Folder picker";
    }
  ];
}
