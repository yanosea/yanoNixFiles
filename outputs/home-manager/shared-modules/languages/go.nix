# home go module
{
  config,
  lib,
  messages,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.home.languages.go;
in
{
  options = {
    home = {
      languages = {
        go = {
          syncGoPackages = mkOption {
            type = types.bool;
            default = if builtins.getEnv "EXPERIMENTAL_MODE" == "1" then false else true;
            description = "sync Go packages during activation";
          };
        };
      };
    };
  };
  config = mkMerge [
    {
      # home
      home = {
        packages = with pkgs; [
          cobra-cli
          go-swag
          go
          goreleaser
          gotests
          gotools
          mockgen
        ];
      };
    }
    (mkIf cfg.syncGoPackages {
      # home
      home = {
        activation = {
          syncGoPackages =
            let
              goPackages = [
                "github.com/arrow2nd/jisyo@latest"
                "github.com/giannimassi/trello-tui@latest"
                "github.com/koki-develop/clive@latest"
                "github.com/nao1215/gup@latest"
                "github.com/sheepla/longgopher@latest"
                "github.com/sheepla/og@latest"
                "github.com/skanehira/rtty@latest"
                "github.com/Songmu/gocredits/cmd/gocredits@latest"
                "github.com/wadey/gocovmerge@latest"
                "github.com/yanosea/jrp/v2/app/presentation/api/jrp-server@latest"
                "github.com/yanosea/jrp/v2/app/presentation/cli/jrp@latest"
                "github.com/yanosea/mindnum/v2/app/presentation/cli/mindnum@latest"
                "github.com/yanosea/spotlike/app/presentation/cli/spotlike@latest"
              ];
              script = pkgs.writeShellScript "sync-go-packages" ''
                set -euo pipefail
                export GOPATH="${config.home.homeDirectory}/go"
                export GOBIN="$GOPATH/bin"
                export PATH="${pkgs.gcc}/bin:${pkgs.git}/bin:${pkgs.go}/bin:$GOBIN:$PATH"
                export CC="${pkgs.gcc}/bin/gcc"
                for pkg in ${builtins.concatStringsSep " " goPackages}; do
                  ${pkgs.go}/bin/go install "$pkg"
                done
                if [ -x "$GOBIN/gup" ]; then
                  echo "found gup at $GOBIN/gup, running update..."
                  "$GOBIN/gup" update
                fi
              '';
            in
            lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              ${messages.blank}
              ${messages.step {
                start = "update go packages...";
                done = "update go packages done!";
                body = "${script}";
              }}
            '';
        };
      };
    })
  ];
}
