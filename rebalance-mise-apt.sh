#!/usr/bin/env bash
set -euo pipefail

config="$HOME/.config/mise/conf.d/configs-ubuntu.toml"
backup="${config}.backup-$(date +%Y%m%d-%H%M%S)"

command -v mise >/dev/null
test -f "$config"

echo '[1/5] 使用 APT 安装 btop、jq、ffmpeg'
sudo apt-get install --yes btop jq ffmpeg

echo '[2/5] 备份 mise 配置'
cp --archive "$config" "$backup"
echo "备份：$backup"

echo '[3/5] 调整 mise 配置'
mise use --path "$config" \
  --remove btop --remove jq --remove ffmpeg \
  node@24 python@3.15 go@1.27 cmake@4.5

echo '[4/5] 删除 mise 中对应安装和可重建缓存'
mise uninstall --yes --all btop jq ffmpeg
mise cache clear
mise reshim
hash -r

echo '[5/5] 验证'
for tool in btop jq ffmpeg; do
  path="$(command -v "$tool")"
  case "$path" in
    /usr/bin/*|/bin/*) ;;
    *) echo "错误：$tool 仍未由 APT 接管：$path" >&2; exit 1 ;;
  esac
  printf '%-8s %s\n' "$tool" "$path"
done

echo
for tool in node python go cmake; do
  printf '%-8s ' "$tool"
  mise current "$tool"
done

echo
if mise ls --installed btop jq ffmpeg 2>/dev/null | grep -q .; then
  echo '错误：mise 中仍有 btop、jq 或 ffmpeg 残留。' >&2
  exit 1
fi
echo '完成：三项已由 APT 接管，mise 安装及缓存已清理。'
