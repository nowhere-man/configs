#!/usr/bin/env bash
set -euo pipefail

config_file=/etc/systemd/journald.conf.d/retention.conf

sudo install -D -m 0644 /home/jack/Repos/journald-retention.conf "$config_file"
sudo systemctl restart systemd-journald.service

echo "[有效配置]"
systemd-analyze cat-config systemd/journald.conf | sed -n '/retention.conf/,$p'

echo
echo "[服务状态]"
systemctl is-active systemd-journald.service
journalctl --disk-usage
