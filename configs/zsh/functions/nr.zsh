nr() {
  if (( $# == 0 )); then
    print -u2 -- "usage: nr <package> [args...]"
    return 2
  fi
  nix run "nixpkgs#$1" "${@:2}"
}
