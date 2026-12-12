# Command palette: <leader><leader> (Space Space) or <C-p>.
#
# Type to fuzzy-filter; recently used entries rise to the top. Every keymap
# with a description is listed too, so the palette doubles as a cheat sheet.
#
# Add your own commands here (rebuild needed) or, without a rebuild, in
# ~/.config/nixvim/palette.lua (palette entry "Palette: edit my commands").
#
# Entry fields: name, desc, cat, key (hint shown on the right), ft (filetypes)
# and exactly one action:
#   cmd   = Ex command           shell = runs in the bottom terminal
#   lua   = { __raw = "function(ctx) ... end" }   keys = keys to feed
# Placeholders in cmd/shell: {file} {relfile} {dir} {root} {line} {word}
{ lib, ... }:
let
  raw = s: { __raw = s; };
  copy = expr: raw ''
    function(c)
      local v = ${expr}
      vim.fn.setreg("+", v)
      vim.notify("Copied: " .. v)
    end
  '';

  commands = [
    # --- Palette itself -----------------------------------------------------
    { cat = "Palette"; name = "Palette: edit my commands"; desc = "~/.config/nixvim/palette.lua (no rebuild)"; lua = raw "function() require('palette').edit_user_file() end"; }

    # --- Claude / AI --------------------------------------------------------
    { cat = "Claude"; name = "Claude: toggle"; key = "<M-c>"; cmd = "ClaudeCodeFocus"; }
    { cat = "Claude"; name = "Claude: send file"; lua = raw "function() require('claude_tmux').send_file() end"; }
    { cat = "Claude"; name = "Claude: send line"; lua = raw "function() require('claude_tmux').send_line() end"; }
    { cat = "Claude"; name = "Claude: new session on file"; lua = raw "function() require('claude_tmux').fresh('file') end"; }
    { cat = "Claude"; name = "Claude: continue last session"; lua = raw "function() require('claude_tmux').continue() end"; }
    { cat = "Claude"; name = "Claude: accept diff"; cmd = "ClaudeCodeDiffAccept"; }
    { cat = "Claude"; name = "Claude: reject diff"; cmd = "ClaudeCodeDiffDeny"; }
    { cat = "Claude"; name = "Claude: select model"; cmd = "ClaudeCodeSelectModel"; }
    { cat = "AI"; name = "OpenCode: ask"; lua = raw "function() require('opencode').ask('@this: ') end"; }

    # --- Terminals -----------------------------------------------------------
    { cat = "Terminal"; name = "Terminal: float"; key = "<M-x>"; lua = raw "function() require('ide_terms').toggle('float') end"; }
    { cat = "Terminal"; name = "Terminal: bottom"; key = "<M-b>"; lua = raw "function() require('ide_terms').toggle('bottom') end"; }
    { cat = "Terminal"; name = "Terminal: side"; key = "<M-s>"; lua = raw "function() require('ide_terms').toggle('side') end"; }

    # --- Run -----------------------------------------------------------------
    { cat = "Run"; name = "Run: current file"; desc = "by filetype, in the bottom terminal"; lua = raw ''
        function(c)
          local runners = {
            python = "python3 {file}", go = "go run {file}", rust = "cargo run",
            javascript = "node {file}", typescript = "npx tsx {file}", lua = "nvim -l {file}",
            sh = "bash {file}", bash = "bash {file}", fish = "fish {file}",
            c = "cc {file} -o /tmp/a.out && /tmp/a.out", cpp = "g++ -std=c++20 {file} -o /tmp/a.out && /tmp/a.out",
            java = "java {file}", nix = "nix eval --file {file}",
          }
          local r = runners[c.ft]
          if not r then return vim.notify("No runner for filetype " .. c.ft, vim.log.levels.WARN) end
          vim.cmd("silent! write")
          require("ide_terms").run(require("palette").expand(r, "shell"))
        end
      ''; }
    { cat = "Run"; name = "Run: make"; shell = "cd {root} && make"; }
    { cat = "Run"; name = "Run: make test"; shell = "cd {root} && make test"; }
    { cat = "Run"; name = "Run: cargo test"; ft = [ "rust" ]; shell = "cd {root} && cargo test"; }
    { cat = "Run"; name = "Run: go test ./..."; ft = [ "go" ]; shell = "cd {root} && go test ./..."; }
    { cat = "Run"; name = "Run: pytest"; ft = [ "python" ]; shell = "cd {root} && python3 -m pytest"; }
    { cat = "Nix"; name = "Nix: flake check"; shell = "cd {root} && nix flake check"; }
    { cat = "Nix"; name = "Nix: build"; shell = "cd {root} && nix build"; }
    { cat = "Nix"; name = "Nix: flake update"; shell = "cd {root} && nix flake update"; }

    # --- Copy references (handy for prompts / chat) ---------------------------
    { cat = "Copy"; name = "Copy: relative path"; lua = copy "c.relfile"; }
    { cat = "Copy"; name = "Copy: absolute path"; lua = copy "c.file"; }
    { cat = "Copy"; name = "Copy: path:line"; lua = copy "c.relfile .. ':' .. c.line"; }
    { cat = "Copy"; name = "Copy: @path#Lline (Claude ref)"; lua = copy "'@' .. c.relfile .. '#L' .. c.line"; }
    { cat = "Copy"; name = "Copy: directory"; lua = copy "c.dir"; }

    # --- Files & buffers -----------------------------------------------------
    { cat = "File"; name = "Recent locations"; key = "<Tab>"; lua = raw "function() require('recent').pick() end"; }
    { cat = "File"; name = "Folder picker"; desc = "browse folders, pick the working directory"; key = "<leader>fp"; lua = raw "function() require('retro.folders').open() end"; }
    { cat = "UI"; name = "Replay intro"; desc = "the NIXVIM boot animation"; cmd = "Splash"; }
    { cat = "UI"; name = "Intro: toggle on startup"; lua = raw "function() require('retro').toggle_autoplay() end"; }
    { cat = "UI"; name = "Screensaver: set idle time"; desc = "minutes before it starts, or off"; lua = raw "function() require('retro.saver').set_idle() end"; }
    { cat = "UI"; name = "Screensaver: choose scene"; lua = raw "function() require('retro.saver').choose_scene() end"; }
    { cat = "UI"; name = "Screensaver: play now"; lua = raw "function() require('retro.saver').preview() end"; }
    { cat = "UI"; name = "Screensaver: toggle"; lua = raw "function() require('retro.saver').toggle() end"; }
    { cat = "File"; name = "Find files"; key = "<leader>ff"; cmd = "Telescope find_files"; }
    { cat = "Search"; name = "Live grep"; key = "<leader>fg"; cmd = "Telescope live_grep"; }
    { cat = "Search"; name = "Grep word under cursor"; cmd = "Telescope grep_string"; }
    { cat = "Search"; name = "Search in buffer"; cmd = "Telescope current_buffer_fuzzy_find"; }
    { cat = "File"; name = "Reveal file in tree"; cmd = "Neotree reveal"; }
    { cat = "File"; name = "Save all"; cmd = "wall"; }
    { cat = "Buffer"; name = "Close other buffers"; key = "<leader>o"; cmd = "%bd|e#|bd#"; }
    { cat = "Buffer"; name = "New scratch buffer"; cmd = "enew | setlocal buftype=nofile bufhidden=hide noswapfile"; }
    { cat = "Buffer"; name = "Diff with saved file"; cmd = "w !diff % -"; }
    { cat = "File"; name = "Open project root"; cmd = "cd {root} | Neotree {root}"; }

    # --- Editing -------------------------------------------------------------
    { cat = "Edit"; name = "Format file"; lua = raw "function() vim.lsp.buf.format({ async = true }) end"; }
    { cat = "Edit"; name = "Trim trailing whitespace"; cmd = ''keeppatterns %s/\s\+$//e''; }
    { cat = "Edit"; name = "Sort lines (buffer)"; cmd = "sort"; }

    # --- LSP / diagnostics ----------------------------------------------------
    { cat = "LSP"; name = "LSP: rename symbol"; lua = raw "function() vim.lsp.buf.rename() end"; }
    { cat = "LSP"; name = "LSP: code action"; lua = raw "function() vim.lsp.buf.code_action() end"; }
    { cat = "LSP"; name = "LSP: restart"; cmd = "lsp restart"; }
    { cat = "LSP"; name = "LSP: info"; cmd = "checkhealth vim.lsp"; }
    { cat = "LSP"; name = "Diagnostics (workspace)"; cmd = "Trouble diagnostics toggle"; }
    { cat = "LSP"; name = "Diagnostics (buffer)"; cmd = "Trouble diagnostics toggle filter.buf=0"; }
    { cat = "LSP"; name = "Document symbols"; key = "<leader>fs"; cmd = "Telescope lsp_document_symbols"; }

    # --- Git -------------------------------------------------------------------
    { cat = "Git"; name = "Git: status"; cmd = "Telescope git_status"; }
    { cat = "Git"; name = "Git: commits (buffer)"; cmd = "Telescope git_bcommits"; }
    { cat = "Git"; name = "Git: blame line"; cmd = "Gitsigns blame_line"; }
    { cat = "Git"; name = "Git: preview hunk"; cmd = "Gitsigns preview_hunk"; }
    { cat = "Git"; name = "Git: reset hunk"; cmd = "Gitsigns reset_hunk"; }
    { cat = "Git"; name = "Git: diff this"; cmd = "Gitsigns diffthis"; }

    # --- Debug -----------------------------------------------------------------
    { cat = "Debug"; name = "Debug: continue"; lua = raw "function() require('dap').continue() end"; }
    { cat = "Debug"; name = "Debug: toggle breakpoint"; lua = raw "function() require('dap').toggle_breakpoint() end"; }
    { cat = "Debug"; name = "Debug: toggle UI"; lua = raw "function() require('dapui').toggle() end"; }

    # --- Toggles & UI ------------------------------------------------------------
    { cat = "Toggle"; name = "Toggle: wrap"; cmd = "set wrap!"; }
    { cat = "Toggle"; name = "Toggle: relative numbers"; cmd = "set relativenumber!"; }
    { cat = "Toggle"; name = "Toggle: spell"; cmd = "set spell!"; }
    { cat = "Toggle"; name = "Toggle: inlay hints"; lua = raw "function() vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled()) end"; }
    { cat = "Toggle"; name = "Toggle: diagnostics"; lua = raw "function() vim.diagnostic.enable(not vim.diagnostic.is_enabled()) end"; }
    { cat = "UI"; name = "Colorscheme"; desc = "remembered across sessions"; cmd = "Telescope colorscheme enable_preview=true"; }
    { cat = "UI"; name = "Colorscheme: reset to default"; desc = "forget the saved choice"; lua = raw "function() require('theme_memory').reset() end"; }
    { cat = "UI"; name = "Transparency panel"; desc = "on/off, opacity, float blend"; key = "<leader>ut"; lua = raw "function() require('transparency').open() end"; }
    { cat = "Toggle"; name = "Toggle: transparency"; key = "<leader>uT"; lua = raw "function() require('transparency').toggle() end"; }
    { cat = "UI"; name = "Keymaps (all)"; cmd = "Telescope keymaps"; }
    { cat = "UI"; name = "Ex commands (all)"; cmd = "Telescope commands"; }
    { cat = "UI"; name = "Help tags"; cmd = "Telescope help_tags"; }
  ];
in
{
  extraConfigLua = ''
    require("palette").setup({ commands = ${lib.nixvim.toLuaObject commands} })
  '';

  keymaps = [
    {
      mode = "n";
      key = "<leader><leader>";
      action.__raw = "function() require('palette').open() end";
      options.desc = "Command palette";
    }
    {
      mode = "n";
      key = "<C-p>";
      action.__raw = "function() require('palette').open() end";
      options.desc = "Command palette";
    }
  ];
}
