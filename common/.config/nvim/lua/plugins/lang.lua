return {
  -- 不启动 Cargo.toml 的内置 LSP。
  {
    "Saecki/crates.nvim",
    opts = { lsp = { enabled = false } },
  },

  -- 保留原有格式化设置，不再自动安装调试器。
  {
    "mason-org/mason.nvim",
    opts = function(_, opts)
      opts.ensure_installed = vim.tbl_filter(function(tool)
        return tool ~= "stylua" and tool ~= "shfmt"
          and tool ~= "debugpy" and tool ~= "codelldb" and tool ~= "delve"
      end, opts.ensure_installed)
    end,
  },
}
