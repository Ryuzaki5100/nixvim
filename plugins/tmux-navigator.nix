# One chord moves across Neovim splits *and* tmux panes (e.g. the Claude pane):
# Alt+h/j/k/l, no prefix. The tmux side of the handshake lives in the
# dotfiles tmux module. (Alt+Shift+hjkl stays with Ghostty's own splits.)
{
  plugins.tmux-navigator = {
    enable = true;
    settings = {
      no_mappings = 1;
      disable_when_zoomed = 1;
    };
  };

  keymaps =
    map
      (dir: {
        mode = [ "n" "t" ];
        key = "<M-${dir.key}>";
        action = "<cmd>TmuxNavigate${dir.name}<CR>";
        options = {
          silent = true;
          desc = "Go to ${dir.name} pane";
        };
      })
      [
        { key = "h"; name = "Left"; }
        { key = "j"; name = "Down"; }
        { key = "k"; name = "Up"; }
        { key = "l"; name = "Right"; }
      ];
}
