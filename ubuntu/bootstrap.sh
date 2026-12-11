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
# Ubuntu Desktop provides the portal backend.
# Clang uses the host linker and libstdc++, which pulls in libc6-dev.
sudo apt-get install -y --no-install-recommends \
  curl git zsh flatpak binutils libstdc++-15-dev ghostty

flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
for app in org.mozilla.firefox com.visualstudio.code dev.zed.Zed; do
  if flatpak info --user "$app" >/dev/null || flatpak info --system "$app" >/dev/null; then
    continue
  fi
  if ! flatpak remote-info --user flathub "$app"; then
    if [[ "$app" == org.mozilla.firefox ]]; then
      echo 'Firefox Flatpak is required before removing Snap.' >&2
      exit 1
    fi
    echo "Skipping $app (unavailable from Flathub for this system)."
    continue
  fi
  flatpak install --user --noninteractive -y flathub "$app"
done

printf '\nSnap removal deletes all Snap apps, saved snapshots and ~/snap data for local users.\n'
read -r -p 'Remove Snap and block snapd installation through APT? [y/N] ' answer
if [[ "$answer" == [yY] ]]; then
  /bin/bash "$script_dir/remove-snap.sh"
else
  echo 'Skipping Snap removal.'
fi

/bin/zsh "$script_dir/configure.zsh"
