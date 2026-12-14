#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
repo_dir="${script_dir:h}"
zshrc="${ZDOTDIR:-$HOME}/.zshrc"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
omz_dir="$HOME/.oh-my-zsh"
custom_dir="${ZSH_CUSTOM:-$omz_dir/custom}"
log_file="${BOOTSTRAP_LOG_FILE:-/tmp/bootstrap.log}"
installer_tmpdir=""
current_step=""
step_running=false
bootstrap_completed=false
total_steps=18

# Append every command's stdout/stderr to the log while displaying it.
mkdir -p -- "${log_file:h}"
: >> "$log_file"
exec > >(/usr/bin/tee -a "$log_file") 2>&1

log_info() {
  print -r -- "[$(date '+%Y-%m-%d %H:%M:%S')] [INFO] $*"
}

run_cmd() {
  log_info "ACTION: ${(q)@}"
  "$@"
}

on_exit() {
  local exit_code="${1:-$?}"
  trap - EXIT ZERR
  set +e

  if [[ "$step_running" == true ]]; then
    log_info "STEP $current_step FAILED (exit code: $exit_code). No later steps were executed."
  fi

  if [[ -n "$installer_tmpdir" ]]; then
    log_info "ACTION: Remove temporary installer directory: $installer_tmpdir"
    rm -rf -- "$installer_tmpdir"
  fi

  if [[ "$bootstrap_completed" == true ]]; then
    log_info "BOOTSTRAP SUCCESS"
  else
    log_info "BOOTSTRAP STOPPED (exit code: $exit_code)"
  fi

  return "$exit_code"
}

trap on_exit EXIT
trap 'exit_code=$?; print -u2 -r -- "[ERROR] $0:$LINENO: command failed (exit code: $exit_code)"; on_exit "$exit_code"; exit "$exit_code"' ZERR
trap 'log_info "Interrupted by user."; exit 130' INT
trap 'log_info "Received termination signal."; exit 143' TERM

confirm_step() {
  local step_number="$1"
  local answer=""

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
      y|Y)
        log_info "Step $step_number confirmed by user."
        return
        ;;
      n|N|q|Q)
        log_info "User stopped after step $step_number."
        exit 0
        ;;
      *)
        log_info "Confirmation not accepted. Enter y, n, or q."
        ;;
    esac
  done
}

run_step() {
  local step_number="$1"
  local step_name="$2"
  shift 2

  current_step="$step_number: $step_name"
  step_running=true
  log_info "STEP $current_step START"
  "$@"
  log_info "STEP $current_step SUCCESS (exit code: 0)"
  step_running=false
  confirm_step "$step_number"
}

source "$repo_dir/common/scripts/bootstrap.zsh"

install_homebrew() {
  local brew_prefix="/opt/homebrew" shell_environment
  if [[ "$(uname -m)" != arm64 ]]; then
    brew_prefix="/usr/local"
  fi

  if ! xcode-select -p; then
    log_info "Xcode Command Line Tools not found. Requesting installation..."
    run_cmd xcode-select --install || log_info "WARNING: Could not request Xcode Command Line Tools installation."
  fi

  if [[ ! -x "$brew_prefix/bin/brew" ]]; then
    run_cmd /bin/bash -e -c \
      'installer="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"; /bin/bash -c "$installer"'
  else
    log_info "Homebrew already installed: $brew_prefix/bin/brew"
  fi

  log_info "ACTION: Load Homebrew environment"
  shell_environment="$("$brew_prefix/bin/brew" shellenv)"
  print -r -- "$shell_environment"
  eval "$shell_environment"
}

install_brew_packages_and_services() {
  if brew bundle check --no-upgrade --file="$script_dir/brew/.Brewfile"; then
    log_info "All Brewfile dependencies are already satisfied. Skipping installation."
  else
    log_info "Unsatisfied Brewfile dependencies found; installing missing packages..."
    run_cmd zsh "$script_dir/brew/brew.sh"
  fi
  log_info "ACTION: Add Homebrew Node and rustup to PATH for remaining steps"
  export PATH="$HOMEBREW_PREFIX/opt/rustup/bin:$HOMEBREW_PREFIX/opt/node@24/bin:$PATH"
  configure_tailscale_service
}

configure_tailscale_service() {
  local brew_bin="$HOMEBREW_PREFIX/bin/brew" service_info
  # The formula requires root. A LaunchDaemon starts at boot before login.
  service_info="$(sudo "$brew_bin" services info tailscale --json)"
  if jq -e '.[0] | .registered and .running' <<< "$service_info" >/dev/null; then
    log_info "Tailscale is already registered and running. Skipping."
  else
    run_cmd sudo "$brew_bin" services start tailscale
  fi
}

replace_zshrc() {
  run_cmd zsh -n "$script_dir/.zshrc"
  copy_file "$script_dir/.zshrc" "$zshrc"
}

install_node_tools() {
  local tool
  for tool in jscpd ccstatusline; do
    if command -v "$tool"; then
      log_info "$tool already installed. Skipping."
    else
      run_cmd npm install -g "${tool}@latest"
      run_cmd npm list -g --depth=0 "$tool"
    fi
  done
}

install_rust_toolchain() {
  local toolchain toolchains components
  if toolchain="$(rustup show active-toolchain)"; then
    toolchain="${toolchain%% *}"
    log_info "Rust toolchain already configured: $toolchain. Skipping installation."
  else
    toolchains="$(rustup toolchain list)"
    if print -r -- "$toolchains" | /usr/bin/grep -q '^stable-'; then
      log_info "Rust stable already installed. Skipping installation."
    else
      run_cmd rustup toolchain install stable
    fi
    run_cmd rustup default stable
    toolchain=stable
  fi

  components="$(rustup component list --installed --toolchain "$toolchain")"
  if print -r -- "$components" | /usr/bin/grep -q '^rust-analyzer-'; then
    log_info "rust-analyzer already installed for $toolchain. Skipping."
  else
    run_cmd rustup component add rust-analyzer --toolchain "$toolchain"
  fi
}

install_statusline() {
  copy_file "$1" "$2"
  run_cmd chmod +x "$2"
}

configure_cli_tools() {
  copy_config_dir "$repo_dir/common/.config" "$config_dir"
  copy_config_dir "$script_dir/.config" "$config_dir"
  run_cmd mkdir -p -- "$HOME/Repos" "$HOME/.golang" \
    "$HOME/Documents/ClaudeCode/Plans"
  create_agent_directories
}

configure_ghostty() {
  copy_file "$script_dir/ghostty/.config.ghostty" "$config_dir/ghostty/config"
}

install_finder_menu() {
  local installed_app="$HOME/Applications/FinderMenu.app"
  if [[ -d "$installed_app" || -d /Applications/FinderMenu.app ]]; then
    log_info "FinderMenu already installed. Skipping."
    return
  fi

  if [[ -z "$installer_tmpdir" ]]; then
    installer_tmpdir="$(mktemp -d)"
  fi
  local finder_menu_dir="$installer_tmpdir/FinderMenu"
  run_cmd gh repo clone nowhere-man/FinderMenu "$finder_menu_dir" -- --depth=1
  run_cmd python3 "$finder_menu_dir/scripts/install.py" --settings
  run_cmd test -d "$installed_app"
  run_cmd rm -rf -- "$finder_menu_dir"
}

load_zshrc() {
  log_info "ACTION: Load $zshrc in an interactive child Zsh and verify tools."
  # Do not source Oh My Zsh into a noninteractive shell with nounset enabled.
  # This checks the deployed file; the invoking terminal keeps its environment.
  run_cmd env POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true \
    ZDOTDIR="${zshrc:h}" zsh -f -i -c \
    'set -e; source "$1"; command -v brew
     for tool in claude codex grok agy ghostty zed nvim; do
       command -v "$tool" || print -u2 -r -- "[WARNING] $tool not found in PATH."
     done
     for tool in node npm; do
       "$tool" --version || print -u2 -r -- "[WARNING] $tool --version failed."
     done
     rustc --version; cargo --version; rust-analyzer --version' \
    bootstrap-zshrc "$zshrc"
  log_info "Open a new terminal to load the new configuration in your session."
}

log_info "BOOTSTRAP START"
log_info "Repository: $repo_dir"
log_info "Log file: $log_file"
log_info "Configuration files are backed up to <filename>.bak before overwriting."
log_info "API credentials and account sign-in must be supplied separately."

if [[ "$(uname -s)" != Darwin ]]; then
  log_info "This bootstrap supports macOS only."
  exit 1
fi
if [[ "$EUID" == 0 ]]; then
  log_info "Run this script as your normal user; Homebrew must not be installed as root."
  exit 1
fi
if [[ ! -t 0 ]]; then
  log_info "An interactive terminal is required for manual confirmation."
  exit 1
fi

## 1. install brew and initialize its environment
run_step 1 "Install Homebrew" install_homebrew

## 2. Install Brewfile packages before starting the Tailscale LaunchDaemon.
run_step 2 "Install Brewfile packages and enable Tailscale at boot" install_brew_packages_and_services

## 3. install oh-my-zsh without replacing .zshrc or launching a shell
run_step 3 "Install Oh My Zsh" install_oh_my_zsh

## 4. install themes
run_step 4 "Install Powerlevel10k" install_themes

## 5. install plugins
run_step 5 "Install Zsh plugins" install_plugins

## 6. install fonts
run_step 6 "Install Nerd Fonts" run_cmd zsh -x "$repo_dir/common/scripts/fonts.sh" "$HOME/Library/Fonts"

## 7. git
run_step 7 "Configure Git and upload GitHub SSH key" run_cmd zsh "$repo_dir/common/scripts/git.sh"

## 8. replace ~/.zshrc after backing up the original
run_step 8 "Back up and replace .zshrc" replace_zshrc

## 9. node install
run_step 9 "Install global npm tools" install_node_tools

## 10. codex status line
run_step 10 "Install Codex status line" install_statusline \
  "$repo_dir/common/.codex/statusline-mcp.sh" "${CODEX_HOME:-$HOME/.codex}/statusline-mcp.sh"

## 11. grok status line
run_step 11 "Install Grok Build status line" install_statusline \
  "$repo_dir/common/.grok/statusline.sh" "$HOME/.grok/statusline.sh"

## 12. antigravity status line
run_step 12 "Install Antigravity CLI status line" install_statusline \
  "$repo_dir/common/.gemini/antigravity-cli/statusline.sh" "$HOME/.gemini/antigravity-cli/statusline.sh"

## 13. config: btop, yazi, lazygit, ccstatusline, nvim, zed
run_step 13 "Deploy CLI configuration" configure_cli_tools

## 14. ghostty
run_step 14 "Configure Ghostty" configure_ghostty

## 15. install missing Rust toolchain and language server
run_step 15 "Ensure Rust toolchain and rust-analyzer are installed" install_rust_toolchain

## 16. build and install FinderMenu from a temporary GitHub checkout
run_step 16 "Install FinderMenu" install_finder_menu

## 17. apply saved macOS preferences
run_step 17 "Apply macOS preferences" run_cmd zsh -x "$script_dir/preference.sh"

## 18. source zshrc in a child shell
run_step 18 "Load and verify .zshrc" load_zshrc

bootstrap_completed=true
