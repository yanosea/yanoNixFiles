#
# interactive shell settings
#

# check if running interactively
[[ $- != *i* ]] && return
# default prompt (may be overridden by starship)
PROMPT='[%n@%m %~]$ '
# create zsh state directories if they don't exist
for _state_dir in zsh less node starship; do
  [[ -d "$XDG_STATE_HOME/$_state_dir" ]] || command mkdir -p -- "$XDG_STATE_HOME/$_state_dir"
done
unset _state_dir
# gpg tty configuration for pinentry
if [[ -t 0 ]]; then
  gpg_tty=$(command tty 2>/dev/null)
  [[ $gpg_tty == /* ]] && export GPG_TTY=$gpg_tty
  unset gpg_tty
fi
# history configuration
HISTFILE=$XDG_STATE_HOME/zsh/.zhistory
HISTSIZE=10000
SAVEHIST=10000
# zsh options
## navigation
setopt auto_cd   # easy cd
setopt mark_dirs # add slash to directories
## completion
setopt complete_in_word  # completion in typing
setopt magic_equal_subst # completion with equal
## interface
setopt no_beep         # beep off
setopt correct         # correct typo
setopt print_eight_bit # japanese file name
setopt IGNORE_EOF      # disable C-d (10 consecutive EOFs still exit)
## globbing
setopt extendedglob
## history
setopt HIST_IGNORE_DUPS  # ignore duplicate entries
setopt HIST_IGNORE_SPACE # ignore entries starting with space
setopt SHARE_HISTORY     # share history between sessions
setopt HIST_FCNTL_LOCK   # use fcntl for locking
# completion styling
## let fzf-tab show candidates instead of zsh's completion menu
zstyle ":completion:*" menu no
## case insensitive completion
zstyle ":completion:*" matcher-list "m:{a-zA-Z}={A-Za-z}"
# autoloads
autoload -Uz zmv
# load custom functions
_zsh_config_dir=${ZDOTDIR:-$HOME/.config/zsh}
for _zsh_function in "$_zsh_config_dir"/functions/*.zsh(N); do
  [[ -f $_zsh_function ]] && source "$_zsh_function"
done
unset _zsh_config_dir _zsh_function
