#
# external tools initialization
#

# homebrew (macOS)
if [[ "$OS" = "Darwin" ]]; then
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
fi
# direnv
if command -v direnv >/dev/null 2>&1; then
  eval "$(direnv hook zsh)"
fi
# shell plugin manager
if command -v sheldon >/dev/null 2>&1; then
  eval "$(sheldon source)"
fi
