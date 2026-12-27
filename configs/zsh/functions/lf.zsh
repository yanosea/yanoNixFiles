lf() {
  local tmp target status
  tmp=$(mktemp) || return 1
  command lf -command "map Q \$echo \$PWD >${(q)tmp}; lf -remote \"send \$id quit\"" "$@"
  status=$?
  target=
  if [[ -s $tmp ]]; then
    target=$(<"$tmp")
  fi
  if [[ -n $target && $target != $PWD ]]; then
    cd -- "$target" || status=$?
  fi
  command rm -f -- "$tmp"
  return $status
}
