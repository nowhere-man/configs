#!/bin/zsh

set -euo pipefail

zshrc="${ZDOTDIR:-$HOME}/.zshrc"

## 1. install oh-my-zsh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"


## 2. install themes
git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "{ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom/themes/powerlevel10k"


## 3. install plugins
git clone https://github.com/zsh-users/zsh-autosuggestions "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}plugins/zsh-autosuggestions"
git clone https://github.com/zsh-users/zsh-syntax-highlighting.git "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting"
git clone https://github.com/zsh-users/zsh-completions.git "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/zsh-completions"


## 4. replace ~/.zshrc
touch "$zshrc"

tmpfile=$(mktemp)
trap 'rm -f "$tmpfile"' EXIT

awk '
  BEGIN {
    theme = "ZSH_THEME=\"powerlevel10k/powerlevel10k\""
    plugins = "plugins=(git brew zsh-autosuggestions zsh-syntax-highlighting zsh-completions fzf zoxide)"
  }

  /^# >>> configs: omz >>>$/ {
    skip_managed_block = 1
    next
  }

  /^# <<< configs: omz <<</ {
    skip_managed_block = 0
    next
  }

  skip_managed_block {
    next
  }

  skip_plugins {
    if ($0 ~ /\)/) {
      skip_plugins = 0
    }
    next
  }

  /^[[:space:]]*(export[[:space:]]+)?ZSH_THEME[[:space:]]*=/ {
    if (!seen_theme++) {
      lines[++line_count] = theme
    }
    next
  }

  /^[[:space:]]*plugins[[:space:]]*=/ {
    if (!seen_plugins++) {
      lines[++line_count] = plugins
    }
    skip_plugins = ($0 !~ /\)/)
    next
  }

  /^[[:space:]]*alias[[:space:]]+(ls|ll|la|lt)=/ {
    next
  }

  {
    lines[++line_count] = $0
  }

  END {
    # Missing settings go before any Oh My Zsh initialization.
    if (!seen_theme) {
      print theme
    }
    if (!seen_plugins) {
      print plugins
    }

    while (line_count > 0 && lines[line_count] == "") {
      line_count--
    }

    for (i = 1; i <= line_count; i++) {
      print lines[i]
    }
  }
' "$zshrc" > "$tmpfile"

cat >> "$tmpfile" <<'EOF'

# >>> configs: omz >>>
alias ls='eza --icons'
alias ll='eza -lah --icons'
alias la='eza -a --icons'
alias lt='eza --tree --level=2 --icons'
# <<< configs: omz <<<
EOF

zsh -n "$tmpfile"
cp "$zshrc" "$zshrc.bak"
cp "$tmpfile" "$zshrc"
