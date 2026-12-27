#
# programming languages environment settings
#

typeset -U path

# deno
path+=("$HOME/.deno/bin")
# go
: "${GOPATH:=$HOME/go}"
export GOPATH
path+=("$GOPATH/bin")
# node/pnpm
: "${PNPM_HOME:=$XDG_DATA_HOME/pnpm}"
export PNPM_HOME
path+=("$PNPM_HOME")
# python/pyenv
: "${PYENV_ROOT:=$HOME/.pyenv}"
export PYENV_ROOT
path+=("$PYENV_ROOT/bin")
# rust/cargo
path+=("$HOME/.cargo/bin")
