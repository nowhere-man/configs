#!/bin/zsh

set -e

## git
git config --global user.name "nowhere-man"
git config --global user.email "jack.strider@outlook.com"

git config --global init.defaultBranch main
git config --global push.autoSetupRemote true

git config --global core.pager delta
git config --global interactive.diffFilter 'delta --color-only'
git config --global delta.navigate true
git config --global delta.dark true
git config --global delta.side-by-side true
git config --global delta.line-numbers true
git config --global merge.conflictStyle zdiff3
