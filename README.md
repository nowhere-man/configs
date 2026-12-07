# Configs

macOS、开发工具、Shell 和系统偏好配置。

## 开始配置


```sh
curl -fsSL https://raw.githubusercontent.com/nowhere-man/configs/master/install.sh | /bin/bash
```

## 从本地仓库执行

```sh
zsh macos/bootstrap.sh
```

本地执行的日志默认保存在仓库根目录的 `bootstrap.log`。

第 17 步安装 FinderMenu：已安装时跳过，否则通过 `gh repo clone nowhere-man/FinderMenu` 下载到临时目录，编译并安装到 `~/Applications`，打开 Finder 扩展设置，然后清理临时目录。该仓库为私有仓库，使用前面步骤登录的 GitHub 账户下载；如菜单未出现，在设置中启用 `FinderMenuExtension`。
