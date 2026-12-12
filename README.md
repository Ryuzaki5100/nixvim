# nixvim — Portable Neovim IDE

<p align="center">
  <img src="https://img.shields.io/badge/NixOS-unstable-blue?logo=nixos&logoColor=white" alt="NixOS unstable"/>
  <img src="https://img.shields.io/badge/Neovim-0.10+-green?logo=neovim" alt="Neovim 0.10+"/>
  <img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License"/>
</p>

A fully self-contained, reproducible Neovim configuration built with **[nixvim](https://github.com/nix-community/nixvim)**.  
It bundles its own language servers, compilers, debuggers, and AI assistants — nothing needs to be installed on the host system.

```bash
nix run github:Ryuzaki5100/nixvim
```

---

## Features

### Language Support

| Language | LSP | Formatter | Debugger |
|----------|-----|-----------|----------|
| **C / C++** | `clangd` | `clang-format` | `gdb`, `lldb` |
| **Rust** | `rust-analyzer` | `rustfmt` | `lldb` |
| **Java** | `jdtls` | `google-java-format` | via DAP |
| **Python** | `pyright` | `ruff`, `black` | via DAP |
| **Go** | `gopls` | — | via DAP |
| **TypeScript / JavaScript** | `typescript-language-server`, `vscode-json-ls` | — | via DAP |
| **Nix** | `nil` | `nixfmt` | — |
| **Lua** | `lua-language-server` | `stylua` | — |
| **TOML** | `taplo` | — | — |
| **YAML** | `yaml-language-server` | — | — |
| **Markdown** | `marksman` | — | — |
| **Bash** | `bashls` | — | — |
| **HTML / CSS** | `html`, `cssls` | — | — |

> **Python venv**: pyright is configured to auto-detect a local `./venv/` — no need to manually set the interpreter.

### AI Assistants

- **[OpenCode](https://opencode.ai)** — inline AI coding assistant with smart prompts for ask, explain, fix, review, test, document, optimize, and implement.
- **[Claude Code](https://claude.com/claude-code)** — IDE integration via [claudecode.nvim](https://github.com/coder/claudecode.nvim) (ships its own `claude`). Claude sees your live selection, opens native diffs here to accept/reject, and gets exact `@file#Lx-y` mentions. Inside **tmux** it runs in a real side split (survives `:q`, hide/show with `<M-c>`); outside tmux it falls back to a floating window.

### Plugin Highlights

- **Completion** — `nvim-cmp` with LSP, LuaSnip (friendly-snippets), path, and buffer sources.
- **Telescope** — fuzzy finder with `fzf-native` and `ui-select` extensions.
- **Treesitter** — syntax highlighting, folding, auto-indent, context, and smart rename.
- **Debugging** — full DAP integration (breakpoints, step, REPL, UI) with `<F5>`-style controls.
- **UI** — `lualine` statusline, `neo-tree` file explorer (rooted at the working directory and following the current file), `which-key` popups, `noice` cmdline, `notify` notifications, `gitsigns`, `indent-blankline`, and `trouble` diagnostics.
- **Recent locations** — every file remembers the exact line/column you left it at (persisted across sessions). `<Tab>` opens a switcher with a live preview at that line; `<S-Tab>` jumps straight back to the previous location. `bufferline` for tabs.
- **Command palette** — `<Space><Space>` / `<C-p>`: fuzzy-searchable, pre-programmed actions (run, copy refs, git, LSP, toggles, Claude…) plus every described keymap. Recently used rise to the top.
- **Boot intro & folder picker** — a bare `nvim` plays a retro NIXVIM intro in your colorscheme, then an animated folder-card picker for choosing the working directory (`<leader>fp` any time). See [Boot intro & folder picker](#boot-intro--folder-picker).
- **Screensaver** — after 5 idle minutes an animated braille scene plays in your colorscheme; any key brings the editor back untouched. Scenes are small Lua files, and the `ascii-screensaver` skill writes new ones from a description. See [Screensaver](#screensaver).
- **Transparency** — a see-through editor for any colorscheme, tuned live from a retro panel with mouse-draggable sliders (`<leader>ut`). See [Transparency](#transparency).
- **Terminal** — three independent `toggleterm` shells: floating `<M-x>`, bottom `<M-b>`, side `<M-s>`.
- **Markdown** — `render-markdown.nvim` for rendered Markdown preview, `peek` HTML preview in Firefox.

### Themes

30+ colorschemes pre-installed — switch at any time with `:colorscheme <name>`:

ayu, bamboo, base16, catppuccin, cyberdream, dracula, everforest, github-theme, gruvbox, kanagawa, melange, modus, monokai-pro, moonfly, nightfox, nord, onedark, oxocarbon, palette, poimandres, rose-pine, solarized-osaka, tokyonight, vague, vscode, and more.

Three custom colorschemes are bundled as an `extraPlugin` and can be activated with `:colorscheme <name>`:

- `ghostty` — **mirrors the Ghostty terminal** when Neovim runs inside it. It reads the live background, foreground and 16-colour ANSI palette from `ghostty +show-config` (falling back to the on-disk config/theme files) and drives **[aether.nvim](https://github.com/bjarneo/aether.nvim)**, so syntax, treesitter, LSP, and plugin highlights use the terminal's own colours. The background is left transparent, so the editor inherits Ghostty's exact `background-opacity`/`background-blur`. A background watcher re-applies everything whenever the theme or config changes, so `ghostty-set-theme` (or a transparency tweak) is reflected in a running Neovim with no restart.
- `system` — **follows the active Omarchy desktop theme**. At startup it reads the live palette from `~/.local/state/omarchy/current/theme/` (the Aether `colors.toml`, or `alacritty.toml` for older themes) and drives **[aether.nvim](https://github.com/bjarneo/aether.nvim)** — the same engine Omarchy generates its own Neovim theme from — so syntax, treesitter, LSP, and plugin highlights (neo-tree, noice, gitsigns, indent-blankline, telescope, which-key, …) all match the desktop. A background watcher re-applies it automatically when you run `omarchy theme set`, so a running Neovim changes with the desktop — no restart and no per-theme configuration. Falls back to a neutral dark palette off-Omarchy.
- `retro-orange` — amber/orange monochrome matching the Omarchy `retropc` theme (`:colorscheme retro-orange`).

**Your pick is remembered.** Whatever colorscheme you choose (`:colorscheme`, the palette's *Colorscheme* picker, `t` in the folder picker) is saved the moment it applies to `~/.local/state/nvim/colorscheme.json` — outside this repo — and comes back on the next start. Other running instances switch with it. The palette's *Colorscheme: reset to default* forgets it.

Without a saved pick, the default theme is resolved at runtime: inside Ghostty the `ghostty` colorscheme wins automatically, everywhere else the build-time theme below applies. Set `NVIM_GHOSTTY_MATCH=0` to keep the build-time theme even inside Ghostty.

```bash
nix run .          # retro-orange (default; becomes ghostty inside a Ghostty terminal)
nix run .#omarchy  # system — follows the active Omarchy desktop theme
```

---

## Quick Start

```bash
# Run directly (no clone needed)
nix run github:Ryuzaki5100/nixvim

# Or clone and run locally
git clone git@github.com:Ryuzaki5100/nixvim.git
cd nixvim
nix run .
```

### Development Shell

```bash
nix develop
```

This drops you into a shell with Neovim and all LSP tools on `PATH`, plus convenient aliases:

```bash
vim    # → nvim
vi     # → nvim
```

The shell also provides **GNU GCC** (`gcc`/`g++` with libstdc++), so GCC-only headers such as
`<bits/stdc++.h>` work. `clangd` is pointed at that compiler via `--query-driver` (in
`plugins/lsp.nix`), and on every startup Neovim writes a small clangd config — `CompileFlags:
Compiler: <nix-gcc>/bin/g++` — to `~/Library/Preferences/clangd/config.yaml` on macOS (or
`$XDG_CONFIG_HOME/clangd/config.yaml` on Linux) if none exists, so the editor resolves the same
standard library the compiler uses. This happens inside Neovim itself (`config/clangd.nix`), so it
works regardless of how the editor is launched (`nix run`, `nix develop`, GUI launcher).
Because `nix run` only exposes the wrapped Neovim, compile from inside the development shell:

```bash
nix develop github:Ryuzaki5100/nixvim --refresh
nvim                       # or vim/vi
g++ hello-world.cpp -o a   # GNU GCC, <bits/stdc++.h> works
```

---

## Project Structure

```
├── flake.nix                  # Flake entry point — Nixvim module + dev tools
├── flake.lock                 # Locked inputs (nixpkgs, nixvim, flake-parts, …)
├── config/
│   ├── default.nix            # Module aggregator (imports plugins + sub-configs)
│   ├── options.nix            # Editor options (leader, number, indent, folding, …)
│   ├── keymaps.nix            # Buffer management keybindings
│   ├── custom-key-bindings.nix# Custom keybindings (insert escapes, neo-tree)
│   └── bufferline.nix         # Bufferline tab bar
├── plugins/
│   ├── default.nix            # Plugin aggregator
│   ├── completion.nix         # nvim-cmp + luasnip
│   ├── lsp.nix                # LSP servers + lspsaga + trouble
│   ├── treesitter.nix         # Treesitter + context + refactor
│   ├── telescope.nix          # Telescope + fzf-native
│   ├── dap.nix                # Debug adapter protocol
│   ├── java.nix               # Java tooling (neotest, conform, jdtls extra)
│   ├── jdtls.nix              # Java LSP (jdtls) with multi-JDK support
│   ├── ui.nix                 # Colorschemes (remembered across sessions), custom themes, lualine, neo-tree, gitsigns
│   ├── system-colorscheme/    # Custom colorschemes (colors/*.vim) + Omarchy palette engine (lua/omarchy_theme/)
│   ├── terminal.nix           # Float / bottom / side terminals
│   ├── opencode.nix           # OpenCode AI assistant
│   ├── claude-code.nix        # Claude Code (claudecode.nvim) + keymaps
│   ├── claude-tmux/           # tmux-backed terminal provider + context helpers (lua/claude_tmux/)
│   ├── tmux-navigator.nix     # Alt+hjkl across nvim splits and tmux panes
│   ├── recent.nix             # Recent locations switcher (exact line), replaces cybu
│   ├── palette.nix            # Command palette + its pre-programmed commands
│   ├── ide-lua/               # Lua for terminals, palette, recent locations, colorscheme memory, transparency, retro intro + folder picker + GLASS panel + screensaver (lua/retro/)
│   ├── retro.nix              # Boot intro + folder picker wiring
│   ├── screensaver.nix        # Idle screensaver wiring (scenes in ide-lua/lua/retro/scenes/)
│   ├── transparency.nix       # Transparency mode + GLASS panel wiring
│   ├── indentation.nix        # nvim-autopairs
│   ├── HtmlPeek.nix           # Markdown preview in Firefox
│   └── render-markdown.nix    # Rendered Markdown preview
└── README.md
```

---

## Keybindings

### General

| Key | Action |
|-----|--------|
| `<leader>c` | Close buffer |
| `<leader>x` | Save & close buffer |
| `<leader>o` | Close all other buffers |
| `<Tab>` / `<S-Tab>` | Next / previous buffer (MRU) |
| `<leader>e` | Toggle file explorer |
| `<leader>ut` | Transparency panel (GLASS) |
| `<leader>uT` | Toggle transparency |

### Insert Mode

| Key | Action |
|-----|--------|
| `jk` | Enter normal mode |
| `kj` | Save file |
| `jl` | Enter command-line mode |

### Navigation

| Key | Action |
|-----|--------|
| `H` / `L` | First / last character of line |
| `<M-x>` / `<M-b>` / `<M-s>` | Toggle floating / bottom / side terminal (normal + terminal mode) |
| `<Tab>` | Recent locations (Tab/S-Tab cycle, Enter jump, C-d forget, type to filter) |
| `<S-Tab>` | Jump back to the previous location (exact line) |
| `<Space><Space>` / `<C-p>` | Command palette |
| `<leader>fp` | Folder picker (choose the working directory) |
| `<M-h/j/k/l>` | Move between nvim splits **and** tmux panes (needs the matching tmux bindings) |

### LSP

| Key | Action |
|-----|--------|
| `gd` | Go to definition |
| `gD` | Go to declaration |
| `gi` | Go to implementation |
| `gt` | Go to type definition |
| `K` | Hover documentation |
| `<leader>cr` | Rename symbol |
| `<leader>ca` | Code action |
| `<leader>cd` | Toggle diagnostics |
| `<leader>cs` | Toggle symbols |
| `[d` / `]d` | Previous / next diagnostic |

### Telescope

| Key | Action |
|-----|--------|
| `<leader>ff` | Find files |
| `<leader>fg` | Live grep |
| `<leader>fb` | Buffers |
| `<leader>fh` | Help tags |
| `<leader>fr` | LSP references |
| `<leader>fs` | LSP document symbols |

### Debugging (DAP)

| Key | Action |
|-----|--------|
| `<F5>` | Continue |
| `<F9>` | Toggle breakpoint |
| `<F10>` | Step over |
| `<F11>` | Step into |
| `<F12>` | Step out |
| `<leader>db` | Conditional breakpoint |
| `<leader>dr` | Open REPL |
| `<leader>dl` | Run last |
| `<leader>du` | Toggle DAP UI |

### AI / OpenCode

| Key | Action |
|-----|--------|
| `<leader>oa` | Ask OpenCode about selection |
| `<leader>os` | Select OpenCode prompt |
| `go` (operator) | Append range to OpenCode |
| `goo` | Append line to OpenCode |
| `<S-C-u>` | Scroll OpenCode output up |
| `<S-C-d>` | Scroll OpenCode output down |

### Boot intro & folder picker

Starting `nvim` with no file plays a ~4 s retro intro: a boot log built from the real plugin list, a stippled dotted globe, and the **NIXVIM** wordmark, which dissolves until only the X remains. Every colour comes from the active colorscheme, so `:colorscheme <name>` changes it too. Any key skips it. Opening a file (`nvim file.c`, `$EDITOR`, piped stdin) never plays it, and `NVIM_INTRO=0` turns it off.

Then the **folder picker** opens in the folder you launched from. It shows one card per directory (never files): first the folder itself, then its subfolders. You can climb above the launch folder all the way to `/`.

| Key | Action |
|-----|--------|
| `←→` / `j k` | Choose a folder |
| `l` / `Tab` | Go inside |
| `h` / `BS` / `-` | Go out to the parent |
| `Enter` | Make it the working directory (global `:cd`) and open Neo-tree there |
| `f` | Working directory + find files |
| `/` | Jump to any folder below |
| `~` / `H` | Home / show hidden folders |
| `t` / `r` / `?` / `q` | Theme / replay intro / help / close |

Three views show which folders are where:

- **The card** shows the selected folder. Its lower half lists that folder's own subfolders as chips (`┌src┐ ┌docs┐ +3 MORE`), or `EMPTY DRAWER` when there are none.
- **The tab rail** along the bottom has one tab per folder here, like labels in a filing drawer. The lit tab is the selection, and the rail slides to keep it centred.
- **The star map** (terminals 110+ columns wide) draws this folder as a sun and each subfolder as a star. A star's moons are the folders inside it, so deep folders stand out and empty ones are single faint dots. The selected star is tethered to the sun.

Every move is animated in the style of a vintage office terminal, with folder names decoding as they appear:

- **Switching folders:** the card squashes into its clamps, leaving a ghost outline, then the next one springs out.
- **Going inside:** the lid lifts and the card zooms through.
- **Going out:** the card shrinks to a point while the stars collapse into their sun.

Huge folders stay fast: a card's chips and the star map's moons stop scanning after 60 entries (the count then reads `60+ FOLDERS INSIDE`), and one folder lists at most 2,000 cards. Branch names are read from `.git/HEAD` directly, without running `git`.

Options (set them in your config, or at runtime with `:let g:…`):

| Option | Effect |
|--------|--------|
| `NVIM_INTRO=0` (environment) | Never play the intro at startup |
| `vim.g.nixvim_intro = false` | Same, from Lua; the palette's *Intro: toggle on startup* flips it for the session |
| `vim.g.nixvim_intro_speed = 2` | Speed multiplier for the intro and picker animations (default `1`) |
| `vim.g.nixvim_picker_motion = false` | Instant redraws in the picker, no animation |

Open it any time with `<leader>fp`, `:Folders [dir]` or the palette ("Folder picker"); replay the intro with `:Splash` or the palette ("Replay intro"). Neo-tree follows every working-directory change: one tree, re-rooted.

### Screensaver

Leave the editor alone for 5 minutes and a scene takes over the screen. It is either braille dots and text in the active colorscheme (transparent in Ghostty like the rest of the editor) or a truecolor picture. Any key or click dismisses it. The key is swallowed, and you get your window, cursor and insert/terminal mode back exactly as you left them. It never starts over a float (Telescope, the folder picker, GLASS), an open cmdline, a pending operator or a macro recording. It drops to 2 fps while the terminal is unfocused.

| Palette entry | Does |
|---------------|------|
| *Screensaver: set idle time* | 1, 2, 5, 10, 15 or 30 minutes, or off |
| *Screensaver: choose scene* | a bundled scene, or `random` (a different one each time); plays it at once |
| *Screensaver: play now* | preview the current choice |
| *Screensaver: toggle* | on / off |

The choice is saved in `~/.local/state/nvim/screensaver.json` (outside this repo) and survives restarts. `NVIM_SCREENSAVER=0` turns it off. `:Screensaver [name|path]` plays a bundled scene by name, or any scene file by path, without a rebuild.

Scenes live in `plugins/ide-lua/lua/retro/scenes/`. They are procedural Lua, either **braille** (`draw(cv, g, t, ctx)`: dots and text in your colorscheme's tones) or **pixels** (`mode = "pixels"`: a truecolor picture at two pixels per cell, with its own palette and an opaque background, for scenes that should look real), or baked JSON frames. The contract is in [`scenes/README.md`](plugins/ide-lua/lua/retro/scenes/README.md). Bundled: `drift`, a braille planet turning in a parallax starfield; `gothic-l`, a blackletter capital L floating in a parallax starfield, its edges lit by a light that circles it once per 40 s loop; and `level-0`, a truecolor raytrace of an empty fluorescent office bay seen through a handheld camcorder.

`gothic-l` draws the capital L of Cloister Black. Its licence is unclear (dafont lists it as 100% free; the font file says "All rights reserved"), so no font data is committed: on the first build, `plugins/screensaver.nix` downloads the font from dafont, extracts the L with `plugins/screensaver/glyph.py`, and keeps both in `/nix/store`. Later builds and `nix run` reuse them until the store is garbage-collected. If dafont changes the zip, the pinned hash fails the build; the refresh command is in `screensaver.nix`. The scene also bundles the L of [Texturina](https://github.com/Omnibus-Type/Texturina) (SIL OFL 1.1) as a fallback when it runs outside a nixvim build.

To use another font's L on one machine, put a file at `~/.local/share/nixvim/gothic-l/glyph.lua` that returns `{ aspect = <width / height>, outline = { { x1, y1, x2, y2, … }, … } }`: one flat list of points per contour, normalised to height 1 with y pointing down (`python3 plugins/screensaver/glyph.py FONT.ttf L` writes one). It takes priority over the built glyph. To make a new scene from a description, use the `ascii-screensaver` skill in Claude Code or OpenCode.

### Transparency

`<leader>ut` (`:Glass`, or the palette's *Transparency panel*) opens **GLASS**, a small retro panel in the picker's colours; `<leader>uT` (`:GlassToggle`) just flips it on/off. Every key, click and drag applies immediately.

```
╭───────────── ░▒▓ GLASS ▓▒░ ──────────────╮
│   MODE     [■ ON ]  ghostty               │
│ ▸ OPACITY  ▕██████████████░░░░░░▏  72%    │
│   BLEND    ▕██░░░░░░░░░░░░░░░░░░▏  10%    │
╰───────────────────────────────────────────╯
```

| Control | What it does |
|---------|--------------|
| **MODE** | Clears the editor's backgrounds (Normal, floats, sign/number columns, Telescope, Neo-tree, notify…) for *any* colorscheme — what gruvbox-material's `transparent_background` does — so the terminal shows through. Survives `:colorscheme` switches; off restores the theme. |
| **OPACITY** | How see-through the terminal is, set live through the terminal itself (below). |
| **BLEND** | `winblend`/`pumblend` of floats and completion popups over the code. |

| Key / mouse | Action |
|-------------|--------|
| `j` / `k` | Select row |
| `h` / `l` | −5 / +5 (on MODE: off / on) |
| `H` / `L` | −1 / +1 |
| `0`–`9` | Preset 100% / 10–90% |
| `Space` / `t` | On / off |
| `r` | Reset opacity and blend to defaults |
| Click / drag a bar | Set the value under the mouse |
| Click MODE | On / off |
| Drag the border | Move the panel (position remembered) |
| Wheel over a bar | ±1 |
| `q` / `Esc` / `Enter` | Close |

Settings live in `~/.local/state/nvim/transparency.json` — outside this repo, so nothing reaches git — and persist until changed. Running instances follow each other.

**Terminal opacity backends** (picked automatically; force one with `vim.g.nixvim_glass_terminal = "<name>"`):

| Terminal | How | One-time setup (in your terminal config, not here) |
|----------|-----|-----------------------------------------------------|
| Ghostty | Writes `~/.local/state/ghostty/opacity.ghostty` and reloads Ghostty's config (`SIGUSR2`). Terminal-wide; off removes the override so your configured `background-opacity` returns. | `config-file = ?/home/<you>/.local/state/ghostty/opacity.ghostty` — an absolute path; with home-manager, `"?${config.home.homeDirectory}/.local/state/ghostty/opacity.ghostty"` (same pattern as the `ghostty-set-theme` include). On macOS Ghostty may only apply a new `background-opacity` after a restart. |
| kitty | `kitty @ set-background-opacity` (this window; reset on exit) | `allow_remote_control yes`, `dynamic_background_opacity yes` |
| Alacritty | `alacritty msg config window.opacity=…` (this window; reset on exit) | none |
| WezTerm | `SetUserVar nvim_opacity` escape (works through tmux) | a `user-var-changed` handler setting `window_background_opacity` (empty value = reset) |

Over SSH or in an unknown terminal the panel shows *terminal n/a*: MODE and BLEND still work, and the editor shows whatever opacity the terminal already has.

### Command palette

Open with `<Space><Space>` or `<C-p>` and type to filter. It lists:

1. Built-in commands from [`plugins/palette.nix`](plugins/palette.nix) (rebuild to change).
2. Your own commands from `~/.config/nixvim/palette.lua`, reloaded every time the palette opens, with **no rebuild** needed. Run *Palette: edit my commands* to create it.
3. **Every keybinding**, in normal, visual (`VIS`), insert (`INS`) and terminal (`TERM`) mode. A mapping with no description is named after what it runs. Choosing one runs it as if you had typed the keys.

Type to filter by title, description or key; for example `term` shows every terminal command and binding. `Esc` or `jk` switches the prompt to normal mode, where `j`/`k` (or `gg`/`G`) move, `⏎` runs the selection, and `Esc`/`q` closes the palette. `<C-j>`/`<C-k>` move without leaving insert mode.

```lua
-- ~/.config/nixvim/palette.lua
return {
  { name = "Tests", cat = "Run", shell = "cd {root} && make test" },       -- bottom terminal
  { name = "Go to config", cmd = "edit ~/nixvim/flake.nix" },               -- Ex command
  { name = "Shout", lua = function(c) print(c.relfile, c.line) end },       -- Lua
  { name = "Reindent", keys = "gg=G", ft = { "c", "cpp" } },                 -- keys, filetype-scoped
}
```

Placeholders in `cmd`/`shell`: `{file} {relfile} {dir} {root} {line} {word}`.

### AI / Claude Code

Context is sent over the IDE protocol, so Claude gets the exact file/range. If Claude isn't running yet, the mention is queued and Claude starts.

| Key | Action |
|-----|--------|
| `<M-c>` / `<leader>aa` | Toggle Claude (show / focus / hide the tmux pane) |
| `<leader>af` | Send current file (`@file`) |
| `<leader>al` | Send current line (`@file#L42`) |
| `<leader>as` (visual) | Send selection (`@file#L10-20`) |
| `<leader>ad` | Send the file's directory |
| `ga{motion}` / `gaa` | Send a text object's lines / current line |
| `<leader>ab` | Add current buffer to context |
| `<leader>at` | Add file under cursor in neo-tree |
| `<leader>aF` / `aL` / `aD` | **New** Claude scoped to file / line (or visual range) / file's dir, cwd = that dir |
| `<leader>ac` | `claude --continue` in the project root |
| `<leader>ay` / `<leader>an` | Accept / reject Claude's diff |
| `<leader>am` | Select model |

Matching prefix-free tmux bindings (`Alt-h/j/k/l`, `Alt-c`, `Alt-\`/`Alt--` splits, `Alt-z` zoom) and a `cct` fish function (one tmux session per project) live in the dotfiles `modules/common/tmux.nix`.

### Java (jdtls)

| Key | Action |
|-----|--------|
| `<leader>lj` | Restart jdtls |
| `<leader>lJ` | Refresh Java project |
| `<leader>lk` | Show jdtls root + active JDK |

---

## Customization

All configuration is declarative Nix. Add or modify files in `config/` and `plugins/`, then rebuild:

```bash
nix run .#  # rebuild and run
nix build . # build without running
```

To add a new plugin, create a file in `plugins/` and register it in `plugins/default.nix`.

---

## Requirements

- [Nix](https://nixos.org/download.html) with flakes enabled (`nix.settings.experimental-features = [ "nix-command" "flakes" ]`)
- No host-language tooling required — Neovim, LSPs, compilers, and debuggers are all provided by the flake.

---

## License

MIT
