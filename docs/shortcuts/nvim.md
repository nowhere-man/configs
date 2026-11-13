# Neovim 快捷键

## 按键说明

- `Space` = Leader 键；`\` = LocalLeader 键。
- `Ctrl` = Control（⌃）
- `Option` = Option（⌥），需要 Ghostty 设置 `macos-option-as-alt = true` 才能作为 `Alt` 使用。
- `Shift` = Shift（⇧）
- `Enter` = Return（回车）；`Esc` = Escape。
- `+` 表示同时按；`→` 分隔两组按键时表示依次按。
- `/` 分隔两组按键时表示任选其一。
- 未特别说明的按键均在 Normal 模式下使用。


---

## 文件与查找

“根目录”指 LSP 或 git 识别出的项目根目录；“cwd”指启动 nvim 时的当前目录。

| 快捷键                       | 功能                 |
| ------------------------- | ------------------ |
| `Space` → `Space`         | 在根目录查找文件           |
| `Space` → `f` → `F`       | 在 cwd 查找文件         |
| `Space` → `f` → `g`       | 查找 git 跟踪的文件       |
| `Space` → `f` → `r`       | 最近打开的文件            |
| `Space` → `f` → `n`       | 新建文件               |
| `Space` → `/`             | 在根目录全文搜索（ripgrep）  |
| `Space` → `s` → `G`       | 在 cwd 全文搜索         |
| `Space` → `s` → `w`       | 搜索光标下的单词／选中内容      |
| `Space` → `s` → `b`       | 搜索当前文件的行           |
| `Space` → `s` → `r`       | 项目级搜索替换（grug-far）  |
| `Space` → `s` → `R`       | 恢复上一次搜索窗口          |
| `Space` → `s` → `k`       | 搜索快捷键              |
| `Space` → `s` → `h`       | 搜索帮助文档             |
| `Space` → `e`             | 文件树（根目录）           |
| `Space` → `E`             | 文件树（cwd）           |
| `Space` → `f` → `p`       | 切换项目               |
| `Ctrl+s`                  | 保存文件（任意模式）         |

## Buffer、窗口与标签页

| 快捷键                        | 功能                 |
| -------------------------- | ------------------ |
| `Shift+h` / `Shift+l`      | 上一个／下一个 buffer     |
| `Space` → `,`              | 列出 buffer 并切换      |
| `Space` → `` ` ``          | 切换到上一个 buffer      |
| `Space` → `b` → `d`        | 关闭当前 buffer        |
| `Space` → `b` → `o`        | 关闭其他 buffer        |
| `Space` → `b` → `p`        | 固定／取消固定 buffer     |
| `Space` → `-`              | 向下分屏               |
| `Space` → `\|`             | 向右分屏               |
| `Space` → `w` → `d`        | 关闭当前窗口             |
| `Ctrl+h/j/k/l`             | 切换到左／下／上／右窗口       |
| `Ctrl+↑/↓/←/→`             | 调整窗口大小             |
| `Space` → `Tab` → `Tab`    | 新建标签页              |
| `Space` → `Tab` → `]` / `[`| 下一个／上一个标签页         |
| `Space` → `Tab` → `d`      | 关闭标签页              |

## 编辑

| 快捷键                      | 功能                         |
| ------------------------ | -------------------------- |
| `s`                      | Flash 跳转：输入字符后按标签跳到目标位置    |
| `S`                      | Flash Treesitter：按语法节点选择   |
| `Option+j` / `Option+k`  | 当前行／选中行下移／上移（Normal、Insert、Visual） |
| `gcc`                    | 注释／取消注释当前行                 |
| `gc`（Visual）             | 注释／取消注释选中内容               |
| `gco` / `gcO`            | 在下方／上方添加注释行               |
| `Ctrl+Space`             | 按语法节点逐级扩大选区               |
| `<` / `>`（Visual）        | 缩进后保持选中                    |
| `[` → `Space` / `]` → `Space` | 在上方／下方插入空行            |
| `Space` → `s` → `u`      | 撤销历史树                      |
| `Space` → `s` → `"`      | 查看寄存器                      |

## 代码导航与 LSP

| 快捷键                   | 功能               |
| --------------------- | ---------------- |
| `gd`                  | 跳到定义             |
| `gD`                  | 跳到声明             |
| `gr`                  | 查找引用             |
| `gI`                  | 跳到实现             |
| `gy`                  | 跳到类型定义           |
| `K`                   | 悬浮文档             |
| `gK`                  | 函数签名帮助           |
| `]]` / `[[`           | 下一个／上一个引用位置      |
| `Space` → `c` → `a`   | Code Action      |
| `Space` → `c` → `r`   | 重命名符号            |
| `Space` → `c` → `f`   | 格式化（保存时也会自动格式化）  |
| `Space` → `c` → `o`   | 整理 import        |
| `Space` → `s` → `s`   | 当前文件符号           |
| `Space` → `s` → `S`   | 工作区符号            |
| `Space` → `c` → `s`   | 符号大纲（Trouble）    |
| `Space` → `c` → `l`   | LSP 信息           |
| `Space` → `c` → `m`   | 打开 Mason         |
| `Ctrl+o` / `Ctrl+i`   | 跳回／跳前（跳转历史）      |

## 诊断

| 快捷键                    | 功能                    |
| ---------------------- | --------------------- |
| `]d` / `[d`            | 下一个／上一个诊断             |
| `]e` / `[e`            | 下一个／上一个错误             |
| `]w` / `[w`            | 下一个／上一个警告             |
| `Space` → `c` → `d`    | 显示当前行诊断               |
| `Space` → `x` → `x`    | 项目诊断列表（Trouble）       |
| `Space` → `x` → `X`    | 当前文件诊断列表（Trouble）     |
| `Space` → `s` → `d`    | 搜索诊断                  |
| `]q` / `[q`            | 下一个／上一个 Trouble/Quickfix 项 |

## 调试（DAP）

Go 使用 delve，Python 使用 debugpy，C/C++/Rust 使用 codelldb。

| 快捷键                   | 功能           |
| --------------------- | ------------ |
| `Space` → `d` → `b`   | 切换断点         |
| `Space` → `d` → `B`   | 条件断点         |
| `Space` → `d` → `c`   | 启动／继续        |
| `Space` → `d` → `a`   | 带参数启动        |
| `Space` → `d` → `C`   | 运行到光标处       |
| `Space` → `d` → `i`   | 单步进入         |
| `Space` → `d` → `O`   | 单步跳过         |
| `Space` → `d` → `o`   | 单步跳出         |
| `Space` → `d` → `l`   | 重新运行上一次调试    |
| `Space` → `d` → `t`   | 终止调试         |
| `Space` → `d` → `u`   | 打开／关闭调试界面    |
| `Space` → `d` → `e`   | 计算表达式（可用于 Visual 选区） |
| `Space` → `d` → `r`   | 打开／关闭 REPL   |

## 测试（Neotest）

Go 使用 neotest-golang，Python 使用 neotest-python，Rust 使用 rustaceanvim。

| 快捷键                   | 功能           |
| --------------------- | ------------ |
| `Space` → `t` → `r`   | 运行光标处的测试     |
| `Space` → `t` → `t`   | 运行当前文件的测试    |
| `Space` → `t` → `T`   | 运行所有测试文件     |
| `Space` → `t` → `l`   | 重新运行上一次测试    |
| `Space` → `t` → `d`   | 调试光标处的测试     |
| `Space` → `t` → `s`   | 测试汇总面板       |
| `Space` → `t` → `o`   | 查看测试输出       |
| `Space` → `t` → `S`   | 停止测试         |

## 语言专属

| 快捷键                   | 语言     | 功能                     |
| --------------------- | ------ | ---------------------- |
| `Space` → `c` → `h`   | C/C++  | 在源文件和头文件之间切换           |
| `Space` → `c` → `R`   | Rust   | Code Action（rustaceanvim） |
| `Space` → `d` → `r`   | Rust   | Rust 调试目标（rustaceanvim） |

## Git

| 快捷键                   | 功能                 |
| --------------------- | ------------------ |
| `Space` → `g` → `g`   | 打开 lazygit（根目录）    |
| `Space` → `g` → `G`   | 打开 lazygit（cwd）    |
| `Space` → `g` → `s`   | Git 状态             |
| `Space` → `g` → `d`   | 查看改动块（hunks）       |
| `Space` → `g` → `b`   | 当前行 blame          |
| `Space` → `g` → `l`   | Git 日志             |
| `Space` → `g` → `f`   | 当前文件的 Git 历史       |
| `Space` → `g` → `B`   | 在浏览器打开当前文件         |
| `]h` / `[h`           | 下一个／上一个改动块         |
| `Space` → `g` → `h` → `s` | 暂存当前改动块        |
| `Space` → `g` → `h` → `r` | 撤销当前改动块        |
| `Space` → `g` → `h` → `p` | 预览当前改动块        |

## 终端、会话与其他

| 快捷键                   | 功能                        |
| --------------------- | ------------------------- |
| `Ctrl+/`              | 打开／关闭浮动终端（Normal、Terminal 模式） |
| `Space` → `q` → `s`   | 恢复当前目录的会话                 |
| `Space` → `q` → `l`   | 恢复上一次会话                   |
| `Space` → `q` → `q`   | 退出全部                      |
| `Space` → `l`         | 打开 Lazy 插件管理器             |
| `Space` → `n`         | 通知历史                      |
| `Space` → `u` → `C`   | 切换配色方案                    |
| `Space` → `.`         | 打开／关闭草稿 buffer            |
| `Space` → `?`         | 当前 buffer 的快捷键             |
