{ ... }: {
  plugins = {
    dap.enable = true;
    dap-ui.enable = true;
    dap-virtual-text.enable = true;
  };

  keymaps = [
    { key = "<F5>";  action = "<cmd>lua require'dap'.continue()<CR>"; options.desc = "Debug: continue"; }
    { key = "<F10>"; action = "<cmd>lua require'dap'.step_over()<CR>"; options.desc = "Debug: step over"; }
    { key = "<F11>"; action = "<cmd>lua require'dap'.step_into()<CR>"; options.desc = "Debug: step into"; }
    { key = "<F12>"; action = "<cmd>lua require'dap'.step_out()<CR>"; options.desc = "Debug: step out"; }
    { key = "<F9>";  action = "<cmd>lua require'dap'.toggle_breakpoint()<CR>"; options.desc = "Debug: toggle breakpoint"; }
    { key = "<leader>db"; action = "<cmd>lua require'dap'.set_breakpoint(vim.fn.input('Breakpoint condition: '))<CR>"; options.desc = "Debug: conditional breakpoint"; }
    { key = "<leader>dr"; action = "<cmd>lua require'dap'.repl.open()<CR>"; options.desc = "Debug: open REPL"; }
    { key = "<leader>dl"; action = "<cmd>lua require'dap'.run_last()<CR>"; options.desc = "Debug: run last"; }
    { key = "<leader>du"; action = "<cmd>lua require'dapui'.toggle()<CR>"; options.desc = "Debug: toggle UI"; }
  ];
}
