#!/bin/zsh

set -euo pipefail
umask 077
export GH_HOST=github.com

ssh_dir="$HOME/.ssh"
ssh_key_file="$ssh_dir/id_ed25519"

mkdir -p "$ssh_dir"
chmod 700 "$ssh_dir"
if [[ ! -f "$ssh_key_file" ]]; then
  ssh-keygen -t ed25519 -f "$ssh_key_file" -C "$(git config --global user.email)"
else
  print -r -- 'SSH key already exists. Skipping generation.'
fi
if [[ ! -f "$ssh_key_file.pub" ]]; then
  ssh-keygen -y -f "$ssh_key_file" > "$ssh_key_file.pub"
fi

if ! gh auth status --active --hostname github.com >/dev/null 2>&1; then
  gh auth login --hostname github.com --git-protocol ssh --web --skip-ssh-key
fi

github_username="$(gh api user --jq '.login')"
registered_keys="$(gh api "users/$github_username/keys" --paginate --jq '.[].key')"
key_material="$(awk '{print $1 " " $2}' "$ssh_key_file.pub")"
if print -r -- "$registered_keys" | awk '{print $1 " " $2}' | grep -xF "$key_material" >/dev/null; then
  print -r -- 'GitHub SSH key already registered. Skipping upload.'
else
  gh auth refresh --hostname github.com --scopes admin:public_key
  gh ssh-key add "$ssh_key_file.pub" --title "$(hostname -s)"
fi
