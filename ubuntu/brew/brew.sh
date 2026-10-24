#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
source_brewfile="$script_dir/.Brewfile"
export HOMEBREW_NO_AUTO_UPDATE=true

if ! command -v brew >/dev/null 2>&1; then
  if [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
    eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
  elif [[ -x "$HOME/.linuxbrew/bin/brew" ]]; then
    eval "$("$HOME/.linuxbrew/bin/brew" shellenv)"
  else
    print -u2 "Homebrew is not installed or not available in PATH."
    exit 1
  fi
fi

if [[ ! -f "$source_brewfile" ]]; then
  print -u2 "Brewfile not found: $source_brewfile"
  exit 1
fi

brew bundle --file="$source_brewfile" --verbose
