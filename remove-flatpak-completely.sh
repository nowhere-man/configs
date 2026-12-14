#!/usr/bin/env bash
set -euo pipefail

if (( EUID == 0 )); then
  echo "请以普通用户运行此脚本；脚本会在需要时调用 sudo。" >&2
  exit 1
fi

if ! command -v flatpak >/dev/null 2>&1; then
  echo "未找到 flatpak；无需执行卸载。" >&2
  exit 1
fi

if [[ -n "$(flatpak ps --columns=application 2>/dev/null)" ]]; then
  echo "仍有 Flatpak 应用正在运行，请全部关闭后重试：" >&2
  flatpak ps >&2
  exit 1
fi

echo "将永久删除："
echo "  - 当前用户和系统级的全部 Flatpak 应用、运行时与软件源"
echo "  - Flatpak 程序及自动安装且已不再需要的 APT 依赖"
echo "  - ~/.local/share/flatpak、~/.cache/flatpak、~/.config/flatpak"
echo "  - 已安装应用在 ~/.var/app 下的数据（包括 Firefox 与 VS Code 资料）"
echo
read -r -p '输入 DELETE-FLATPAK 确认：' confirmation
[[ "$confirmation" == "DELETE-FLATPAK" ]] || { echo "已取消。"; exit 1; }

sudo -v

if [[ -n "$(flatpak list --user --columns=ref)" ]]; then
  flatpak uninstall --user --all --delete-data -y
fi
if [[ -n "$(flatpak list --system --columns=ref)" ]]; then
  sudo flatpak uninstall --system --all --delete-data -y
fi

sudo apt-get purge -y flatpak
sudo apt-get autoremove --purge -y

rm -rf -- \
  "$HOME/.local/share/flatpak" \
  "$HOME/.cache/flatpak" \
  "$HOME/.config/flatpak" \
  "$HOME/.var/app"

sudo rm -rf -- /var/lib/flatpak /var/cache/flatpak /etc/flatpak
sudo find /var/tmp -maxdepth 1 -type d -name 'flatpak-cache-*' -exec rm -rf -- {} +

hash -r
if command -v flatpak >/dev/null 2>&1; then
  echo "清理完成，但 flatpak 命令仍然存在，请检查其来源：$(command -v flatpak)" >&2
  exit 1
fi

echo "Flatpak 应用、运行时、程序、缓存和当前用户配置已清除。"
