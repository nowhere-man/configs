-- 禁用 LazyVim 默认安装但用不到的插件
return {
  { "neovim/nvim-lspconfig", enabled = false },
  { "mason-org/mason-lspconfig.nvim", enabled = false },
  { "folke/lazydev.nvim", enabled = false },
  { "folke/snacks.nvim", opts = { words = { enabled = false } } },
  {
    "saghen/blink.cmp",
    opts = function(_, opts)
      opts.sources.default = { "buffer", "path" }
      opts.sources.per_filetype.lua = nil
    end,
  },
  { "rafamadriz/friendly-snippets", enabled = false },
  { "mason-org/mason.nvim", enabled = false },
  { "stevearc/conform.nvim", enabled = false },
  { "mfussenegger/nvim-lint", enabled = false },
  { "folke/trouble.nvim", enabled = false },
  { "folke/persistence.nvim", enabled = false },
  { "catppuccin/nvim", name = "catppuccin", enabled = false }, -- 只用 tokyonight
  { "windwp/nvim-ts-autotag", enabled = false }, -- HTML/JSX 标签补全
  { "folke/todo-comments.nvim", enabled = false },
}
