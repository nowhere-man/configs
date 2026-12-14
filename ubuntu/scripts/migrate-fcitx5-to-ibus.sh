#!/usr/bin/env bash
# 卸载 fcitx5，改用 IBus（libpinyin）输入中文。
# 默认英文模式；用 Shift 在 libpinyin 内切换中英文。
#
# 说明：libpinyin 自带的中英切换快捷键是 <Shift>，左右 Shift 都生效，
# 无法只限定左侧 Shift。切换发生在输入法引擎内部，不需要 keyd。

set -euo pipefail

say() { printf '\n==> %s\n' "$*"; }

if [[ ${EUID} -eq 0 ]]; then
  printf '请用普通用户运行，脚本内部会调用 sudo。\n' >&2
  exit 1
fi

case "${XDG_CURRENT_DESKTOP:-}" in
  *GNOME*) ;;
  *) printf '警告：当前似乎不是 GNOME 会话，gsettings 设置可能不生效。\n' >&2 ;;
esac

# ---- 1. 卸载 fcitx5 ----
say "卸载 fcitx5"
pkill -x fcitx5 2>/dev/null || true

mapfile -t fcitx_pkgs < <(
  dpkg-query -W -f='${Package}\t${db:Status-Abbrev}\n' 2>/dev/null |
    awk -F'\t' '$2 ~ /^ii/ && $1 ~ /^(lib)?fcitx5/ { print $1 }'
)

if ((${#fcitx_pkgs[@]} > 0)); then
  sudo apt-get purge -y "${fcitx_pkgs[@]}"
else
  say "未发现 fcitx5 包，跳过"
fi

rm -rf "$HOME/.config/fcitx5" "$HOME/.config/fcitx" \
       "$HOME/.local/share/fcitx5" "$HOME/.local/share/fcitx" \
       "$HOME/.cache/fcitx5" "$HOME/.cache/fcitx"
rm -f "$HOME/.config/autostart/org.fcitx.Fcitx5.desktop"

# ---- 2. 清理旧方案残留（Caps Lock -> F13 + keyd）----
say "清理旧方案残留"
if [[ -f /etc/keyd/default.conf ]] && grep -qx 'capslock = f13' /etc/keyd/default.conf; then
  sudo systemctl disable --now keyd 2>/dev/null || true
  sudo rm -f /etc/keyd/default.conf
  if dpkg -s keyd >/dev/null 2>&1; then
    sudo apt-get purge -y keyd
  fi
fi

cur_opts=$(gsettings get org.gnome.desktop.input-sources xkb-options)
if [[ $cur_opts == *fkeys:basic_13-24* ]]; then
  new_opts=$(printf '%s' "$cur_opts" |
    sed "s/, *'fkeys:basic_13-24'//; s/'fkeys:basic_13-24', *//")
  gsettings set org.gnome.desktop.input-sources xkb-options "$new_opts"
fi
gsettings reset org.gnome.desktop.wm.keybindings switch-input-source
gsettings reset org.gnome.desktop.wm.keybindings switch-input-source-backward

# ---- 3. 安装 ----
say "安装 ibus-libpinyin（不安装推荐包）"
sudo apt-get install -y --no-install-recommends ibus ibus-libpinyin

# ---- 4. IBus / libpinyin 配置 ----
say "配置输入源与中英文切换"
PINYIN=com.github.libpinyin.ibus-libpinyin.libpinyin

# 只保留 libpinyin 一个输入源
gsettings set org.gnome.desktop.input-sources sources "[('ibus', 'libpinyin')]"
gsettings reset org.gnome.desktop.input-sources mru-sources
gsettings set org.gnome.desktop.input-sources current 0 2>/dev/null || true

gsettings set "$PINYIN" init-chinese false       # 默认英文模式
gsettings set "$PINYIN" english-input-mode true  # 允许英文模式
gsettings set "$PINYIN" main-switch "'<Shift>'"  # 中英文切换快捷键

say "完成"
printf '输入源：%s\n' "$(gsettings get org.gnome.desktop.input-sources sources)"
printf '默认中文模式：%s\n' "$(gsettings get "$PINYIN" init-chinese)"
printf '中英切换键：%s\n' "$(gsettings get "$PINYIN" main-switch)"
printf '\n建议注销重新登录，让 ibus 重新扫描新引擎。\n'