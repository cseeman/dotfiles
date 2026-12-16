# Login zsh: environment only. Interactive setup lives in .zshrc.
# Static Homebrew env — `eval "$(brew shellenv)"` forks brew on every login.

export HOMEBREW_PREFIX="/opt/homebrew"
export HOMEBREW_CELLAR="/opt/homebrew/Cellar"
export HOMEBREW_REPOSITORY="/opt/homebrew"
export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
# IT-managed Homebrew (Workbrew) refuses to run unless its wrapper is first.
if [[ -x /opt/workbrew/bin/brew ]]; then PATH="/opt/workbrew/bin:$PATH"; fi
# Docker Desktop without admin rights installs its CLI here, not /usr/local/bin.
if [[ -d $HOME/.docker/bin ]]; then PATH="$PATH:$HOME/.docker/bin"; fi
export PATH="$HOME/rubyonmac:$HOME/bin:$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"

# Mirrors .bash_profile: signing needs the tty, and gh's keyring stays the source of truth.
export GPG_TTY=$(tty 2>/dev/null)
unset GITHUB_TOKEN
