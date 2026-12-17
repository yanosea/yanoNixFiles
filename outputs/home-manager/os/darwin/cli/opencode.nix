# opencode's background service and config restart for the mac hosts
# linux restarts its service from X-Restart-Triggers; launchd has no such trigger.
# openclaw is the only agent stack that differs between the hosts, so the
# service and its restart live here instead of one host
{ lib, pkgs, ... }:
let
  # the same trees as linux's X-Restart-Triggers; a change in either moves this path
  configStamp = pkgs.writeText "opencode-config-stamp" ''
    ${builtins.path {
      path = ../../../../../configs/agents;
      name = "opencode-agents";
    }}
    ${builtins.path {
      path = ../../../../../configs/opencode;
      name = "opencode-config";
    }}
  '';
  # the cli starts its own `serve --service` when it finds none, and launchd
  # cannot take the port back while that stray lives, so KeepAlive would retry
  # forever. kill it first. this lives in a file, not an -lc argument, so the
  # pattern stays out of argv and pkill cannot match the shell running it
  # wait up to 90s for colima so the terraform MCP starts after docker is up
  service = pkgs.writeShellScript "opencode-service" ''
    /usr/bin/pkill -f '[s]erve --service' 2>/dev/null || true
    exec ${pkgs.zsh}/bin/zsh -lc '/bin/wait4path "$XDG_DATA_HOME/sops/OPENROUTER_PREMIUM_API_KEY" && export FIRECRAWL_API_KEY="$(cat "$XDG_DATA_HOME/sops/FIRECRAWL_API_KEY" 2>/dev/null)" OPENROUTER_API_KEY="$(cat "$XDG_DATA_HOME/sops/OPENROUTER_API_KEY" 2>/dev/null)" OPENROUTER_PREMIUM_API_KEY="$(cat "$XDG_DATA_HOME/sops/OPENROUTER_PREMIUM_API_KEY" 2>/dev/null)" TAVILY_API_KEY="$(cat "$XDG_DATA_HOME/sops/TAVILY_API_KEY" 2>/dev/null)"; for i in {1..90}; do docker info >/dev/null 2>&1 && break; sleep 1; done; exec ${pkgs.opencode}/bin/opencode serve --service'
  '';
in
{
  # activation
  home = {
    activation = {
      opencodeRestart = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        # a reload kept the old plugin store paths, so a config change restarts
        # the agent, which cuts sessions. only a running service needs it; with
        # none, launchd starts one with the env on the next login. the bracket
        # keeps the pattern from matching an inlined copy of this script. the
        # stamp moves only once the service runs the new trees, so a failed
        # restart is retried on the next switch
        stamp="''${XDG_STATE_HOME:-$HOME/.local/state}/opencode-config-stamp"
        if ! /usr/bin/cmp -s ${configStamp} "$stamp"; then
          current=1
          if /usr/bin/pgrep -f '[s]erve --service' >/dev/null 2>&1; then
            $DRY_RUN_CMD /bin/launchctl kickstart -k "gui/$(/usr/bin/id -u)/org.nix-community.home.opencode" \
              || { current=0; echo "opencode restart failed; run it by hand" >&2; }
          fi
          if [ "$current" = 1 ]; then
            $DRY_RUN_CMD mkdir -p "$(dirname "$stamp")"
            $DRY_RUN_CMD cp -f ${configStamp} "$stamp"
          fi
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
