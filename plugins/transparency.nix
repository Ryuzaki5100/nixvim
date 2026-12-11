# Transparency mode (Lua in plugins/ide-lua/lua/transparency.lua, panel in
# retro/glass.lua): a see-through editor for any colorscheme, tuned live from
# a retro panel. Settings live in ~/.local/state/nvim/transparency.json (not
# in this repo) and persist until changed.
#
#   <leader>ut  :Glass        panel: on/off, opacity, float blend (mouse ok)
#   <leader>uT  :GlassToggle  on/off
{
  extraConfigLua = ''
    require("transparency").setup()
  '';

  keymaps = [
    {
      mode = "n";
      key = "<leader>ut";
      action.__raw = "function() require('transparency').open() end";
      options.desc = "Transparency panel";
    }
    {
      mode = "n";
      key = "<leader>uT";
      action.__raw = "function() require('transparency').toggle() end";
      options.desc = "Toggle transparency";
    }
  ];
}
