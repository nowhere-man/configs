create_agent_directories() {
  local directory
  for directory in "$HOME/Documents"/{Agents,Codex,Claude}; do
    if [[ ! -d "$directory" ]]; then
      run_cmd mkdir -p -- "$directory"
    fi
  done

  # plansDirectory only accepts project-relative paths, so send Claude Code's
  # default plan directory to ~/Documents/Claude with a symlink instead.
  local plans_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plans"
  if [[ -L "$plans_dir" ]]; then
    return
  elif [[ -e "$plans_dir" ]]; then
    log_info "WARNING: $plans_dir exists and is not a symlink; leaving it as is."
  else
    run_cmd mkdir -p -- "${plans_dir:h}"
    run_cmd ln -s -- "$HOME/Documents/Claude" "$plans_dir"
  fi
}

copy_file() {
  local source_file="$1"
  local target_file="$2"

  if [[ ! -f "$source_file" ]]; then
    log_info "Missing source file: $source_file"
    return 1
  fi

  if cmp -s -- "$source_file" "$target_file"; then
    return 0
  fi

  run_cmd mkdir -p -- "${target_file:h}"
  # Keep the version being replaced; an older .bak is overwritten. Remove it
  # first so a .bak symlink is replaced instead of followed.
  if [[ -e "$target_file" || -L "$target_file" ]]; then
    run_cmd rm -f -- "$target_file.bak"
    run_cmd cp -p -- "$target_file" "$target_file.bak"
    [[ -z "${BOOTSTRAP_BACKUP_LIST:-}" ]] || print -r -- "$target_file.bak" >> "$BOOTSTRAP_BACKUP_LIST"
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
    if [[ "$source_file" == *.sh && ! -x "$target_dir/$relative_path" ]]; then
      run_cmd chmod +x "$target_dir/$relative_path"
    fi
  done
}

clone_if_missing() {
  local repository="$1"
  local target_dir="$2"
  shift 2

  if [[ -d "$target_dir/.git" ]]; then
    log_info "Already installed; keep existing checkout: $target_dir"
    return
  fi

  run_cmd mkdir -p -- "${target_dir:h}"
  run_cmd git clone --depth=1 "$@" "$repository" "$target_dir"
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
  # Preserve .zshrc for later deployment and keep control in this bootstrap process.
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
