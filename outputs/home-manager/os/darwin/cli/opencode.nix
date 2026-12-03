# opencode's background service and config reload for the mac hosts
# linux reloads its service from X-Reload-Triggers; launchd has no such trigger.
# openclaw is the only agent stack that differs between the hosts, so the
# service and its reload live here instead of one host
{ lib, pkgs, ... }:
let
  # the cli starts its own `serve --service` when it finds none, and launchd
  # cannot take the port back while that stray lives, so KeepAlive would retry
  # forever. kill it first. this lives in a file, not an -lc argument, so the
  # pattern stays out of argv and pkill cannot match the shell running it
  service = pkgs.writeShellScript "opencode-service" ''
    /usr/bin/pkill -f '[s]erve --service' 2>/dev/null || true
    exec ${pkgs.zsh}/bin/zsh -lc '/bin/wait4path "$XDG_DATA_HOME/sops/OPENCODE_PREMIUM_API_KEY" && export FIRECRAWL_API_KEY="$(cat "$XDG_DATA_HOME/sops/FIRECRAWL_API_KEY" 2>/dev/null)" OPENCODE_PREMIUM_API_KEY="$(cat "$XDG_DATA_HOME/sops/OPENCODE_PREMIUM_API_KEY" 2>/dev/null)" TAVILY_API_KEY="$(cat "$XDG_DATA_HOME/sops/TAVILY_API_KEY" 2>/dev/null)"; exec ${pkgs.opencode}/bin/opencode serve --service'
  '';
in
{
  # activation
  home = {
    activation = {
      opencodeReload = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        # a switch relinks the config trees, and only a running service needs
        # the reload; with none, reload would start a service without the env
        # the agent exports. `serve --service` survives a binary rename, and the
        # bracket keeps the pattern from matching an inlined copy of this script
        if /usr/bin/pgrep -f '[s]erve --service' >/dev/null 2>&1; then
          # activation has no terminal, and the cli reaches for one without the redirect
          $DRY_RUN_CMD ${pkgs.opencode}/bin/opencode reload </dev/null \
            || echo "opencode reload failed; run it by hand" >&2
        fi
      '';
    };
  };
  # launchd
  launchd = {
    enable = true;
    agents = {
      # without this agent the first cli to run spawns the service with its own
      # env, and a shell without the keys below leaves premium and firecrawl
      # unlisted until the service restarts
      opencode = {
        enable = true;
        config = {
          # the script above: pkill, then a login shell for the same PATH and
          # XDG dirs as a terminal. the firecrawl, premium and tavily keys are
          # otherwise only exported by interactive zsh, and wait4path waits for
          # sops-nix to decrypt them. `serve --service` stays in the foreground
          ProgramArguments = [ "${service}" ];
          KeepAlive = true;
          RunAtLoad = true;
          StandardErrorPath = "/tmp/opencode-service.error.log";
          StandardOutPath = "/tmp/opencode-service.log";
        };
      };
    };
  };
}
