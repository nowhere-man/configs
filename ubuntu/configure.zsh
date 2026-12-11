#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
common_dir="${script_dir:h}/common"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
omz_dir="$HOME/.oh-my-zsh"
custom_dir="${ZSH_CUSTOM:-$omz_dir/custom}"
installer_tmpdir="$(mktemp -d)"
trap 'rm -rf -- "$installer_tmpdir"' EXIT

run_cmd() {
  print -r -- "ACTION: ${(q)@}"
  "$@"
}

log_info() {
  print -r -- "$*"
}

source "$common_dir/scripts/bootstrap.zsh"

export PATH="$HOME/.local/bin:$PATH"
if ! command -v mise >/dev/null; then
  run_cmd curl -fsSL https://mise.run -o "$installer_tmpdir/mise.sh"
  run_cmd env MISE_INSTALL_PATH="$HOME/.local/bin/mise" /bin/sh "$installer_tmpdir/mise.sh"
fi
mise_config="$config_dir/mise/conf.d/configs-ubuntu.toml"
copy_file "$script_dir/mise.toml" "$mise_config"
run_cmd mise trust "$mise_config"
cd -- "$HOME"
run_cmd mise install
run_cmd mise exec -- node --version
run_cmd mise exec -- rust-analyzer --version
printf '#include <iostream>\nint main() { std::cout << "Clang C++ OK\\n"; }\n' > "$installer_tmpdir/clang-check.cpp"
run_cmd mise exec -- clang++ "$installer_tmpdir/clang-check.cpp" -o "$installer_tmpdir/clang-check"
run_cmd mise exec -- "$installer_tmpdir/clang-check"
run_cmd mise exec -- agy --version
run_cmd mise exec -- zsh "$common_dir/scripts/git.sh"

install_oh_my_zsh
install_themes
install_plugins
run_cmd env BOOTSTRAP_FONTS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/fonts" zsh "$common_dir/scripts/fonts.sh"
run_cmd fc-cache -f
run_cmd zsh -n "$script_dir/.zshrc"
copy_file "$script_dir/.zshrc" "${ZDOTDIR:-$HOME}/.zshrc"
run_cmd mkdir -p -- "$HOME/Repos"

if ! command -v ghostty >/dev/null; then
  run_cmd curl -fsSL https://raw.githubusercontent.com/mkasberg/ghostty-ubuntu/HEAD/install.sh \
    -o "$installer_tmpdir/ghostty-install.sh"
  (cd -- "$installer_tmpdir" && run_cmd /bin/bash "$installer_tmpdir/ghostty-install.sh")
fi
run_cmd ghostty --version
copy_file "$script_dir/ghostty/config" "$config_dir/ghostty/config"

for tool in btop ccstatusline lazygit nvim yazi; do
  copy_config_dir "$common_dir/.config/$tool" "$config_dir/$tool"
done

flatpak_data="$HOME/.var/app"
# Flatpak apps use ~/.var/app/<app-id>/config for sandbox configuration.
if flatpak info com.visualstudio.code >/dev/null; then
  code_dir="$flatpak_data/com.visualstudio.code/config/Code/User"
  mise exec -- jq -s '.[0] * .[1]' "$common_dir/.config/vscode/settings.json" \
    "$script_dir/vscode-settings.json" > "$installer_tmpdir/vscode-settings.json"
  copy_file "$installer_tmpdir/vscode-settings.json" "$code_dir/settings.json"
  copy_file "$script_dir/bin/code" "$HOME/.local/bin/code"
  run_cmd chmod +x "$HOME/.local/bin/code"
fi
if flatpak info dev.zed.Zed >/dev/null; then
  # The default Zed wrapper launches on the host, using the host XDG config.
  copy_config_dir "$common_dir/.config/zed" "$config_dir/zed"
  copy_file "$script_dir/bin/zed" "$HOME/.local/bin/zed"
  run_cmd chmod +x "$HOME/.local/bin/zed"
fi

codex_dir="${CODEX_HOME:-$HOME/.codex}"
copy_file "$common_dir/.codex/statusline-mcp.sh" "$codex_dir/statusline-mcp.sh"
copy_file "$common_dir/.grok/statusline.sh" "$HOME/.grok/statusline.sh"
run_cmd chmod +x -- "$codex_dir/statusline-mcp.sh" "$HOME/.grok/statusline.sh"

agy_dir="$HOME/.gemini/antigravity-cli"
copy_file "$common_dir/.gemini/antigravity-cli/statusline.sh" "$agy_dir/statusline.sh"
run_cmd chmod +x -- "$agy_dir/statusline.sh"
agy_settings="$script_dir/antigravity-settings.json"
if [[ -f "$agy_dir/settings.json" ]]; then
  mise exec -- jq -s '.[0] * .[1]' "$agy_dir/settings.json" "$agy_settings" \
    > "$installer_tmpdir/antigravity-settings.json"
  agy_settings="$installer_tmpdir/antigravity-settings.json"
fi
copy_file "$agy_settings" "$agy_dir/settings.json"

print -r -- 'Ubuntu bootstrap complete. Open a new terminal and run zsh to load mise.'
