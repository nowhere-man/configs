#!/usr/bin/env bash
set -euo pipefail

new_hostname=ubuntu-2604
backup="/etc/hosts.backup-$(date +%Y%m%d-%H%M%S)"

grep -qE '^[[:space:]]*127\.0\.1\.1[[:space:]]+' /etc/hosts

sudo cp --archive /etc/hosts "$backup"
sudo sed -i -E "s/^([[:space:]]*127\.0\.1\.1[[:space:]]+).*/\1${new_hostname}/" /etc/hosts
sudo hostnamectl set-hostname "$new_hostname"

echo "hostname：$(hostname)"
grep -E '^[[:space:]]*127\.0\.1\.1[[:space:]]+' /etc/hosts
echo "hosts 备份：$backup"
echo '修改完成，无需立即重启。'
