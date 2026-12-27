#
# path environment settings
#

typeset -U path
path+=("$HOME/.local/bin")

# ghq
: "${GHQ_ROOT:=$HOME/ghq}"
export GHQ_ROOT
