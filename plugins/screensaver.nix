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
{
  extraConfigLua = ''
    require("retro.saver").setup()
  '';
}
