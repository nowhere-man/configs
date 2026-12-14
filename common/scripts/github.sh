#!/bin/zsh
# Create an ed25519 SSH key if needed, sign in to GitHub CLI and register the
# key with the account. Each stage is skipped when it is already done.
# Interactive: ssh-keygen asks for a passphrase and gh opens a browser login.

set -euo pipefail
# Keep the key files and ~/.ssh private.
umask 077
export GH_HOST=github.com

ssh_dir="$HOME/.ssh"
ssh_key_file="$ssh_dir/id_ed25519"

if [[ ! -d "$ssh_dir" ]]; then
  mkdir -p "$ssh_dir"
elif [[ "$(find "$ssh_dir" -prune -perm 0700)" != "$ssh_dir" ]]; then
  chmod 700 "$ssh_dir"
fi

if [[ ! -f "$ssh_key_file" ]]; then
  ssh-keygen -t ed25519 -f "$ssh_key_file" -C "$(git config --global user.email)"
else
  print -r -- 'SSH key already exists. Skipping generation.'
fi

# Regenerate a missing public key from the private key.
if [[ ! -s "$ssh_key_file.pub" ]]; then
  public_key="$(ssh-keygen -y -f "$ssh_key_file")"
  print -r -- "$public_key" > "$ssh_key_file.pub"
fi

if ! gh auth status --active --hostname github.com; then
  gh auth login --hostname github.com --git-protocol ssh --web --skip-ssh-key
fi

# Compare key type and material only; the trailing comment may differ.
github_username="$(gh api user --jq '.login')"
registered_keys="$(gh api "users/$github_username/keys" --paginate --jq '.[].key')"
key_material="$(awk '{print $1 " " $2}' "$ssh_key_file.pub")"
if print -r -- "$registered_keys" | awk '{print $1 " " $2}' | grep -xF "$key_material" >/dev/null; then
  print -r -- 'GitHub SSH key already registered. Skipping upload.'
else
  # Uploading a key needs a scope the default login does not grant.
  gh auth refresh --hostname github.com --scopes admin:public_key
  gh ssh-key add "$ssh_key_file.pub" --title "$(hostname -s)"
fi
