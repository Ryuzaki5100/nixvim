# Claude Code inside the IDE (coder/claudecode.nvim).
#
# claudecode.nvim speaks the same WebSocket "IDE" protocol as the VS Code
# extension: Claude sees the live selection / current file, opens native diffs
# here for accept/reject, and receives exact @file#Lx-y mentions.
#
# The terminal is a custom provider (plugins/claude-tmux/): inside tmux Claude
# lives in a real side split that survives :q and can be hidden/shown; outside
# tmux it falls back to a snacks float.
#
# Keys (all prefix-free):
#   <M-c>          toggle Claude (show / focus / hide)
#   <leader>a…     context: f=file l=line s=selection d=dir b=buffer t=tree
#                  capitals F/L/D = *fresh* Claude scoped to file/line/dir
#   ga{motion}     send a text object's line range (gaa = current line)
{ pkgs, ... }:
let
  ct = fn: { __raw = "function() require('claude_tmux').${fn} end"; };
in
{
  extraPlugins = [
    (pkgs.vimUtils.buildVimPlugin {
      pname = "claude-tmux";
      version = "0.1.0";
      src = ./claude-tmux;
      # The module requires claudecode/snacks lazily, which aren't on the
      # sandbox runtimepath during the build-time require check.
      doCheck = false;
    })
  ];

  # Float fallback when Neovim is not running inside tmux.
  plugins.snacks = {
    enable = true;
    settings = {
      terminal.enabled = true;
    };
  };

  plugins.claudecode = {
    enable = true;
    settings = {
      terminal = {
        provider.__raw = "require('claude_tmux').provider";
        git_repo_cwd = true;
        split_side = "right";
        split_width_percentage = 0.4;
      };
      log_level = "warn"; # INFO chatter on start/stop would fail `nix flake check`
      track_selection = true;
      focus_after_send = true;
      diff_opts = {
        layout = "vertical";
        open_in_new_tab = false;
        keep_terminal_focus = false;
      };
    };
  };

  plugins.which-key.settings.spec = [
    {
      __unkeyed-1 = "<leader>a";
      group = "Claude";
      icon = "󰚩";
    }
  ];

  keymaps = [
    # --- toggle -------------------------------------------------------------
    {
      mode = [ "n" "t" ];
      key = "<M-c>";
      action = ct "toggle()";
      options.desc = "Claude: toggle";
    }
    {
      mode = "n";
      key = "<leader>aa";
      action = ct "toggle()";
      options.desc = "Toggle Claude";
    }

    # --- send context to the running Claude ---------------------------------
    {
      mode = "n";
      key = "<leader>af";
      action = ct "send_file()";
      options.desc = "Send file";
    }
    {
      mode = "n";
      key = "<leader>al";
      action = ct "send_line()";
      options.desc = "Send line";
    }
    {
      mode = "x";
      key = "<leader>as";
      action = "<cmd>ClaudeCodeSend<CR>";
      options.desc = "Send selection";
    }
    {
      mode = "x";
      key = "<leader>al";
      action = "<cmd>ClaudeCodeSend<CR>";
      options.desc = "Send selection";
    }
    {
      mode = "n";
      key = "<leader>ad";
      action = ct "send_dir()";
      options.desc = "Send file's directory";
    }
    {
      mode = "n";
      key = "<leader>ab";
      action = "<cmd>ClaudeCodeAdd %<CR>";
      options.desc = "Add buffer to context";
    }
    {
      mode = "n";
      key = "<leader>at";
      action = "<cmd>ClaudeCodeTreeAdd<CR>";
      options.desc = "Add tree file (neo-tree)";
    }
    {
      mode = "n";
      key = "ga";
      action.__raw = "function() return require('claude_tmux').operator() end";
      options = {
        expr = true;
        desc = "Send motion to Claude";
      };
    }
    {
      mode = "n";
      key = "gaa";
      action.__raw = "function() return require('claude_tmux').operator() .. '_' end";
      options = {
        expr = true;
        desc = "Send line to Claude";
      };
    }
    {
      mode = "x";
      key = "ga";
      action = "<cmd>ClaudeCodeSend<CR>";
      options.desc = "Send selection to Claude";
    }

    # --- fresh, narrowly-scoped Claude sessions ------------------------------
    {
      mode = "n";
      key = "<leader>aF";
      action = ct "fresh('file')";
      options.desc = "New Claude on file";
    }
    {
      mode = "n";
      key = "<leader>aL";
      action = ct "fresh('line')";
      options.desc = "New Claude on line";
    }
    {
      mode = "x";
      key = "<leader>aL";
      action.__raw = ''
        function()
          local s, e = vim.fn.line("v"), vim.fn.line(".")
          vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
          require("claude_tmux").fresh("range", s, e)
        end
      '';
      options.desc = "New Claude on selection";
    }
    {
      mode = "n";
      key = "<leader>aD";
      action = ct "fresh('dir')";
      options.desc = "New Claude in file's dir";
    }
    {
      mode = "n";
      key = "<leader>ac";
      action = ct "continue()";
      options.desc = "Continue last Claude session";
    }

    # --- diffs ---------------------------------------------------------------
    {
      mode = "n";
      key = "<leader>ay";
      action = "<cmd>ClaudeCodeDiffAccept<CR>";
      options.desc = "Accept Claude diff";
    }
    {
      mode = "n";
      key = "<leader>an";
      action = "<cmd>ClaudeCodeDiffDeny<CR>";
      options.desc = "Reject Claude diff";
    }
    {
      mode = "n";
      key = "<leader>am";
      action = "<cmd>ClaudeCodeSelectModel<CR>";
      options.desc = "Select Claude model";
    }
  ];
}
