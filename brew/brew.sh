#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
source_brewfile="$script_dir/.Brewfile"
zshrc="${ZDOTDIR:-$HOME}/.zshrc"
export HOMEBREW_NO_AUTO_UPDATE=true

if [[ -n "${HOMEBREW_BUNDLE_FILE_GLOBAL:-}" ]]; then
  target_brewfile="$HOMEBREW_BUNDLE_FILE_GLOBAL"
elif [[ -n "${XDG_CONFIG_HOME:-}" ]]; then
  target_brewfile="$XDG_CONFIG_HOME/homebrew/Brewfile"
elif [[ -f "$HOME/.homebrew/Brewfile" ]]; then
  target_brewfile="$HOME/.homebrew/Brewfile"
else
  target_brewfile="$HOME/.Brewfile"
fi

if ! command -v brew >/dev/null 2>&1; then
  print -u2 "Homebrew is not installed or not available in PATH."
  exit 1
fi

if [[ -f "$source_brewfile" ]]; then
  mkdir -p "${target_brewfile:h}"
  mv -f "$source_brewfile" "$target_brewfile"
elif [[ ! -f "$target_brewfile" ]]; then
  print -u2 "Brewfile not found: $source_brewfile"
  exit 1
fi

touch "$zshrc"

tmpfile=$(mktemp)
trap 'rm -f "$tmpfile"' EXIT

awk '
  /^[[:space:]]*(export[[:space:]]+)?HOMEBREW_NO_AUTO_UPDATE[[:space:]]*=/ {
    if (!seen++) {
      print "export HOMEBREW_NO_AUTO_UPDATE=true"
    }
    next
  }

  {
    print
  }

  END {
    if (!seen) {
      print "export HOMEBREW_NO_AUTO_UPDATE=true"
    }
  }
' "$zshrc" > "$tmpfile"

zsh -n "$tmpfile"
cp "$tmpfile" "$zshrc"

brew bundle --global
