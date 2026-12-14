#!/usr/bin/env bash
set -euo pipefail

rollback_unit=ufw-rollback
rollback_delay=5m

usage() {
  echo "用法: $0 {apply|confirm|rollback|status}"
}

require_tailscale() {
  ip link show tailscale0 >/dev/null 2>&1 || {
    echo "未找到 tailscale0，拒绝启用防火墙。" >&2
    exit 1
  }
}

case "${1:-}" in
  apply)
    require_tailscale
    sudo -v

    sudo ufw default deny incoming
    sudo ufw default allow outgoing
    sudo ufw allow in on tailscale0 to any port 22 proto tcp comment 'SSH via Tailscale'
    sudo ufw allow in on tailscale0 to any port 3389 proto tcp comment 'RDP TCP via Tailscale'

    sudo systemctl stop "$rollback_unit.timer" 2>/dev/null || true
    sudo systemctl reset-failed "$rollback_unit.service" 2>/dev/null || true
    sudo systemd-run --unit="$rollback_unit" --on-active="$rollback_delay" \
      /usr/sbin/ufw --force disable

    sudo ufw --force enable
    sudo ufw status verbose
    echo
    echo "请保持当前连接，并在另一个终端测试 SSH 和 RDP。"
    echo "成功后运行: $0 confirm"
    echo "若失联，UFW 将在 5 分钟后自动关闭。"
    ;;

  confirm)
    sudo systemctl stop "$rollback_unit.timer" 2>/dev/null || true
    sudo systemctl reset-failed "$rollback_unit.service" 2>/dev/null || true
    echo "已取消自动回滚；UFW 将保持启用。"
    sudo ufw status verbose
    ;;

  rollback)
    sudo systemctl stop "$rollback_unit.timer" 2>/dev/null || true
    sudo ufw disable
    echo "UFW 已关闭。"
    ;;

  status)
    echo "[UFW]"
    sudo ufw status verbose
    echo
    echo "[相关监听与连接]"
    ss -ntup | grep -E '(:22|:3389|:41641)\b' || true
    echo
    echo "[自动回滚]"
    systemctl status "$rollback_unit.timer" --no-pager 2>/dev/null || echo "未安排自动回滚。"
    ;;

  *)
    usage
    exit 2
    ;;
esac
