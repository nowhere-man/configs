#!/bin/zsh
# User-level half of the Ubuntu bootstrap: Mise tools, Git/GitHub, Zsh, fonts,
# application settings, GNOME settings, the login shell and optional Tailscale
# access. Called by bootstrap.sh after the APT packages (zsh, curl, jq, ...)
# exist; only the optional Tailscale step asks for sudo.

set -euo pipefail

script_dir="${0:A:h}"
common_dir="${script_dir:h}/common"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
fonts_dir="${XDG_DATA_HOME:-$HOME/.local/share}/fonts"
omz_dir="$HOME/.oh-my-zsh"
custom_dir="${ZSH_CUSTOM:-$omz_dir/custom}"
installer_tmpdir=""
trap 'if [[ -n "$installer_tmpdir" ]]; then rm -rf -- "$installer_tmpdir"; fi' EXIT

source "$common_dir/scripts/lib.sh"

# run_cmd COMMAND [ARG...]: log a state-changing command, then run it.
run_cmd() {
  log_info "ACTION: ${(q)@}"
  "$@"
}

source "$common_dir/scripts/bootstrap.zsh"

prepare_temp_dir() {
  if [[ -z "$installer_tmpdir" ]]; then
    installer_tmpdir="$(mktemp -d)"
  fi
}

install_mise_tools() {
  local mise_config="$config_dir/mise/conf.d/configs-ubuntu.toml"
  if ! command -v mise >/dev/null; then
    prepare_temp_dir
    run_cmd curl -fsSL https://mise.run -o "$installer_tmpdir/mise.sh"
    run_cmd env MISE_INSTALL_PATH="$HOME/.local/bin/mise" /bin/sh "$installer_tmpdir/mise.sh"
  fi
  # Run from home so project-specific tools are not installed.
  copy_file "$script_dir/mise/mise.toml" "$mise_config"
  cd -- "$HOME"
  run_cmd mise install || log_info 'WARNING: Some Mise tools failed to install. Run mise install to retry.'
}

configure_shell() {
  install_oh_my_zsh
  install_themes
  install_plugins
  run_cmd zsh -n "$script_dir/.zshrc"
  copy_file "$script_dir/.zshrc" "${ZDOTDIR:-$HOME}/.zshrc"
  if [[ ! -d "$HOME/Repos" ]]; then
    run_cmd mkdir -p -- "$HOME/Repos"
  fi
}

ensure_executable() {
  if [[ ! -x "$1" ]]; then
    run_cmd chmod +x -- "$1"
  fi
}

install_fonts() {
  run_cmd zsh "$common_dir/scripts/fonts.sh" "$fonts_dir"
  # Without -f, fc-cache rebuilds only the caches that are out of date.
  run_cmd fc-cache "$fonts_dir"
}

configure_firefox() {
  local base profile found=false
  for base in "$config_dir/mozilla/firefox" "$HOME/.mozilla/firefox"; do
    [[ -d "$base" ]] || continue
    for profile in "$base"/*.default-release(N/); do
      copy_file "$script_dir/firefox/user.js" "$profile/user.js"
      found=true
    done
  done
  if [[ "$found" == false ]]; then
    log_info 'No Firefox default-release profile found; skipping user.js.'
  fi
}

configure_apps() {
  local tool env_file="$config_dir/environment.d/dirs.conf"
  local env_content=$'COPILOT_HOME=$HOME/.cache/copilot\nDOTNET_CLI_HOME=$HOME/.cache/dotnet'
  create_agent_directories
  copy_file "$script_dir/ghostty/config" "$config_dir/ghostty/config"
  copy_file "$script_dir/vscode/keybindings.json" "$config_dir/Code/User/keybindings.json"
  copy_file "$script_dir/zed/keymap.json" "$config_dir/zed/keymap.json"
  if ! printf '%s\n' "$env_content" | cmp -s -- - "$env_file"; then
    run_cmd mkdir -p -- "${env_file:h}"
    printf '%s\n' "$env_content" > "$env_file"
  fi
  configure_firefox
  # Zed is not installed here; its settings are ready for when it is.
  for tool in btop ccstatusline lazygit nvim tmux yazi zed; do
    copy_config_dir "$common_dir/.config/$tool" "$config_dir/$tool"
  done
}

configure_statuslines() {
  local codex_dir="${CODEX_HOME:-$HOME/.codex}"
  local agy_dir="$HOME/.gemini/antigravity-cli"

  copy_file "$common_dir/.codex/statusline-mcp.sh" "$codex_dir/statusline-mcp.sh"
  copy_file "$common_dir/.grok/statusline.sh" "$HOME/.grok/statusline.sh"
  copy_file "$common_dir/.gemini/antigravity-cli/statusline.sh" "$agy_dir/statusline.sh"
  ensure_executable "$codex_dir/statusline-mcp.sh"
  ensure_executable "$HOME/.grok/statusline.sh"
  ensure_executable "$agy_dir/statusline.sh"
}

configure_gnome() {
  local alarm_entry="$config_dir/autostart/org.gnome.Evolution-alarm-notify.desktop"
  local unit load_state

  run_cmd bash "$script_dir/gnome-settings.sh"

  # Take effect at the next login without stopping services in this session.
  for unit in org.gnome.SettingsDaemon.PrintNotifications.service \
    org.gnome.SettingsDaemon.Smartcard.service; do
    if ! load_state="$(systemctl --user show --property=LoadState --value "$unit")" &&
       [[ "$load_state" != not-found ]]; then
      return 1
    fi
    if [[ "$load_state" != not-found && "$load_state" != masked ]]; then
      run_cmd systemctl --user mask "$unit"
    fi
  done

  if ! grep -qx 'Hidden=true' "$alarm_entry" 2>/dev/null; then
    mkdir -p -- "${alarm_entry:h}"
    printf '%s\n' '[Desktop Entry]' 'Hidden=true' > "$alarm_entry"
  fi
  for unit in evolution-source-registry.service evolution-calendar-factory.service \
    evolution-addressbook-factory.service evolution-user-prompter.service; do
    if ! load_state="$(systemctl --user show --property=LoadState --value "$unit")" &&
       [[ "$load_state" != not-found ]]; then
      return 1
    fi
    if [[ "$load_state" == not-found ]]; then
      continue
    elif [[ "$load_state" != masked ]]; then
      run_cmd systemctl --user mask --now "$unit"
    elif systemctl --user is-active --quiet "$unit"; then
      run_cmd systemctl --user stop "$unit"
    fi
  done
  if pgrep -f '^/usr/libexec/evolution-data-server/evolution-alarm-notify$' >/dev/null; then
    pkill -f '^/usr/libexec/evolution-data-server/evolution-alarm-notify$' || true
  fi
}

configure_login_shell() {
  local account account_entry
  account="$(id -un)"
  account_entry="$(getent passwd "$account")"
  if [[ "${account_entry##*:}" != /usr/bin/zsh ]]; then
    run_cmd chsh -s /usr/bin/zsh "$account"
  fi
}

tailscale_ready() {
  command -v tailscale >/dev/null || return 1
  [[ "$(tailscale status --json 2>/dev/null | jq -r '.BackendState // empty' || true)" == Running ]]
}

configure_tailscale() {
  local state
  if ! command -v tailscale >/dev/null; then
    prepare_temp_dir
    run_cmd curl -fsSL https://tailscale.com/install.sh -o "$installer_tmpdir/tailscale-install.sh" || return 1
    run_cmd sudo /bin/sh "$installer_tmpdir/tailscale-install.sh" || return 1
  fi
  run_cmd sudo systemctl enable --now tailscaled || return 1
  state="$(tailscale status --json 2>/dev/null | jq -r '.BackendState // empty' || true)"
  # Stopped means signed in but brought down with 'tailscale down'; it only needs up.
  case "$state" in
    Stopped) run_cmd sudo tailscale up ;;
    *) run_cmd sudo tailscale login && run_cmd sudo tailscale up ;;
  esac
}

# 'step' is global so the trap can name the failing step.
step='initialize user configuration'
trap 'log_info "FAILED $step (exit $?)" >&2' ZERR
export PATH="$HOME/.local/bin:$PATH"

## 1. Install tools before using GitHub CLI or the language servers.
run_step 'Install Mise tools' install_mise_tools
run_step 'Configure Git' zsh "$common_dir/scripts/git.sh" --skip-github

## 2. Prepare shell dependencies before deploying .zshrc.
run_step 'Configure Zsh' configure_shell
run_step 'Install fonts' install_fonts

## 3. Deploy application configuration and statuslines.
run_step 'Deploy application settings' configure_apps
run_step 'Deploy statuslines' configure_statuslines

## 4. Apply desktop settings to the active user session, then set the login shell.
case "${XDG_CURRENT_DESKTOP:-}" in
  *GNOME*) run_step 'Configure GNOME settings' configure_gnome ;;
  *) log_info 'Skipping GNOME settings outside a GNOME session.' ;;
esac
run_step 'Set login shell' configure_login_shell

## 5. GitHub and Tailscale access are optional; configured hosts are not asked again.
if ! MISE_AUTO_INSTALL=false mise exec -- gh auth status --active --hostname github.com >/dev/null 2>&1; then
  if read -r 'answer?Set up GitHub SSH access? [y/N] ' && [[ "$answer" == [yY] ]]; then
    MISE_AUTO_INSTALL=false mise exec -- zsh "$common_dir/scripts/github.sh" ||
      log_info 'WARNING: GitHub SSH setup failed. Continuing bootstrap.'
  fi
fi

if ! tailscale_ready; then
  if read -r 'answer?Set up Tailscale remote access? [y/N] ' && [[ "$answer" == [yY] ]]; then
    configure_tailscale ||
      log_info 'WARNING: Tailscale setup failed. Continuing bootstrap.'
  fi
fi
