#!/bin/bash
# Standalone Ubuntu cleanup: package caches, rotated logs and language
# toolchain caches. Everything removed here is regenerated on demand; user data
# and Flatpak/Snap app state are left alone, and the trash is only emptied when
# the prompt is answered. Not part of bootstrap.sh.

set -uo pipefail

log() { printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

if [[ -z "${HOME:-}" || ! -d "$HOME" ]]; then
  log 'HOME is not set or missing.'
  exit 1
fi

# Ask for the sudo password once; the later calls reuse the credential.
sudo -v || { log 'sudo is required for the system-wide caches.'; exit 1; }

avail_kb() { df -Pk "$HOME" | awk 'NR == 2 { print $4 }'; }
before="$(avail_kb)"

log 'APT: clear the package cache and remove unused packages'
sudo apt-get clean
sudo apt-get autoclean
sudo apt-get autoremove --purge -y

# 'apt remove' leaves the package's configuration files behind.
log 'APT: purge leftover configuration of removed packages'
leftover="$(dpkg -l | awk '/^rc/ { print $2 }')"
if [[ -n "$leftover" ]]; then
  sudo apt-get purge -y $leftover
fi

# journalctl refuses to mix these two options, so vacuum in two passes.
log 'journald: keep 7 days, then cap at 200 MB'
sudo journalctl --vacuum-time=7d
sudo journalctl --vacuum-size=200M

# The Flatpak repository and per-app data are not caches; only unused runtimes go.
if have flatpak; then
  log 'Flatpak: remove unused runtimes'
  flatpak uninstall --unused -y
  sudo flatpak --system uninstall --unused -y
fi

# snapd keeps disabled revisions of updated snaps; the bootstrap purges snapd
# entirely, so this only runs on machines that still have it.
if have snap; then
  log 'Snap: remove disabled revisions from earlier updates'
  snap list --all 2>/dev/null | awk '/disabled/ { print $1, $3 }' |
    while read -r name revision; do
      sudo snap remove "$name" --revision="$revision" < /dev/null
    done
fi

# Crash reports accumulate without a size limit.
if [[ -d /var/crash ]]; then
  log 'System: remove crash reports'
  sudo find /var/crash -mindepth 1 -delete
fi

# Leftover mktemp directories and old logs; anything recent stays for diagnosis.
log 'System: remove /tmp entries older than 7 days'
sudo find /tmp -mindepth 1 -mtime +7 -exec rm -rf -- {} + 2>/dev/null

# Stopped containers, unused images and the build cache. Volumes are kept, so
# database data from the compose files in this repository survives.
if have docker && docker info >/dev/null 2>&1; then
  log 'Docker: remove stopped containers, unused images and build cache'
  docker system prune -a -f
fi

# Shell, editor and tool caches rebuild themselves; the p10k instant prompt
# and zsh completion caches also live here and regenerate on the next shell.
log 'User: clear ~/.cache'
rm -rf -- "$HOME/.cache"/* "$HOME/.cache"/.[!.]*

# The AI CLI status lines cache their footer for a few seconds and write one
# small file per conversation, which otherwise stays behind forever.
log 'Statusline: remove footer caches older than a day'
for dir in "${TMPDIR:-/tmp}"/agy-footer-"$UID" "${TMPDIR:-/tmp}"/grok-footer-"$UID" \
           /tmp/agy-footer-"$UID" /tmp/grok-footer-"$UID"; do
  [[ -d $dir ]] || continue
  find "$dir" -mindepth 1 -type f -mtime +0 -delete 2>/dev/null
done

# Cargo re-extracts sources and re-clones git dependencies on the next build.
if [[ -d "$HOME/.cargo" ]]; then
  log 'Rust: drop registry and git download caches'
  rm -rf -- "$HOME/.cargo/registry/cache" "$HOME/.cargo/registry/src" \
    "$HOME/.cargo/git/checkouts" "$HOME/.cargo/git/db"
fi

if have go; then
  log 'Go: clear build and module caches'
  go clean -cache
  go clean -modcache
fi

if have uv; then
  log 'uv: clear cache'
  uv cache clean
fi

if have mise; then
  log 'Mise: clear cache, then remove versions no longer configured'
  mise cache clear
  # Every 'latest' upgrade in mise/mise.toml leaves the previous version installed.
  mise prune
  rm -rf -- "${MISE_DATA_DIR:-$HOME/.local/share/mise}/downloads"
fi

if have npm; then
  log 'npm: clear cache'
  npm cache clean --force
fi

# 'Lazy clean' drops plugin checkouts that left the config; logs are safe to drop.
if have nvim; then
  log 'Neovim: remove plugins no longer in the configuration'
  timeout 120 nvim --headless "+Lazy! clean" +qa || log 'WARNING: Lazy clean failed.'
  rm -rf -- "${XDG_STATE_HOME:-$HOME/.local/state}/nvim/log"
fi

# The trash holds user data, so it is only emptied on request, and only when a
# terminal is attached to answer the question.
if [[ -d "$HOME/.local/share/Trash/files" ]]; then
  if [[ -t 0 ]]; then
    printf 'Empty the trash in ~/.local/share/Trash? [y/N] '
    if read -r answer && [[ "$answer" == [yY] ]]; then
      log 'Trash: empty'
      find "$HOME/.local/share/Trash/files" -mindepth 1 -delete
      find "$HOME/.local/share/Trash/info" -mindepth 1 -delete 2>/dev/null
    fi
  else
    log 'Trash: skipped, rerun in a terminal to empty it.'
  fi
fi

after="$(avail_kb)"
log "Done. $(( (after - before) / 1024 )) MB freed on the filesystem holding $HOME."
