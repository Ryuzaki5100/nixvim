# Three terminals, three layouts, each its own shell session:
#   <M-x>  floating      <M-b>  bottom split      <M-s>  side split
# Each key works in normal and terminal mode (press it again to hide).
# In a terminal, <Esc><Esc> or `jk` returns to normal mode.
{
  plugins.toggleterm = {
    enable = true;

    settings = {
      direction = "float";

      float_opts = {
        border = "curved";
        height = 30;
        width = 130;
      };

      # Bottom split: 30% of the screen height; side split: 40% of the width.
      size.__raw = ''
        function(term)
          if term.direction == "horizontal" then
            return math.floor(vim.o.lines * 0.3)
          elseif term.direction == "vertical" then
            return math.floor(vim.o.columns * 0.4)
          end
        end
      '';

      persist_size = false;
      shade_terminals = false;

      shell = "nix develop github:Ryuzaki5100/nixvim -c $SHELL";

      # If you ever want the ultra-short local version instead, just comment the line above
      # and uncomment this one:
      # shell = "nix develop -c $SHELL";
    };
  };

  keymaps =
    map
      (t: {
        mode = [ "n" "t" ];
        key = t.key;
        action.__raw = "function() require('ide_terms').toggle('${t.kind}') end";
        options.desc = "Terminal (${t.kind})";
      })
      [
        { key = "<M-x>"; kind = "float"; }
        { key = "<M-b>"; kind = "bottom"; }
        { key = "<M-s>"; kind = "side"; }
      ];
}
