#!/bin/bash
# Bootstrap entry point for a fresh machine. Run it either way:
#   - from a checkout: bash install.sh
#   - piped:           curl -fsSL .../install.sh | /bin/bash
# The piped form downloads the repository and re-runs this script from that
# checkout, so the platform bootstraps are always local files.

set -euo pipefail

script_dir=""
if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
  script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
fi
# The piped form has no checkout yet; its nested run performs this check.
if [[ -n "$script_dir" && -f "$script_dir/common/scripts/preflight.sh" ]]; then
  source "$script_dir/common/scripts/preflight.sh"
fi

case "$(uname -s)" in
  Darwin) platform=macos ;;
  Linux)
    if declare -F require_ubuntu >/dev/null; then
      require_ubuntu
    fi
    platform=ubuntu
    ;;
  *) echo 'Unsupported operating system.' >&2; exit 1 ;;
esac

if [[ -n "$script_dir" && -f "$script_dir/$platform/bootstrap.sh" ]]; then
  case "$platform" in
    macos) exec /bin/zsh "$script_dir/$platform/bootstrap.sh" "$@" ;;
    ubuntu) exec /bin/bash "$script_dir/$platform/bootstrap.sh" "$@" ;;
  esac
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
