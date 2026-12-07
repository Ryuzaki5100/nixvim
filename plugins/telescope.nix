{ ... }:
{
  plugins.telescope = {
    enable = true;
    extensions = {
      fzf-native.enable = true;
      ui-select.enable = true;
    };
  };

  keymaps = [
    {
      key = "<leader>ff";
      action = "<cmd>Telescope find_files<CR>";
      options.desc = "Find files";
    }
    {
      key = "<leader>fg";
      action = "<cmd>Telescope live_grep<CR>";
      options.desc = "Live grep";
    }
    {
      key = "<leader>fb";
      action = "<cmd>Telescope buffers<CR>";
      options.desc = "Buffers";
    }
    {
      key = "<leader>fh";
      action = "<cmd>Telescope help_tags<CR>";
      options.desc = "Help tags";
    }
    {
      key = "<leader>fr";
      action = "<cmd>Telescope lsp_references<CR>";
      options.desc = "LSP references";
    }
    {
      key = "<leader>fs";
      action = "<cmd>Telescope lsp_document_symbols<CR>";
      options.desc = "Document symbols";
    }
  ];
}
