-- 禁用 LazyVim 默认安装但用不到的插件
return {
  { "neovim/nvim-lspconfig", enabled = false },
  { "mason-org/mason-lspconfig.nvim", enabled = false },
  { "folke/lazydev.nvim", enabled = false },
  { "nvimtools/none-ls.nvim", enabled = false },
  { "p00f/clangd_extensions.nvim", enabled = false },
  { "mrcjkb/rustaceanvim", enabled = false },
  { "mfussenegger/nvim-dap", enabled = false },
  { "jay-babu/mason-nvim-dap.nvim", enabled = false },
  { "nvim-neotest/neotest", enabled = false },
  { "catppuccin/nvim", name = "catppuccin", enabled = false }, -- 只用 tokyonight
  { "windwp/nvim-ts-autotag", enabled = false }, -- HTML/JSX 标签补全
  { "folke/todo-comments.nvim", enabled = false },
  { "linux-cultist/venv-selector.nvim", enabled = false },
}
