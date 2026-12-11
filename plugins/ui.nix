# nixvim-config/plugins/ui.nix
{
  lib,
  pkgs,
  theme ? "retro-orange",
  ...
}:
{
  # Force the default colorscheme so it wins over the many colorscheme modules
  # below (each of which otherwise defines `colorscheme`). The theme is chosen
  # at build time via the flake package (see flake.nix):
  #   nix run .          -> retro-orange (default)
  #   nix run .#omarchy  -> system (follows the Omarchy desktop theme)
  colorscheme = lib.mkForce theme;

  # Then, once the static default above has been applied, re-resolve it at
  # runtime:
  #   * a colorscheme you picked earlier (:colorscheme, palette, Telescope)
  #     wins: it is saved to ~/.local/state/nvim/colorscheme.json the moment
  #     it applies (see ide-lua/lua/theme_memory.lua; palette "Colorscheme:
  #     reset to default" forgets it);
  #   * otherwise, inside Ghostty -> the "ghostty" colorscheme mirrors the
  #     terminal's palette and inherits its transparency (system-colorscheme/);
  #   * anywhere else -> the build-time `theme` stays.
  # Set NVIM_GHOSTTY_MATCH=0 to keep the build-time theme in Ghostty.
  extraConfigLua = ''
    require("theme_memory").setup("${theme}")
  '';

  extraPlugins = [
    (pkgs.vimUtils.buildVimPlugin {
      pname = "opencode-system";
      version = "0.1.0";
      src = ./system-colorscheme;
    })
    # The colorscheme engine Omarchy itself uses (generated per theme from
    # colors.toml). The `system` colorscheme drives it from the live palette
    # so every highlight group matches the desktop theme.
    (pkgs.vimUtils.buildVimPlugin {
      pname = "aether-nvim";
      version = "unstable-2026-06-30";
      src = pkgs.fetchFromGitHub {
        owner = "bjarneo";
        repo = "aether.nvim";
        rev = "02af9ba1ef9d6f136a6b20404d39f2a4e3857e16";
        hash = "sha256-mRXbLlaaHKX/sgudunXsvEX4CjvbzVDFq9Tji/5bpHI=";
      };
    })
  ];

  plugins = {
    lualine.enable = true;

    lualine.settings = {
      options = {
        theme = "auto"; # follow whatever :colorscheme sets
        section_separators = "";
        component_separators = "";
      };
    };

    neo-tree.enable = true;

    neo-tree.settings = {
      close_if_last_window = true;
      popup_border_style = "rounded";
      enable_git_status = true;
      enable_diagnostics = true;
      # The tree's root follows the working directory (the folder picker,
      # :cd, "Open project root"), and the tree tracks the current file.
      filesystem = {
        bind_to_cwd = true;
        follow_current_file.enabled = true;
      };
    };

    which-key.enable = true;
    noice.enable = true;
    notify.enable = true;
    # Skip the build-time neovim require-check, which fails on some machines
    # (e.g. WSL) because it runs headless nvim inside the build sandbox.
    notify.package = pkgs.vimPlugins.nvim-notify.overrideAttrs (_: {
      doCheck = false;
    });

    gitsigns.enable = true;

    indent-blankline = {
      enable = true;
      settings = {
        scope = {
          enabled = true;
          show_start = true;
        };
      };
    };
  };

  # Enable all themes so you can switch with :colorscheme <name>
  colorschemes.ayu = {
    enable = true;
  };
  colorschemes.bamboo = {
    enable = true;
  };
  colorschemes.base16 = {
    enable = true;
  };
  colorschemes.catppuccin = {
    enable = true;
  };
  colorschemes.cyberdream = {
    enable = true;
  };
  colorschemes.dracula = {
    enable = true;
  };
  colorschemes.dracula-nvim = {
    enable = true;
  };
  colorschemes.everforest = {
    enable = true;
  };
  colorschemes.github-theme = {
    enable = true;
  };
  colorschemes.gruvbox = {
    enable = true;
  };
  colorschemes.gruvbox-baby = {
    enable = true;
  };
  colorschemes.gruvbox-material = {
    enable = true;
    settings.transparent_background = 2;
  };
  colorschemes.gruvbox-material-nvim = {
    enable = true;
  };
  colorschemes.kanagawa = {
    enable = true;
    settings.transparent = true;
  };
  colorschemes.kanagawa-paper = {
    enable = true;
  };
  colorschemes.melange = {
    enable = true;
  };
  colorschemes.modus = {
    enable = true;
  };
  colorschemes.monokai-pro = {
    enable = true;
  };
  colorschemes.moonfly = {
    enable = true;
  };
  colorschemes.nightfox = {
    enable = true;
  };
  colorschemes.nord = {
    enable = true;
  };
  colorschemes.one = {
    enable = true;
  };
  colorschemes.onedark = {
    enable = true;
  };
  colorschemes.oxocarbon = {
    enable = true;
  };
  colorschemes.palette = {
    enable = true;
  };
  colorschemes.poimandres = {
    enable = true;
  };
  colorschemes.rose-pine = {
    enable = true;
  };
  colorschemes.solarized-osaka = {
    enable = true;
  };
  colorschemes.tokyonight = {
    enable = true;
  };
  colorschemes.vague = {
    enable = true;
  };
  colorschemes.vscode = {
    enable = true;
  };

  keymaps = [
    {
      key = "<leader>e";
      action = "<cmd>Neotree toggle<CR>";
      options.desc = "Toggle file tree";
    }
  ];
}
