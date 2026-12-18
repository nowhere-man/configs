# Enable Powerlevel10k instant prompt.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# Path to your Oh My Zsh installation.
export ZSH="$HOME/.oh-my-zsh"

# Set name of the theme to load
# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
ZSH_THEME="powerlevel10k/powerlevel10k"

# auto-update behavior
zstyle ':omz:update' mode reminder

# command execution time
HIST_STAMPS="yyyy-mm-dd"

# local bin
PATH="$HOME/.local/bin:$PATH"

#------------------ dev runtime ------------------

# golang
export GOPATH="${XDG_DATA_HOME:-$HOME/.local/share}/go"
PATH="$PATH:$GOPATH/bin"

#--------------- package management --------------

# Mise must activate after the PATH entries above, because its hook rebuilds
# PATH whenever the working directory changes.
if command -v mise >/dev/null; then
  eval "$(mise activate zsh)"
fi

#------------------- oh my zsh -------------------

# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
plugins=(git zsh-autosuggestions zsh-syntax-highlighting fzf zoxide)

# Oh My Zsh runs compinit before sourcing plugin scripts.
fpath+=("${ZSH_CUSTOM:-$ZSH/custom}/plugins/zsh-completions/src")
source "$ZSH/oh-my-zsh.sh"

# Preferred editor for local and remote sessions
if [[ -n $SSH_CONNECTION ]]; then
  export EDITOR='vim'
else
  export EDITOR='nvim'
fi

# To customize prompt, run `p10k configure` or edit ~/.p10k.zsh.
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

#------------------ app configs ------------------

# eza
alias ls='eza --icons=auto --group-directories-first --sort=name'
alias ll='eza -lah --icons=auto --group-directories-first --sort=name'
alias la='eza -a --icons=auto --group-directories-first --sort=name'
alias lt='eza --tree --level=2 --icons=auto --group-directories-first --sort=name'

# yazi
function y() {
  local tmp cwd
  tmp="$(mktemp)" || return
  command yazi "$@" --cwd-file="$tmp"
  IFS= read -r -d '' cwd < "$tmp"
  [[ "$cwd" != "$PWD" && -d "$cwd" ]] && builtin cd -- "$cwd"
  command rm -f -- "$tmp"
}

# lazy-git
export LG_CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/lazygit/config.yml"

# pctl
[ ! -r "$HOME/.config/pctl/shell.sh" ] || . "$HOME/.config/pctl/shell.sh"

# export PATH
export PATH
