return {
  -- 已由系统提供的 LSP 不再通过 mason 安装：
  -- gopls、ty（brew）、clangd（Xcode CLT）、rust-analyzer（rustup）
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        gopls = { mason = false },
        clangd = { mason = false },
        ty = { mason = false },
      },
    },
  },

  -- 去掉默认的 stylua / shfmt；加上 Python 调试器 debugpy
  {
    "mason-org/mason.nvim",
    opts = function(_, opts)
      opts.ensure_installed = vim.tbl_filter(function(tool)
        return tool ~= "stylua" and tool ~= "shfmt"
      end, opts.ensure_installed)
      table.insert(opts.ensure_installed, "debugpy")
    end,
  },

  -- 去掉前端相关的 treesitter parser
  {
    "nvim-treesitter/nvim-treesitter",
    opts = function(_, opts)
      local unused = { "html", "javascript", "jsdoc", "tsx", "typescript", "xml" }
      opts.ensure_installed = vim.tbl_filter(function(lang)
        return not vim.tbl_contains(unused, lang)
      end, opts.ensure_installed)
    end,
  },
}
