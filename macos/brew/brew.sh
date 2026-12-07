#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
source_brewfile="$script_dir/.Brewfile"
export HOMEBREW_NO_AUTO_UPDATE=true
export HOMEBREW_NO_INSTALL_UPGRADE=1

if ! command -v brew >/dev/null 2>&1; then
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  else
    print -u2 "Homebrew is not installed or not available in PATH."
    exit 1
  fi
fi

if [[ ! -f "$source_brewfile" ]]; then
  print -u2 "Brewfile not found: $source_brewfile"
  exit 1
fi

if brew bundle check --no-upgrade --file="$source_brewfile" >/dev/null 2>&1; then
  print -r -- "All Brewfile dependencies are already installed. Skipping."
else
  brew bundle --no-upgrade --file="$source_brewfile" --verbose
fi
