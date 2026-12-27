#
# WSL specific environment settings
#

# zsh functions
# wsl-specific functions and paths
if [[ -n "${WSL_DISTRO_NAME:-}" ]]; then
  typeset -U path
  path+=(/mnt/c/Windows /mnt/c/Windows/System32)
  for file in "$XDG_CONFIG_HOME"/zsh/functions_win/*(N); do
    [[ -f $file ]] && source "$file"
  done
fi
