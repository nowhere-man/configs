#!/bin/bash

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
if [[ "$(uname -s)" != Linux || ! -r /etc/os-release ]]; then
  echo 'This bootstrap requires Ubuntu 26.04.1 LTS.' >&2
  exit 1
fi
source /etc/os-release
# Ubuntu keeps VERSION_ID at 26.04 across point releases.
if [[ "${ID:-}" != ubuntu || "${VERSION:-}" != '26.04.1 LTS'* ]]; then
  echo 'This bootstrap requires Ubuntu 26.04.1 LTS.' >&2
  exit 1
fi
if [[ "$EUID" == 0 || ! -t 0 ]]; then
  echo 'Run as your normal user in an interactive terminal.' >&2
  exit 1
fi

log_file="${BOOTSTRAP_LOG_FILE:-$script_dir/../bootstrap.log}"
mkdir -p -- "$(dirname -- "$log_file")"
: >> "$log_file"
exec > >(tee -a "$log_file") 2>&1
trap 'echo "Bootstrap failed at line $LINENO (exit $?)." >&2' ERR

hostname=Ubuntu-2604
echo "Setting hostname to $hostname."
if [[ ! -e /etc/hosts.configs.bak ]]; then
  sudo cp -p -- /etc/hosts /etc/hosts.configs.bak
fi
sudo sed -E -i "s/^([[:space:]]*127\.0\.1\.1[[:space:]]+).*/\1$hostname/" /etc/hosts
sudo hostnamectl set-hostname "$hostname"

echo 'Switching Ubuntu APT repositories to Aliyun.'
archive_pattern='https?://([[:alnum:]-]+\.)?(archive|security)\.ubuntu\.com/ubuntu(/?[[:space:]]|/?$)'
ports_pattern='https?://ports\.ubuntu\.com/ubuntu-ports(/?[[:space:]]|/?$)'
source_pattern='^[[:space:]]*(URIs:|deb(-src)?[[:space:]])'
for source_file in /etc/apt/sources.list.d/ubuntu.sources /etc/apt/sources.list; do
  [[ -f "$source_file" ]] || continue
  if ! grep -Eq "$source_pattern.*($archive_pattern|$ports_pattern)" "$source_file"; then
    continue
  fi
  if [[ ! -e "$source_file.bak" ]]; then
    sudo cp -p -- "$source_file" "$source_file.bak"
  fi
  sudo sed -E -i "/$source_pattern/ {
    s@$archive_pattern@https://mirrors.aliyun.com/ubuntu\3@g
    s@$ports_pattern@https://mirrors.aliyun.com/ubuntu-ports\1@g
  }" "$source_file"
done

sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  curl git zsh ghostty \
  build-essential clang clangd clang-format clang-tidy \
  lld lldb libclang-dev gdb pkg-config \
  btop jq ffmpeg

/bin/bash "$script_dir/remove-flatpak.sh"

printf '\nSnap removal deletes all Snap apps, saved snapshots and ~/snap data for local users.\n'
read -r -p 'Remove Snap and block snapd installation through APT? [y/N] ' answer
if [[ "$answer" == [yY] ]]; then
  /bin/bash "$script_dir/remove-snap.sh"
else
  echo 'Skipping Snap removal.'
fi

/bin/zsh "$script_dir/configure.zsh"
