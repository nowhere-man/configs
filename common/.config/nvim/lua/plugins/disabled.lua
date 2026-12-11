-- 禁用 LazyVim 默认安装但用不到的插件
return {
  { "catppuccin/nvim", name = "catppuccin", enabled = false }, -- 只用 tokyonight
  { "windwp/nvim-ts-autotag", enabled = false }, -- HTML/JSX 标签补全
  { "folke/todo-comments.nvim", enabled = false },
  { "linux-cultist/venv-selector.nvim", enabled = false },
}
