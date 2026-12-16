# Login shell, and what every zellij pane runs. Aliases and fzf setup are
# kept in step with .bashrc.

[[ -o interactive ]] || return

if command -v mise >/dev/null 2>&1; then
    eval "$(mise activate zsh)"
fi

FPATH="/opt/homebrew/share/zsh/site-functions:$FPATH"
# Workbrew owns /opt/homebrew, which compaudit flags as insecure though only
# that account can write there. -u trusts it instead of prompting every shell.
autoload -Uz compinit && compinit -u
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'
# fzf-tab draws the menu, so zsh's own menu stays off. Load it before
# anything else that wraps widgets.
zstyle ':completion:*' menu no
[[ -r /opt/homebrew/share/fzf-tab/fzf-tab.zsh ]] && source /opt/homebrew/share/fzf-tab/fzf-tab.zsh

export FZF_DEFAULT_COMMAND='fd --type f --hidden --follow --exclude .git'
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND='fd --type d --hidden --follow --exclude .git'
export FZF_CTRL_T_OPTS="--preview 'bat --style=numbers --color=always --line-range :200 {}'"
if command -v fzf >/dev/null 2>&1; then
    eval "$(fzf --zsh)"
fi

if command -v zoxide >/dev/null 2>&1; then
    eval "$(zoxide init zsh)"
fi

if command -v starship >/dev/null 2>&1; then
    eval "$(starship init zsh)"
fi

alias vim="nvim"
alias dev="dev-session"
alias cheat='glow "$HOME/Documents/Repos/dotfiles/CHEATSHEET.md"'
if command -v eza >/dev/null 2>&1; then
    alias ls='eza --group-directories-first'
    alias ll='eza -l --git --group-directories-first'
    alias la='eza -la --git --group-directories-first'
    alias lt='eza --tree --level=2 --group-directories-first'
fi

# Machine-specific additions, not tracked
[[ -r ~/.zshrc.local ]] && source ~/.zshrc.local

[[ -r /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]] && source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
# Must be sourced last: it wraps every widget defined before it.
[[ -r /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] && source /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
