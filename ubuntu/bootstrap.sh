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
total_steps=17

export PATH="$local_bin:$HOME/.cargo/bin:$HOME/.grok/bin:$PATH"
export GOPATH="${GOPATH:-$HOME/go}"
export GOBIN="$local_bin"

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
  run_cmd sudo add-apt-repository -y universe
  run_cmd sudo apt-get update
  run_cmd sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y \
    ca-certificates curl gnupg git zsh unzip tar xz-utils fontconfig locales \
    build-essential pkg-config libssl-dev python3 python3-pip python3-venv \
    golang-go jq ripgrep fd-find fzf zoxide bat btop gh file ffmpeg 7zip
  run_cmd mkdir -p -- "$local_bin" "$GOPATH"
  # Ubuntu calls these binaries fdfind and batcat.
  run_cmd ln -sfn /usr/bin/fdfind "$local_bin/fd"
  run_cmd ln -sfn /usr/bin/batcat "$local_bin/bat"
}

install_apt_or_cargo() {
  local apt_package="$1"
  shift
  log_info "ACTION: Check Ubuntu package availability: $apt_package"
  if apt-cache show "$apt_package" >/dev/null 2>&1; then
    run_cmd sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y "$apt_package"
  else
    if ! command -v cargo >/dev/null 2>&1; then
      download_installer rust https://sh.rustup.rs
      run_cmd bash "$work_dir/rust.sh" -y --no-modify-path --profile minimal
    fi
    log_info "No Ubuntu package for $apt_package; install upstream Rust package."
    run_cmd cargo install --locked "$@"
  fi
}

install_apt_or_go() {
  local apt_package="$1" module="$2"
  log_info "ACTION: Check Ubuntu package availability: $apt_package"
  if apt-cache show "$apt_package" >/dev/null 2>&1; then
    run_cmd sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y "$apt_package"
  else
    log_info "No Ubuntu package for $apt_package; install upstream Go package."
    run_cmd go install "$module"
  fi
}

install_node() {
  local node_dir="$local_prefix/share/node" node_arch node_checksum node_archive
  log_info "ACTION: Create temporary installer directory"
  work_dir="$(mktemp -d)"
  printf '%s\n' "$work_dir"
  case "$(uname -m)" in
    x86_64) node_arch=linux-x64 ;;
    aarch64|arm64) node_arch=linux-arm64 ;;
  esac
  run_cmd curl -fsSL https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt -o "$work_dir/node-checksums.txt"
  log_info "ACTION: Select the official Node 24 archive for $node_arch"
  run_cmd python3 - "$work_dir/node-checksums.txt" "$node_arch" "$work_dir/node-download.txt" <<'PY'
import pathlib, re, sys
pattern = re.compile(r"node-v24\.\d+\.\d+-" + re.escape(sys.argv[2]) + r"\.tar\.xz")
for line in pathlib.Path(sys.argv[1]).read_text().splitlines():
    checksum, filename = line.split()
    if pattern.fullmatch(filename):
        pathlib.Path(sys.argv[3]).write_text(checksum + " " + filename + "\n")
        break
else:
    raise SystemExit("No official Node 24 archive for this architecture")
PY
  read -r node_checksum node_archive < "$work_dir/node-download.txt"
  run_cmd curl -fL "https://nodejs.org/dist/latest-v24.x/$node_archive" -o "$work_dir/$node_archive"
  printf '%s  %s\n' "$node_checksum" "$work_dir/$node_archive" > "$work_dir/node.sha256"
  run_cmd sha256sum --check "$work_dir/node.sha256"
  run_cmd mkdir -p -- "$node_dir"
  run_cmd tar -xJf "$work_dir/$node_archive" --strip-components=1 -C "$node_dir"
  run_cmd ln -sfn "$node_dir/bin/node" "$local_bin/node"
  run_cmd ln -sfn "$node_dir/bin/npm" "$local_bin/npm"
  run_cmd ln -sfn "$node_dir/bin/npx" "$local_bin/npx"
  run_cmd npm config set prefix "$local_prefix"
}

install_runtimes_and_tools() {
  install_node

  download_installer uv https://astral.sh/uv/install.sh
  run_cmd env UV_INSTALL_DIR="$local_bin" UV_NO_MODIFY_PATH=1 bash "$work_dir/uv.sh"
  install_apt_or_cargo eza eza
  install_apt_or_cargo git-delta git-delta
  install_apt_or_cargo yazi yazi-fm yazi-cli
  install_apt_or_go lazygit github.com/jesseduffield/lazygit@latest
  install_apt_or_go scc github.com/boyter/scc/v3@latest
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

install_node_tools() {
  run_cmd npm install -g jscpd@latest ccstatusline@latest
}

install_claude() {
  download_installer claude https://claude.ai/install.sh
  run_cmd bash "$work_dir/claude.sh" stable
  copy_config_dir "$repo_dir/.claude" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

install_codex() {
  run_cmd npm install -g @openai/codex@latest
  copy_config_dir "$repo_dir/.codex" "${CODEX_HOME:-$HOME/.codex}"
}

install_grok() {
  download_installer grok https://x.ai/cli/install.sh
  run_cmd bash "$work_dir/grok.sh"
  copy_config_dir "$repo_dir/.grok" "$HOME/.grok"
}

install_antigravity() {
  download_installer antigravity https://antigravity.google/cli/install.sh
  run_cmd bash "$work_dir/antigravity.sh"
  copy_config_dir "$repo_dir/.gemini/antigravity-cli" "$HOME/.gemini/antigravity-cli"
}

configure_cli_tools() {
  copy_config_dir "$repo_dir/.config" "$config_dir"
  # Adapt shared macOS configuration after saving each existing file as .bak.
  run_cmd sed -i 's|^color_theme = .*|color_theme = "Default"|' "$config_dir/btop/btop.conf"
  run_cmd sed -i 's/for = "macos"/for = "linux"/g' "$config_dir/yazi/yazi.toml"
  run_cmd mkdir -p -- "$HOME/Repos" "$HOME/Documents/ClaudeCode/Plans"
}

build_ghostty() {
  local source_dir="$work_dir/ghostty-source" zig_version zig_url zig_checksum
  local cpu previous_dir="$PWD"

  log_info "No Ubuntu Ghostty package; build a stable release from the official upstream."
  run_cmd sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y \
    libgtk-4-dev libadwaita-1-dev libgtk4-layer-shell-dev gettext libxml2-utils
  run_cmd curl -fsSL https://api.github.com/repos/ghostty-org/ghostty/releases/latest \
    -o "$work_dir/ghostty-release.json"
  log_info "ACTION: Read the stable Ghostty release tag"
  local release_tag
  release_tag="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["tag_name"])' "$work_dir/ghostty-release.json")"
  run_cmd git clone --depth=1 --branch "$release_tag" https://github.com/ghostty-org/ghostty.git "$source_dir"

  log_info "ACTION: Read the Zig version required by the Ghostty release"
  zig_version="$(python3 - "$source_dir/build.zig.zon" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text()
match = re.search(r'\.minimum_zig_version\s*=\s*"([^"]+)"', text)
if not match:
    raise SystemExit("Ghostty source does not declare minimum_zig_version")
print(match.group(1))
PY
)"
  case "$(uname -m)" in
    x86_64) cpu=x86_64 ;;
    aarch64|arm64) cpu=aarch64 ;;
  esac

  run_cmd curl -fsSL https://ziglang.org/download/index.json -o "$work_dir/zig-index.json"
  log_info "ACTION: Resolve the official Zig download and SHA-256 checksum"
  run_cmd python3 - "$work_dir/zig-index.json" "$zig_version" "$cpu-linux" "$work_dir/zig-download.txt" <<'PY'
import json, pathlib, sys
index = json.loads(pathlib.Path(sys.argv[1]).read_text())
entry = index[sys.argv[2]][sys.argv[3]]
pathlib.Path(sys.argv[4]).write_text(entry["tarball"] + "\t" + entry["shasum"] + "\n")
PY
  IFS=$'\t' read -r zig_url zig_checksum < "$work_dir/zig-download.txt"
  run_cmd curl -fL "$zig_url" -o "$work_dir/zig.tar.xz"
  printf '%s  %s\n' "$zig_checksum" "$work_dir/zig.tar.xz" > "$work_dir/zig.sha256"
  run_cmd sha256sum --check "$work_dir/zig.sha256"
  run_cmd mkdir -p -- "$work_dir/zig"
  run_cmd tar -xJf "$work_dir/zig.tar.xz" --strip-components=1 -C "$work_dir/zig"
  run_cmd cd "$source_dir"
  run_cmd "$work_dir/zig/zig" build -p "$local_prefix" -Doptimize=ReleaseFast
  run_cmd cd "$previous_dir"
}

install_ghostty() {
  log_info "ACTION: Check Ubuntu package availability: ghostty"
  if apt-cache show ghostty >/dev/null 2>&1; then
    run_cmd sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y ghostty
  else
    # Step 2 creates work_dir; downloaded source and Zig are removed on exit.
    build_ghostty
  fi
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

  # VS Code's official Microsoft APT repository supports amd64 and arm64.
  run_cmd curl -fsSL https://packages.microsoft.com/keys/microsoft.asc -o "$work_dir/microsoft.asc"
  run_cmd gpg --dearmor --yes --output "$work_dir/microsoft-vscode.gpg" "$work_dir/microsoft.asc"
  run_cmd sudo install -D -m 644 "$work_dir/microsoft-vscode.gpg" /etc/apt/keyrings/microsoft-vscode.gpg
  log_info "ACTION: Write the official VS Code APT source"
  printf 'deb [arch=%s signed-by=/etc/apt/keyrings/microsoft-vscode.gpg] https://packages.microsoft.com/repos/code stable main\n' \
    "$(dpkg --print-architecture)" > "$work_dir/vscode.list"
  run_cmd sudo install -D -m 644 "$work_dir/vscode.list" /etc/apt/sources.list.d/vscode.list
  run_cmd sudo apt-get update
  run_cmd sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y code
  copy_file "$repo_dir/zed/settings.json" "$config_dir/zed/settings.json"
  copy_file "$repo_dir/vscode/settings.json" "$config_dir/Code/User/settings.json"
  log_info "ACTION: Configure VS Code's Linux terminal to use Zsh and the installed Nerd Font"
  run_cmd python3 - "$config_dir/Code/User/settings.json" <<'PY'
import json, pathlib, sys
target = pathlib.Path(sys.argv[1])
settings = json.loads(target.read_text())
settings["terminal.integrated.defaultProfile.linux"] = "zsh"
settings["terminal.integrated.fontFamily"] = "MesloLGS Nerd Font Mono"
target.write_text(json.dumps(settings, ensure_ascii=False, indent=4) + "\n")
PY
}

load_zshrc() {
  log_info "ACTION: Load $zshrc in an interactive child Zsh."
  run_cmd env POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true \
    ZDOTDIR="${zshrc%/*}" zsh -f -i -c \
    'set -e; source "$1"; node --version; npm --version; command -v claude codex grok agy ghostty zed code' \
    bootstrap-zshrc "$zshrc"
  log_info "Log out and back in to use Zsh as your default shell."
}

log_info "UBUNTU BOOTSTRAP START"
log_info "Repository: $repo_dir"
log_info "Log file: $log_file"
log_info "Existing configuration files are backed up to <filename>.bak."
log_info "Account sign-in and API credentials must be supplied separately."

if [[ ! -f /etc/os-release ]]; then
  log_info "Missing /etc/os-release; Ubuntu 26.04 LTS is required."
  exit 1
fi
# /etc/os-release is provided by the installed distribution.
source /etc/os-release
if [[ "${ID:-}" != ubuntu || "${VERSION_ID:-}" != 26.04 ]]; then
  log_info "This script targets Ubuntu 26.04 LTS; detected ${ID:-unknown} ${VERSION_ID:-unknown}."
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

## 1. Ubuntu packages and build dependencies; install Zsh before using it
run_step 1 "Install Ubuntu system packages" install_system_packages

## 2. Node 24, uv, eza, delta, Yazi, lazygit and scc; no Homebrew
run_step 2 "Install runtimes and CLI tools" install_runtimes_and_tools

## 3. Oh My Zsh; preserve .zshrc until step 8 and set the default shell
run_step 3 "Install Oh My Zsh and select Zsh" install_oh_my_zsh

## 4. themes
run_step 4 "Install Powerlevel10k" install_themes

## 5. plugins
run_step 5 "Install Zsh plugins" install_plugins

## 6. Linux user fonts and Fontconfig cache
run_step 6 "Install Nerd Fonts" install_fonts

## 7. shared Git configuration
run_step 7 "Configure Git" run_cmd zsh -x "$repo_dir/scripts/git.sh"

## 8. replace .zshrc with the Ubuntu version after making a backup
run_step 8 "Back up and replace .zshrc" replace_zshrc

## 9. npm global tools, installed without sudo
run_step 9 "Install global npm tools" install_node_tools

## 10. Claude Code native Linux installer and configuration
run_step 10 "Install and configure Claude Code" install_claude

## 11. Codex CLI through npm and configuration
run_step 11 "Install and configure Codex" install_codex

## 12. Grok Build native Linux installer and configuration
run_step 12 "Install and configure Grok Build" install_grok

## 13. Antigravity CLI native Linux installer and configuration
run_step 13 "Install and configure Antigravity CLI" install_antigravity

## 14. shared CLI configuration with Linux path/platform adjustments
run_step 14 "Deploy CLI configuration" configure_cli_tools

## 15. Ghostty; Ubuntu package or official source build
run_step 15 "Install and configure Ghostty" install_ghostty

## 16. Linux desktop editors and XDG configuration
run_step 16 "Install and configure Zed and VS Code" install_editors

## 17. load the Ubuntu .zshrc only after its dependencies are installed
run_step 17 "Load and verify .zshrc" load_zshrc

bootstrap_completed=true
