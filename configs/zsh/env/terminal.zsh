#
# terminal environment settings
#

# history file locations for various applications
## less
: "${LESSHISTFILE:=$XDG_STATE_HOME/less/.lesshst}"
export LESSHISTFILE
## node
: "${NODE_REPL_HISTORY:=$XDG_STATE_HOME/node/.node_repl_history}"
export NODE_REPL_HISTORY
