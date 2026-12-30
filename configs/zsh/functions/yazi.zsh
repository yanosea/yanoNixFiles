yz() {
  local tmp cwd rc
  tmp=$(mktemp -t "yazi-cwd.XXXXXX") || return 1
  command yazi "$@" --cwd-file="$tmp"
  rc=$?
  cwd=$(<"$tmp")
  if [[ -n $cwd && $cwd != $PWD ]]; then
    cd -- "$cwd" || rc=$?
  fi
  command rm -f -- "$tmp"
  return $rc
}
