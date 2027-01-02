# nix latest functions
_nix_latest_error() {
  printf '\033[31merror: %s\033[0m\n' "$*" >&2
}

_nix_latest_require_any() {
  local subcommand=$1
  if (( $2 == 0 )); then
    _nix_latest_error "$subcommand requires at least one package"
    return 1
  fi
}

_nix_latest_require_one() {
  local subcommand=$1
  if (( $2 != 1 )); then
    _nix_latest_error "$subcommand accepts only one package"
    return 1
  fi
}

_nix_latest_impure() {
  local subcommand=$1
  shift
  local -a args=(nix "$subcommand" --impure)
  local pkg
  for pkg in "$@"; do
    args+=("github:nixos/nixpkgs/master#$pkg")
  done
  NIXPKGS_ALLOW_UNFREE=1 "${args[@]}"
}

nix-latest() {
  # show help if no arguments provided
  if (( $# == 0 )); then
    nix-latest help
    return 0
  fi
  # check subcommand
  case "$1" in
      # package execution
    run|shell)
      shift
      _nix_latest_require_any run "$#" || return 1
      _nix_latest_impure shell "$@"
      ;;
      # search packages
    search)
      shift
      nix search "github:nixos/nixpkgs/master" "$@"
      ;;
      # development environment
    develop|dev)
      shift
      _nix_latest_require_one develop "$#" || return 1
      nix develop "github:nixos/nixpkgs/master#$1"
      ;;
      # build package
    build)
      shift
      _nix_latest_require_any build "$#" || return 1
      _nix_latest_impure build "$@"
      ;;
      # run once
    run-once)
      shift
      _nix_latest_require_one run-once "$#" || return 1
      NIXPKGS_ALLOW_UNFREE=1 nix run --impure "github:nixos/nixpkgs/master#$1"
      ;;
      # show package info
    show|info)
      shift
      _nix_latest_require_one show "$#" || return 1
      nix derivation show "github:nixos/nixpkgs/master#$1"
      ;;
      # evaluate expression
    eval)
      shift
      nix eval "github:nixos/nixpkgs/master#$*"
      ;;
      # flake operations
    flake)
      shift
      nix flake "$@" "github:nixos/nixpkgs/master"
      ;;
      # show build log
    log)
      shift
      _nix_latest_require_one log "$#" || return 1
      nix log "github:nixos/nixpkgs/master#$1"
      ;;
      # show help
    help|-h|--help)
      echo "nix-latest - use latest nixpkgs (master branch)"
      echo ""
      echo "usage:"
      echo "  nix-latest run <pkg>       - run package in shell"
      echo "  nix-latest search <term>   - search packages"
      echo "  nix-latest develop <pkg>   - enter development shell"
      echo "  nix-latest build <pkg>     - build package"
      echo "  nix-latest run-once <pkg>  - run package once"
      echo "  nix-latest show <pkg>      - show package info"
      echo "  nix-latest eval <expr>     - evaluate expression"
      echo "  nix-latest log <pkg>       - show build log"
      echo "  nix-latest flake <cmd>     - flake commands"
      echo "  nix-latest help            - show this help"
      ;;
      # unknown subcommand error
    *)
      _nix_latest_error "unknown subcommand '$1'"
      echo "run 'nix-latest help' for usage information" >&2
      return 1
      ;;
  esac
}
