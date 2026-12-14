#!/usr/bin/env bash
set -euo pipefail

if (( EUID == 0 )); then
  echo "请以普通用户运行，脚本会在禁用打印服务时调用 sudo。" >&2
  exit 1
fi

evolution_units=(
  evolution-source-registry.service
  evolution-calendar-factory.service
  evolution-addressbook-factory.service
  evolution-user-prompter.service
)

printing_units=(
  cups.service
  cups.socket
  cups.path
  cups-browsed.service
)

mkdir -p "$HOME/.config/autostart"
printf '%s\n' \
  '[Desktop Entry]' \
  'Hidden=true' \
  > "$HOME/.config/autostart/org.gnome.Evolution-alarm-notify.desktop"

systemctl --user mask --now "${evolution_units[@]}"
pkill -f '^/usr/libexec/evolution-data-server/evolution-alarm-notify$' 2>/dev/null || true

sudo systemctl mask --now "${printing_units[@]}"

echo
echo '[Evolution]'
systemctl --user is-enabled "${evolution_units[@]}" || true
echo
echo '[Printing]'
systemctl is-enabled "${printing_units[@]}" || true
echo
echo 'Evolution 后台和打印服务已禁用。'
