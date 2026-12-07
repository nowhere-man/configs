#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
repo_dir="${script_dir:h}"
zshrc="${ZDOTDIR:-$HOME}/.zshrc"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
omz_dir="$HOME/.oh-my-zsh"
custom_dir="${ZSH_CUSTOM:-$omz_dir/custom}"
log_file="${BOOTSTRAP_LOG_FILE:-$repo_dir/bootstrap.log}"
installer_tmpdir=""
current_step=""
step_running=false
bootstrap_completed=false
total_steps=19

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

copy_file() {
  local source_file="$1"
  local target_file="$2"

  if [[ ! -f "$source_file" ]]; then
    log_info "Missing source file: $source_file"
    return 1
  fi

  run_cmd mkdir -p -- "${target_file:h}"
  if [[ -e "$target_file" || -L "$target_file" ]]; then
    run_cmd cp -p -- "$target_file" "$target_file.bak"
  fi
  run_cmd cp -p -- "$source_file" "$target_file"
}

copy_config_dir() {
  local source_dir="$1"
  local target_dir="$2"
  local source_file relative_path

  if [[ ! -d "$source_dir" ]]; then
    log_info "Missing source directory: $source_dir"
    return 1
  fi

  # Copy configuration files individually; preserve other files in the target.
  for source_file in "$source_dir"/**/*(.DN); do
    [[ "${source_file:t}" == .DS_Store ]] && continue
    relative_path="${source_file#$source_dir/}"
    copy_file "$source_file" "$target_dir/$relative_path"
    if [[ "$source_file" == *.sh ]]; then
      run_cmd chmod +x -- "$target_dir/$relative_path"
    fi
  done
}

clone_if_missing() {
  local repository="$1"
  local target_dir="$2"

  if [[ -d "$target_dir/.git" ]]; then
    log_info "Already installed; keep existing checkout: $target_dir"
    return
  fi

  run_cmd mkdir -p -- "${target_dir:h}"
  run_cmd git clone --depth=1 "$repository" "$target_dir"
}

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

install_brew_packages() {
  if brew bundle check --no-upgrade --file="$script_dir/brew/.Brewfile"; then
    log_info "All Brewfile dependencies are already satisfied. Skipping installation."
  else
    log_info "Unsatisfied Brewfile dependencies found; installing missing packages..."
    run_cmd zsh -x "$script_dir/brew/brew.sh"
  fi
  log_info "ACTION: Add Homebrew Node and rustup to PATH for remaining steps"
  export PATH="$HOMEBREW_PREFIX/opt/rustup/bin:$HOMEBREW_PREFIX/opt/node@24/bin:$PATH"
}

install_oh_my_zsh() {
  if [[ -f "$omz_dir/oh-my-zsh.sh" ]]; then
    log_info "Oh My Zsh already installed: $omz_dir"
    return
  fi

  if [[ -z "$installer_tmpdir" ]]; then
    log_info "ACTION: Create temporary installer directory"
    installer_tmpdir="$(mktemp -d)"
    print -r -- "$installer_tmpdir"
  fi
  run_cmd curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh \
    -o "$installer_tmpdir/oh-my-zsh-install.sh"
  # Preserve .zshrc until step 8 and keep control in this bootstrap process.
  run_cmd env ZSH="$omz_dir" RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
    /bin/sh "$installer_tmpdir/oh-my-zsh-install.sh" --unattended
  run_cmd test -f "$omz_dir/oh-my-zsh.sh"
}

install_themes() {
  clone_if_missing https://github.com/romkatv/powerlevel10k.git \
    "$custom_dir/themes/powerlevel10k"
}

install_plugins() {
  clone_if_missing https://github.com/zsh-users/zsh-autosuggestions.git \
    "$custom_dir/plugins/zsh-autosuggestions"
  clone_if_missing https://github.com/zsh-users/zsh-syntax-highlighting.git \
    "$custom_dir/plugins/zsh-syntax-highlighting"
  clone_if_missing https://github.com/zsh-users/zsh-completions.git \
    "$custom_dir/plugins/zsh-completions"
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

configure_claude() {
  log_info "Claude Code was installed by Brewfile in step 2."
  copy_config_dir "$repo_dir/.claude" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

configure_codex() {
  log_info "Codex was installed by Brewfile in step 2."
  copy_config_dir "$repo_dir/.codex" "${CODEX_HOME:-$HOME/.codex}"
}

configure_grok() {
  log_info "Grok Build was installed by Brewfile in step 2."
  copy_config_dir "$repo_dir/.grok" "$HOME/.grok"
}

configure_antigravity() {
  log_info "Antigravity CLI was installed by Brewfile in step 2."
  copy_config_dir "$repo_dir/.gemini/antigravity-cli" "$HOME/.gemini/antigravity-cli"
}

configure_cli_tools() {
  copy_config_dir "$repo_dir/.config" "$config_dir"
  run_cmd mkdir -p -- "$HOME/Repos" "$HOME/Documents/Packages/go" \
    "$HOME/Documents/ClaudeCode/Plans"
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

## 2. brew install, including desktop apps and AI CLIs
run_step 2 "Install Brewfile packages and activate Node and rustup PATH" install_brew_packages

## 3. install oh-my-zsh without replacing .zshrc or launching a shell
run_step 3 "Install Oh My Zsh" install_oh_my_zsh

## 4. install themes
run_step 4 "Install Powerlevel10k" install_themes

## 5. install plugins
run_step 5 "Install Zsh plugins" install_plugins

## 6. install fonts
run_step 6 "Install Nerd Fonts" run_cmd zsh -x "$repo_dir/scripts/fonts.sh"

## 7. git
run_step 7 "Configure Git and upload GitHub SSH key" run_cmd zsh "$repo_dir/scripts/git.sh"

## 8. replace ~/.zshrc after backing up the original
run_step 8 "Back up and replace .zshrc" replace_zshrc

## 9. node install
run_step 9 "Install global npm tools" install_node_tools

## 10. claude code configuration (installed in step 2)
run_step 10 "Configure Claude Code" configure_claude

## 11. codex configuration (installed in step 2)
run_step 11 "Configure Codex" configure_codex

## 12. grok configuration (installed in step 2)
run_step 12 "Configure Grok Build" configure_grok

## 13. antigravity configuration (installed in step 2)
run_step 13 "Configure Antigravity CLI" configure_antigravity

## 14. config: btop, yazi, lazygit, ccstatusline, nvim, zed, vscode
run_step 14 "Deploy CLI configuration" configure_cli_tools

## 15. ghostty
run_step 15 "Configure Ghostty" configure_ghostty

## 16. install missing Rust toolchain and language server
run_step 16 "Ensure Rust toolchain and rust-analyzer are installed" install_rust_toolchain

## 17. build and install FinderMenu from a temporary GitHub checkout
run_step 17 "Install FinderMenu" install_finder_menu

## 18. apply saved macOS preferences
run_step 18 "Apply macOS preferences" run_cmd zsh -x "$script_dir/preference.sh"

## 19. source zshrc in a child shell
run_step 19 "Load and verify .zshrc" load_zshrc

bootstrap_completed=true
