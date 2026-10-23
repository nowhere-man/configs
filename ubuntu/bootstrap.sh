#!/usr/bin/env bash

set -euo pipefail
shopt -s globstar dotglob nullglob

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="${script_dir%/*}"
zshrc="${ZDOTDIR:-$HOME}/.zshrc"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
local_prefix="$HOME/.local"
local_bin="$local_prefix/bin"
fonts_dir="${XDG_DATA_HOME:-$HOME/.local/share}/fonts"
omz_dir="$HOME/.oh-my-zsh"
custom_dir="${ZSH_CUSTOM:-$omz_dir/custom}"
log_file="$repo_dir/bootstrap.log"
work_dir=""
current_step=""
step_running=false
bootstrap_completed=false
total_steps=14

export PATH="$local_bin:$PATH"

# Append stdout/stderr to the log while displaying them in the terminal.
exec > >(tee -a "$log_file") 2>&1

log_info() {
  printf '[%s] [INFO] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

run_cmd() {
  local command_text
  printf -v command_text '%q ' "$@"
  log_info "ACTION: $command_text"
  "$@"
}

on_exit() {
  local exit_code=$?
  trap - EXIT
  set +e
  if [[ "$step_running" == true ]]; then
    log_info "STEP $current_step FAILED (exit code: $exit_code). No later steps were executed."
  fi
  if [[ -n "$work_dir" ]]; then
    log_info "ACTION: Remove temporary installer directory: $work_dir"
    rm -rf -- "$work_dir"
  fi
  if [[ "$bootstrap_completed" == true ]]; then
    log_info "BOOTSTRAP SUCCESS"
  else
    log_info "BOOTSTRAP STOPPED (exit code: $exit_code)"
  fi
  exit "$exit_code"
}

trap on_exit EXIT
trap 'log_info "Interrupted by user."; exit 130' INT
trap 'log_info "Received termination signal."; exit 143' TERM

confirm_step() {
  local step_number="$1" answer=""
  while true; do
    if [[ "$step_number" == "$total_steps" ]]; then
      log_info "All steps have succeeded. Enter y to confirm completion, or n/q to stop."
    else
      log_info "Step $step_number has succeeded. Enter y to continue, or n/q to stop."
    fi
    if ! IFS= read -r answer; then
      log_info "Confirmation input ended. Stopping."
      exit 1
    fi
    case "$answer" in
      y|Y) log_info "Step $step_number confirmed by user."; return ;;
      n|N|q|Q) log_info "User stopped after step $step_number."; exit 0 ;;
      *) log_info "Confirmation not accepted. Enter y, n, or q." ;;
    esac
  done
}

run_step() {
  local step_number="$1" step_name="$2"
  shift 2
  current_step="$step_number: $step_name"
  step_running=true
  log_info "STEP $current_step START"
  "$@"
  log_info "STEP $current_step SUCCESS (exit code: 0)"
  step_running=false
  confirm_step "$step_number"
}

copy_file() {
  local source_file="$1" target_file="$2"
  run_cmd mkdir -p -- "${target_file%/*}"
  if [[ -e "$target_file" ]]; then
    run_cmd cp -p -- "$target_file" "$target_file.bak"
  fi
  run_cmd cp -p -- "$source_file" "$target_file"
}

copy_config_dir() {
  local source_dir="$1" target_dir="$2" source_file relative_path
  if [[ ! -d "$source_dir" ]]; then
    log_info "Missing source directory: $source_dir"
    return 1
  fi
  for source_file in "$source_dir"/**/*; do
    [[ -f "$source_file" ]] || continue
    [[ "${source_file##*/}" == .DS_Store ]] && continue
    relative_path="${source_file#"$source_dir"/}"
    copy_file "$source_file" "$target_dir/$relative_path"
    if [[ "$source_file" == *.sh ]]; then
      run_cmd chmod +x -- "$target_dir/$relative_path"
    fi
  done
}

download_installer() {
  local name="$1" url="$2"
  if [[ -z "$work_dir" ]]; then
    log_info "ACTION: Create temporary installer directory"
    work_dir="$(mktemp -d)"
    printf '%s\n' "$work_dir"
  fi
  run_cmd curl -fsSL "$url" -o "$work_dir/$name.sh"
}

clone_if_missing() {
  local repository="$1" target_dir="$2"
  if [[ -d "$target_dir/.git" ]]; then
    log_info "Already installed; keep existing checkout: $target_dir"
    return
  fi
  run_cmd mkdir -p -- "${target_dir%/*}"
  run_cmd git clone --depth=1 "$repository" "$target_dir"
}

install_system_packages() {
  run_cmd sudo apt-get update
  run_cmd sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y software-properties-common
  if [[ "${ID:-}" == "ubuntu" ]] || [[ "${ID_LIKE:-}" == *"ubuntu"* ]]; then
    run_cmd sudo add-apt-repository -y universe || true
    run_cmd sudo apt-get update
  fi
  run_cmd sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y \
    curl git zsh unzip fontconfig \
    jq ripgrep fd-find fzf zoxide bat btop gh \
    ghostty eza git-delta yazi
  run_cmd mkdir -p -- "$local_bin"
  # Debian/Ubuntu derivatives call these binaries fdfind and batcat.
  [[ -x /usr/bin/fdfind ]] && run_cmd ln -sfn /usr/bin/fdfind "$local_bin/fd"
  [[ -x /usr/bin/batcat ]] && run_cmd ln -sfn /usr/bin/batcat "$local_bin/bat"
}

install_oh_my_zsh() {
  if [[ -f "$omz_dir/oh-my-zsh.sh" ]]; then
    log_info "Oh My Zsh already installed: $omz_dir"
  else
    download_installer oh-my-zsh https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh
    run_cmd env ZSH="$omz_dir" RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
      sh "$work_dir/oh-my-zsh.sh" --unattended
  fi
  # Ubuntu normally starts with Bash; use Zsh for subsequent login sessions.
  if [[ "${SHELL:-}" != "$(command -v zsh)" ]]; then
    run_cmd chsh -s "$(command -v zsh)"
  fi
}

install_themes() {
  clone_if_missing https://github.com/romkatv/powerlevel10k.git "$custom_dir/themes/powerlevel10k"
}

install_plugins() {
  clone_if_missing https://github.com/zsh-users/zsh-autosuggestions.git "$custom_dir/plugins/zsh-autosuggestions"
  clone_if_missing https://github.com/zsh-users/zsh-syntax-highlighting.git "$custom_dir/plugins/zsh-syntax-highlighting"
  clone_if_missing https://github.com/zsh-users/zsh-completions.git "$custom_dir/plugins/zsh-completions"
}

install_fonts() {
  run_cmd env BOOTSTRAP_FONTS_DIR="$fonts_dir" zsh -x "$repo_dir/scripts/fonts.sh"
  run_cmd fc-cache -f "$fonts_dir"
}

replace_zshrc() {
  run_cmd zsh -n "$script_dir/.zshrc"
  copy_file "$script_dir/.zshrc" "$zshrc"
}

install_claude() {
  download_installer claude https://claude.ai/install.sh
  run_cmd bash "$work_dir/claude.sh" stable
  copy_config_dir "$repo_dir/.claude" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

install_codex() {
  download_installer codex https://chatgpt.com/codex/install.sh
  run_cmd sh "$work_dir/codex.sh"
  copy_config_dir "$repo_dir/.codex" "${CODEX_HOME:-$HOME/.codex}"
}

install_antigravity() {
  download_installer antigravity https://antigravity.google/cli/install.sh
  run_cmd bash "$work_dir/antigravity.sh"
  copy_config_dir "$repo_dir/.gemini/antigravity-cli" "$HOME/.gemini/antigravity-cli"
}

configure_cli_tools() {
  copy_config_dir "$repo_dir/.config" "$config_dir"
  run_cmd mkdir -p -- "$HOME/Repos" "$HOME/Documents/ClaudeCode/Plans"
}

configure_ghostty() {
  copy_file "$repo_dir/ghostty/.config.ghostty" "$config_dir/ghostty/config.ghostty"
  run_cmd sed -i '/^macos-/d; s/^keybind = super+/keybind = ctrl+shift+/' "$config_dir/ghostty/config.ghostty"
  # Older distro releases use the filename "config".
  if [[ -e "$config_dir/ghostty/config" ]]; then
    run_cmd cp -p -- "$config_dir/ghostty/config" "$config_dir/ghostty/config.bak"
  fi
  run_cmd ln -sfn config.ghostty "$config_dir/ghostty/config"
}

install_editors() {
  download_installer zed https://zed.dev/install.sh
  run_cmd bash "$work_dir/zed.sh"
  copy_file "$repo_dir/zed/settings.json" "$config_dir/zed/settings.json"
}

load_zshrc() {
  log_info "ACTION: Load $zshrc in an interactive child Zsh."
  run_cmd env POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true \
    ZDOTDIR="${zshrc%/*}" zsh -f -i -c \
    'set -e; source "$1"; command -v claude codex agy ghostty zed' \
    bootstrap-zshrc "$zshrc"
  log_info "Log out and back in to use Zsh as your default shell."
}

log_info "LINUX BOOTSTRAP START"
log_info "Repository: $repo_dir"
log_info "Log file: $log_file"
log_info "Existing configuration files are backed up to <filename>.bak."
log_info "Account sign-in and API credentials must be supplied separately."

if [[ -f /etc/os-release ]]; then
  source /etc/os-release
  log_info "Detected OS: ${PRETTY_NAME:-${ID:-Linux}}"
fi

if ! command -v apt-get >/dev/null 2>&1; then
  log_info "Missing apt-get; this script requires a Debian/Ubuntu-based distribution."
  exit 1
fi
if [[ "$EUID" == 0 || ! -t 0 ]]; then
  log_info "Run as your normal user in an interactive terminal."
  exit 1
fi
case "$(uname -m)" in
  x86_64|aarch64|arm64) ;;
  *) log_info "Only x86_64 and aarch64 are supported."; exit 1 ;;
esac

## 1. System packages and CLI utilities (including ghostty, eza, git-delta, yazi)
run_step 1 "Install system packages" install_system_packages

## 2. Oh My Zsh; preserve .zshrc until step 7 and set the default shell
run_step 2 "Install Oh My Zsh and select Zsh" install_oh_my_zsh

## 3. Powerlevel10k theme
run_step 3 "Install Powerlevel10k" install_themes

## 4. Zsh plugins
run_step 4 "Install Zsh plugins" install_plugins

## 5. Linux user fonts and Fontconfig cache
run_step 5 "Install Nerd Fonts" install_fonts

## 6. Shared Git configuration
run_step 6 "Configure Git" run_cmd zsh -x "$repo_dir/scripts/git.sh"

## 7. Replace .zshrc with the Linux version after making a backup
run_step 7 "Back up and replace .zshrc" replace_zshrc

## 8. Claude Code native Linux installer and configuration
run_step 8 "Install and configure Claude Code" install_claude

## 9. Codex CLI native installer and configuration
run_step 9 "Install and configure Codex" install_codex

## 10. Antigravity CLI native Linux installer and configuration
run_step 10 "Install and configure Antigravity CLI" install_antigravity

## 11. Shared CLI configuration with Linux path/platform adjustments
run_step 11 "Deploy CLI configuration" configure_cli_tools

## 12. Ghostty configuration
run_step 12 "Configure Ghostty" configure_ghostty

## 13. Linux desktop editor (Zed) and configuration
run_step 13 "Install and configure Zed" install_editors

## 14. Load the Linux .zshrc only after its dependencies are installed
run_step 14 "Load and verify .zshrc" load_zshrc

bootstrap_completed=true
