yz() {
  local tmp cwd status
  tmp=$(mktemp -t "yazi-cwd.XXXXXX") || return 1
  command yazi "$@" --cwd-file="$tmp"
  status=$?
  cwd=$(<"$tmp")
  if [[ -n $cwd && $cwd != $PWD ]]; then
    cd -- "$cwd" || status=$?
  fi
  command rm -f -- "$tmp"
  return $status
}
