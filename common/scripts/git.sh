#!/bin/zsh
# Apply the global Git configuration. Both bootstraps offer GitHub setup separately.

set -e

# Identity is only a default: keep whatever is already configured.
if ! git config --global --get user.name >/dev/null; then
  git config --global user.name "nowhere-man"
fi
if ! git config --global --get user.email >/dev/null; then
  git config --global user.email "jack.strider@outlook.com"
fi

# set_git_config KEY VALUE: write a global setting only when it differs.
set_git_config() {
  if [[ "$(git config --global --get "$1" 2>/dev/null)" != "$2" ]]; then
    git config --global "$1" "$2"
  fi
}

set_git_config init.defaultBranch master
set_git_config push.autoSetupRemote true
set_git_config core.pager delta
set_git_config interactive.diffFilter 'delta --color-only'
set_git_config delta.navigate true
set_git_config delta.dark true
set_git_config delta.side-by-side true
set_git_config delta.line-numbers true
set_git_config merge.conflictStyle zdiff3

if [[ "${1:-}" != --skip-github ]]; then
  zsh "${0:A:h}/github.sh"
fi
