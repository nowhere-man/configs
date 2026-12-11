#!/bin/bash

set -euo pipefail

case "$(uname -s)" in
  Darwin) platform=macos; shell=/bin/zsh ;;
  Linux)
    if [[ -r /etc/os-release ]]; then
      source /etc/os-release
    fi
    # Ubuntu keeps VERSION_ID at 26.04 across point releases.
    if [[ "${ID:-}" != ubuntu || "${VERSION:-}" != '26.04.1 LTS'* ]]; then
      echo 'This installer supports Ubuntu 26.04.1 LTS and macOS.' >&2
      exit 1
    fi
    platform=ubuntu
    shell=/bin/bash
    ;;
  *) echo 'Unsupported operating system.' >&2; exit 1 ;;
esac

if [[ "${BASH_SOURCE[0]:-}" ]]; then
  repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
  if [[ -f "$repo_dir/$platform/bootstrap.sh" ]]; then
    exec "$shell" "$repo_dir/$platform/bootstrap.sh" "$@"
  fi
fi

install_tmpdir="$(mktemp -d)"
trap 'rm -rf -- "$install_tmpdir"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "Downloading Configs into $install_tmpdir"
curl -fsSL https://codeload.github.com/nowhere-man/configs/tar.gz/refs/heads/master \
  -o "$install_tmpdir/configs.tar.gz"
mkdir "$install_tmpdir/repo"
tar -xzf "$install_tmpdir/configs.tar.gz" -C "$install_tmpdir/repo" --strip-components=1

log_file="${BOOTSTRAP_LOG_FILE:-/tmp/bootstrap.log}"
mkdir -p "$(dirname "$log_file")"
# Keep confirmations on the terminal when this installer is piped into Bash.
BOOTSTRAP_LOG_FILE="$log_file" /bin/bash "$install_tmpdir/repo/install.sh" "$@" < /dev/tty
