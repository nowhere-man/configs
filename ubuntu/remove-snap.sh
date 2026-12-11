#!/bin/bash

set -euo pipefail

if command -v snap >/dev/null; then
  while true; do
    # snap list exits successfully with a message on stderr when no snaps remain.
    installed="$(LC_ALL=C snap list)"
    pending="$(awk 'NR > 1 { print $1 }' <<< "$installed")"
    [[ -n "$pending" ]] || break

    # Remove dependents before bases and content providers. Retry after each pass.
    removed=false
    while IFS= read -r name; do
      if sudo snap remove --purge "$name"; then
        removed=true
      fi
    done <<< "$pending"
    if [[ "$removed" == false ]]; then
      echo 'Some snaps could not be removed. Resolve the errors above and rerun bootstrap.' >&2
      exit 1
    fi
  done
fi

sudo apt-get purge -y snapd
sudo install -m 0644 "$(dirname -- "$0")/nosnap.pref" /etc/apt/preferences.d/configs-nosnap

# Check mounts before deleting any leftovers, including mounts in user homes.
mounts="$(findmnt --raw --noheadings --output TARGET)"
if [[ "$mounts" =~ (^|$'\n')(/snap|/var/snap|/var/lib/snapd)(/|$'\n'|$) ]]; then
  echo 'Snap mounts remain. Reboot and rerun bootstrap to finish cleanup.' >&2
  exit 1
fi
sudo rm -rf --one-file-system -- /snap /var/snap /var/lib/snapd /var/cache/snapd
homes="$(getent -s files passwd)"
while IFS=: read -r _ _ uid _ _ home _; do
  if [[ "$home" == /root || "$home" == "$HOME" || ( "$uid" -ge 1000 && "$uid" -ne 65534 && "$home" == /* && "$home" != / ) ]]; then
    if mountpoint -q -- "$home/snap"; then
      echo "Unmount $home/snap and rerun bootstrap." >&2
      exit 1
    fi
    sudo rm -rf --one-file-system -- "$home/snap"
  fi
done <<< "$homes"
