#!/bin/bash

set -euo pipefail

install_tmpdir="$(mktemp -d)"
trap 'rm -rf -- "$install_tmpdir"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "Downloading Configs into $install_tmpdir"
curl -fsSL https://codeload.github.com/nowhere-man/configs/tar.gz/refs/heads/master \
  -o "$install_tmpdir/configs.tar.gz"
mkdir "$install_tmpdir/repo"
tar -xzf "$install_tmpdir/configs.tar.gz" -C "$install_tmpdir/repo" --strip-components=1

log_file="${BOOTSTRAP_LOG_FILE:-$HOME/Library/Logs/Configs/bootstrap.log}"
mkdir -p "$(dirname "$log_file")"
# Keep manual confirmations on the terminal when this installer is piped into Bash.
BOOTSTRAP_LOG_FILE="$log_file" /bin/zsh "$install_tmpdir/repo/macos/bootstrap.sh" "$@" < /dev/tty
