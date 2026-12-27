#
# abbreviations
#

# git branch prune
gbp() {
  local current
  current=$(git rev-parse --abbrev-ref HEAD) || return 1
  git branch --merged --format='%(refname:short)' | grep -vxF -- "$current" | xargs -r git branch -d
}

# git branch fzf
gbf() {
  local branch
  branch=$(git branch -l | fzf | tr -d '* ') || return 0
  [[ -n $branch ]] && git switch "$branch"
}

# git repository fzf
grf() {
  local dir
  dir=$(ghq list -p | fzf) || return 0
  [[ -n $dir ]] && builtin cd -- "$dir"
}

# jj bookmark fzf
jbf() {
  local bookmark
  bookmark=$(jj bookmark list | fzf | awk '{print $1}') || return 0
  [[ -n $bookmark ]] && jj new "$bookmark"
}

if ! command -v abbrev-alias >/dev/null 2>&1; then
  return 0
fi

# alternatives
## cat alternative
abbrev-alias cat="bat"
## diff alternative
abbrev-alias diff="delta"
## ls alternative
abbrev-alias ls="eza --icons"
## tree alternative
abbrev-alias tree="eza --tree"
## rm alternative (safe delete)
abbrev-alias rm="trash"
## real rm
abbrev-alias rrm="rm"

# navigation
## cd to dotfiles
abbrev-alias dot="cd $HOME/ghq/github.com/yanosea/yanoNixFiles"
## z (cd previous directory)
abbrev-alias zz="z -"

# development tools
## fzf-make
abbrev-alias fm="fzf-make"
abbrev-alias fh="fzf-make history"
abbrev-alias fr="fzf-make repeat"
## git/github
### git hub dashboard
abbrev-alias ghd="gh-dash"
### git graph log
abbrev-alias ggl="git log --graph --all --oneline --decorate"
### jjui
abbrev-alias ju="jjui"
### lazygit
abbrev-alias lg="lazygit"
### lazyjj
abbrev-alias lj="lazyjj"

## editor
abbrev-alias nvimdiff="nvim -d"

# session management
## zellij
abbrev-alias zl="zellij"

# system management
if [[ "$OS" = "Linux" ]]; then
  ## systemctl-tui
  abbrev-alias st="systemctl-tui"
  ## reboot
  abbrev-alias reboot="sudo systemctl reboot"
  ## shutdown
  abbrev-alias shutdown="sudo systemctl poweroff"
fi

# applications
## rtty terminal
abbrev-alias rtty='rtty run zellij --font "PlemolJP Console NF"'
## trello
abbrev-alias trello="trello-tui -board yanoBoard"

# shell
## reload zsh
abbrev-alias reload="unset __HM_SESS_VARS_SOURCED __NIXOS_SET_ENVIRONMENT_DONE LD_LIBRARY_PATH && exec zsh"

# utilities
## nix-latest
abbrev-alias nixl="nix-latest"
## zmv (bulk rename)
abbrev-alias zmv="noglob zmv -W"
