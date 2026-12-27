# nix latest functions
_nix_latest_error() {
  printf '\033[31merror: %s\033[0m\n' "$*" >&2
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
      if (( $# == 0 )); then
        _nix_latest_error "run requires at least one package"
        return 1
      fi
      local -a args=(nix shell --impure)
      local pkg
      for pkg in "$@"; do
        args+=("github:nixos/nixpkgs/master#$pkg")
      done
      NIXPKGS_ALLOW_UNFREE=1 "${args[@]}"
      ;;
      # search packages
    search)
      shift
      nix search "github:nixos/nixpkgs/master" "$@"
      ;;
      # development environment
    develop|dev)
      shift
      if (( $# == 1 )); then
        nix develop "github:nixos/nixpkgs/master#$1"
      else
        _nix_latest_error "develop accepts only one package"
        return 1
      fi
      ;;
      # build package
    build)
      shift
      if (( $# == 0 )); then
        _nix_latest_error "build requires at least one package"
        return 1
      fi
      local -a args=(nix build --impure)
      local pkg
      for pkg in "$@"; do
        args+=("github:nixos/nixpkgs/master#$pkg")
      done
      NIXPKGS_ALLOW_UNFREE=1 "${args[@]}"
      ;;
      # run once
    run-once)
      shift
      if (( $# == 1 )); then
        NIXPKGS_ALLOW_UNFREE=1 nix run --impure "github:nixos/nixpkgs/master#$1"
      else
        _nix_latest_error "run-once accepts only one package"
        return 1
      fi
      ;;
      # show package info
    show|info)
      shift
      if (( $# == 1 )); then
        nix derivation show "github:nixos/nixpkgs/master#$1"
      else
        _nix_latest_error "show accepts only one package"
        return 1
      fi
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
      if (( $# == 1 )); then
        nix log "github:nixos/nixpkgs/master#$1"
      else
        _nix_latest_error "log accepts only one package"
        return 1
      fi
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
