# Idle screensaver (Lua in plugins/ide-lua/lua/retro/saver/, scenes in
# plugins/ide-lua/lua/retro/scenes/).
#
# After 5 minutes without a key or click, an animated braille scene plays in
# the active colorscheme; any key or click brings the editor back untouched
# (the key is swallowed). The idle time, scene and on/off live in
# ~/.local/state/nvim/screensaver.json and are changed from the palette
# ("Screensaver: …"). NVIM_SCREENSAVER=0 turns it off.
#
#   :Screensaver [name|path]   play now
{ pkgs, ... }:
let
  # The gothic-l scene's capital L, from Cloister Black. The font's licence is
  # unclear (dafont lists it as 100% free; the file says "All rights
  # reserved"), so the repo holds only this recipe: every build downloads the
  # font from dafont and extracts the glyph, and no font data is committed.
  # If dafont changes the zip, the hash fails the build: refresh it with
  #   nix-prefetch-url --name cloister_black.zip 'https://dl.dafont.com/dl/?f=cloister_black'
  cloisterL =
    pkgs.runCommand "gothic-l-cloister-black.lua"
      {
        src = pkgs.fetchurl {
          name = "cloister_black.zip";
          url = "https://dl.dafont.com/dl/?f=cloister_black";
          sha256 = "09dmzycahx3f9xqday0xbigbnzd3g5wzjgy3j0rchn6h7aij96w7";
        };
        nativeBuildInputs = [
          pkgs.unzip
          (pkgs.python3.withPackages (p: [ p.fonttools ]))
        ];
      }
      ''
        unzip -q $src
        python3 ${./screensaver/glyph.py} CloisterBlack.ttf L > $out
      '';
in
{
  extraConfigLua = ''
    vim.g.gothic_l_glyph = "${cloisterL}"
    require("retro.saver").setup()
  '';
}
