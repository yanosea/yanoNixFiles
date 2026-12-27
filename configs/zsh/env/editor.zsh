#
# editor environment settings
#

# editor preference: nvim > vim > vi
if [[ -z ${EDITOR:-} && -z ${VISUAL:-} ]]; then
  if (( $+commands[nvim] )); then
    export EDITOR=nvim VISUAL=nvim
  elif (( $+commands[vim] )); then
    export EDITOR=vim VISUAL=vim
  else
    export EDITOR=vi VISUAL=vi
  fi
fi
: "${EDITOR:=$VISUAL}"
: "${VISUAL:=$EDITOR}"
export EDITOR VISUAL
