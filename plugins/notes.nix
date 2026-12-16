# Built-in note taking (Lua in plugins/ide-lua/lua/notes/):
# Markdown notes under ~/notes (or vim.g.nixvim_notes_dir), git-managed.
# Notes open as ordinary Neovim buffers (no custom float/side/bottom
# window); use normal Vim splits/tabs/buffers with them.
#
#   <leader>nt  open last note / close current note buffer
#   <leader>nn  new note           nl retro picker       nd daily note
#   <leader>nh  markdown help      nm toggle rendered md
#   <leader>nx  toggle checkbox    nJ jump to source anchor
#   <leader>nB  backlinks          nL follow wikilink
#   <leader>ni  line/selection -> inbox   nv selection -> new note
#   <leader>nA  append to last/open note  nk code-anchored note at file:line
#   <leader>ny  clipboard -> new note
#   <leader>nc  Claude: send note         nC Claude: ask about note
#   <leader>no  OpenCode: send note       nO OpenCode: ask about note
#   <leader>nP  OpenCode: note prompts menu
#
# Palette → Notes has git sync/pull/status/setup as well. Inside notes the
# editor keeps the normal Vim bindings; <C-s> saves, Enter continues lists,
# and typing shows nvim-cmp suggestions for Markdown commands/syntaxes
# (both keywords like "head"/"todo"/"bold" and "/" "#" "[[" "@" triggers),
# plus Notion shorthand expansion on Space.
{ ... }:
{
  extraConfigLua = ''
    require("notes").setup()
  '';

  keymaps = [
    {
      mode = "n";
      key = "<leader>nt";
      action.__raw = "function() require('notes').toggle() end";
      options.desc = "Notes: open last / close note buffer";
    }
    {
      mode = "n";
      key = "<leader>nn";
      action.__raw = "function() require('notes').new_note() end";
      options.desc = "Notes: new note";
    }
    {
      mode = "n";
      key = "<leader>nl";
      action.__raw = "function() require('notes').open_picker() end";
      options.desc = "Notes: picker";
    }
    {
      mode = "n";
      key = "<leader>nd";
      action.__raw = "function() require('notes').daily() end";
      options.desc = "Notes: daily note";
    }
    {
      mode = "n";
      key = "<leader>nh";
      action.__raw = "function() require('notes').help() end";
      options.desc = "Notes: markdown help";
    }
    {
      mode = "n";
      key = "<leader>nm";
      action.__raw = "function() require('notes').toggle_render() end";
      options.desc = "Notes: toggle rendered markdown";
    }
    {
      mode = "n";
      key = "<leader>nx";
      action.__raw = "function() require('notes').toggle_checkbox() end";
      options.desc = "Notes: toggle checkbox";
    }
    {
      mode = "n";
      key = "<leader>nJ";
      action.__raw = "function() require('notes').jump_source() end";
      options.desc = "Notes: jump to source";
    }
    {
      mode = "n";
      key = "<leader>nB";
      action.__raw = "function() require('notes').backlinks() end";
      options.desc = "Notes: backlinks";
    }
    {
      mode = "n";
      key = "<leader>nL";
      action.__raw = "function() require('notes').follow_link() end";
      options.desc = "Notes: follow wikilink";
    }
    {
      mode = [ "n" "v" ];
      key = "<leader>ni";
      action.__raw = "function() require('notes.capture').append_inbox() end";
      options.desc = "Notes: append to inbox";
    }
    {
      mode = [ "n" "v" ];
      key = "<leader>nv";
      action.__raw = "function() require('notes.capture').new_from_selection() end";
      options.desc = "Notes: new note from selection";
    }
    {
      mode = [ "n" "v" ];
      key = "<leader>nA";
      action.__raw = "function() require('notes.capture').append_last() end";
      options.desc = "Notes: append to last/open note";
    }
    {
      mode = [ "n" "v" ];
      key = "<leader>nk";
      action.__raw = "function() require('notes.capture').code_anchor() end";
      options.desc = "Notes: code-anchored note at file:line";
    }
    {
      mode = "n";
      key = "<leader>ny";
      action.__raw = "function() require('notes.capture').clipboard() end";
      options.desc = "Notes: clipboard to new note";
    }
    {
      mode = "n";
      key = "<leader>nc";
      action.__raw = "function() require('notes.ai').claude_send() end";
      options.desc = "Notes: Claude: send note";
    }
    {
      mode = "n";
      key = "<leader>nC";
      action.__raw = "function() require('notes.ai').claude_ask() end";
      options.desc = "Notes: Claude: ask about note";
    }
    {
      mode = "n";
      key = "<leader>no";
      action.__raw = "function() require('notes.ai').opencode_send() end";
      options.desc = "Notes: OpenCode: send note";
    }
    {
      mode = "n";
      key = "<leader>nO";
      action.__raw = "function() require('notes.ai').opencode_ask() end";
      options.desc = "Notes: OpenCode: ask about note";
    }
    {
      mode = "n";
      key = "<leader>nP";
      action.__raw = "function() require('notes.ai').opencode_prompts() end";
      options.desc = "Notes: OpenCode: note prompts";
    }
  ];
}
