# Recent locations (replaces cybu): every file remembers the exact line/column
# you left it at, across sessions.
#   <Tab>    switcher with live preview (Tab/S-Tab cycle, Enter jump, C-d forget)
#   <S-Tab>  jump straight back to the previous location
{ pkgs, ... }:
{
  # Shared Lua for terminals, the palette and recent locations.
  extraPlugins = [
    (pkgs.vimUtils.buildVimPlugin {
      pname = "ide-lua";
      version = "0.1.0";
      src = ./ide-lua;
      # Modules require telescope/toggleterm lazily (not on the build rtp).
      doCheck = false;
    })
  ];

  extraConfigLua = ''
    require("recent").setup()
  '';

  keymaps = [
    {
      mode = "n";
      key = "<Tab>";
      action.__raw = "function() require('recent').pick() end";
      options.desc = "Recent locations";
    }
    {
      mode = "n";
      key = "<S-Tab>";
      action.__raw = "function() require('recent').previous() end";
      options.desc = "Previous location";
    }
  ];
}
