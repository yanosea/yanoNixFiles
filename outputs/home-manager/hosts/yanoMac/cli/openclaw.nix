# home openclaw module
{
  agentPackages,
  config,
  inputs,
  lib,
  openclawFeeds,
  pkgs,
  username,
  ...
}:
let
  # the gateway listens here; the control ui is served off the same port
  gatewayPort = 18789;
  # the agents share my claude config, so they would load every plugin
  # settings.json enables. the ones marked `-openclaw` in
  # configs/agents/plugins.conf run hooks on every session and prompt, which
  # the agents should not get. grok has no such switch, so the list keeps
  # those packages out of grok altogether
  openclawExcludedClaudePlugins = agentPackages.openclawExcluded;
  # the claude on the gateway PATH, with a `--settings` file that turns those
  # plugins off above the user settings. a later `--settings` replaces this
  # one instead of merging with it, and openclaw's own one (on the runs it
  # restricts) already turns every hook off
  openclawClaude = pkgs.symlinkJoin {
    name = "${pkgs.claude-code.name}-openclaw";
    paths = [ pkgs.claude-code ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      rm "$out/bin/claude"
      makeWrapper ${pkgs.claude-code}/bin/claude "$out/bin/claude" \
        --add-flags "--settings ${
          (pkgs.formats.json { }).generate "openclaw-claude-settings.json" {
            enabledPlugins = lib.genAttrs openclawExcludedClaudePlugins (_: false);
          }
        }"
    '';
    meta = {
      mainProgram = "claude";
    };
  };
  launchdLabel = "com.steipete.openclaw.gateway";
  stateDir = "${config.xdg.stateHome}/openclaw";
  workspaceDir = "${config.home.homeDirectory}/ghq/github.com/${username}/openclaw/workspace";
  configPath = "${stateDir}/openclaw.json";
  logDir = "${config.home.homeDirectory}/Library/Logs/openclaw";
  logPath = "${logDir}/openclaw-gateway.log";
  profileBin = "${config.home.homeDirectory}/.nix-profile/bin";
  runtimeDir = "${stateDir}/runtime";
  runtimePlugins = {
    openclaw = ../../../../../configs/agents/hooks/bridges/openclaw;
    openclaw-power-guard = ../../../../../configs/agents/hooks/bridges/openclaw-power-guard;
    openclaw-premium-guard = ../../../../../configs/agents/hooks/bridges/openclaw-premium-guard;
    parallel = pkgs.openclawRuntimePlugins.parallel;
  };
  runtimeSkills = {
    agents-skills = ../../../../../configs/agents/skills;
    host-skills = ../skills;
    yomiyasu-skills = "${inputs.yomiyasu}/skills";
  };
  copyRuntime = kind: name: src: ''
    $DRY_RUN_CMD ${pkgs.coreutils}/bin/rm -rf "${runtimeDir}/${kind}/${name}"
    $DRY_RUN_CMD ${pkgs.coreutils}/bin/cp -R ${lib.escapeShellArg (toString src)} "${runtimeDir}/${kind}/${name}"
    $DRY_RUN_CMD ${pkgs.coreutils}/bin/chmod -R u+w "${runtimeDir}/${kind}/${name}"
  '';
  # beside the main workspace in the same repository
  # the private details live in the workspace skills AGENTS.md names, so the
  # prompt itself says nothing private. the check-in goes out through the
  # message tool into the day's thread, so the turn itself ends in `NO_REPLY`,
  # which discord does not deliver. the main session is long-lived, so the
  # prompt makes the agent load the skill again each turn; otherwise it skips
  # check-ins from stale context
  # feedsArgv <workspace>: the command a feeds job runs; its config is private
  # and sits in the workspace
  # main and dev run the same model as opencode's manager. a job that ran on
  # an oauth provider keeps that account in its `inferenceBinding`, and a later
  # change of provider here fails it ("incompatible with its recorded inference
  # account"); re-declaring keeps the binding, so `openclaw automations rm` it
  # and switch again
  # explore reads many files and reports; worker implements. deepseek writes
  # code better (Terminal-Bench 4.1 61.1 against 39.2 for 1017), and
  # haiku's price quintuples past 100K tokens
  # the opencode roles (configs/opencode/agents), as agents main and dev spawn
  # across agents: a child of the same agent keeps the parent's tools, so
  # only a separate agent can be read-only. each reads the AGENTS.md in its
  # workspace, which the openclaw repository keeps under helpers/
  # each helper may run its own model only, so neither `/model` nor a spawn
  # override moves it
  # main and dev run the same manager model, and a session may switch to
  # grok on the supergrok login (models.providers.xai) with `/model`
  # openrouter's provider routing per model, as opencode.jsonc sets it. 1214
  # sorts by price with fp8 and zdr; glm sorts by price with no provider pin,
  # quantization filter or zdr. sort keeps sticky routing and the prompt cache;
  # order turns it off
  # the xai login also turns these on, and they call api.x.ai, the separately
  # billed console, rather than the supergrok proxy. web_search stays:
  # tools.web.search pins it to parallel-free
  secretKeys = [
    # deepseek and glm, capped by month on openrouter
    "OPENROUTER_API_KEY"
    # the premium helpers' own key, with its own cap
    "OPENROUTER_PREMIUM_API_KEY"
    "OPENCLAW_DISCORD_BOT_TOKEN"
    "OPENCLAW_DISCORD_CHANNEL_ID"
    # keeps the channel id out of this public repository
    "OPENCLAW_DISCORD_DEV_CHANNEL_ID"
    "OPENCLAW_DISCORD_USER_ID"
    "OPENCLAW_GATEWAY_TOKEN"
  ];
  secretPath = key: "${stateDir}/secrets/${key}";
  # closes the daily threads (named yyyymmdd) older than today in the given
  # channels with the bot token. openclaw refuses Discord admin actions from
  # declared automations, so this runs as a plain command job instead.
  # DRY_RUN=1 only lists what it would close
  closeDailyThreads = pkgs.writeShellApplication {
    name = "openclaw-close-daily-threads";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
    ];
    text = ''
      if [ "$#" -lt 2 ]; then
        echo "usage: openclaw-close-daily-threads <token file> <channel id file>..." >&2
        exit 2
      fi
      token=$(cat -- "$1")
      shift
      api=https://discord.com/api/v10
      # discord: discord.com/developers/docs/reference#user-agent
      agent="DiscordBot (https://github.com/yanosea/yanoNixFiles, 1)"
      call() {
        curl -fsS --max-time 30 -H "Authorization: Bot $token" -H "User-Agent: $agent" "$@"
      }
      channels=()
      for file in "$@"; do
        channels+=("$(cat -- "$file")")
      done
      guild=$(call "$api/channels/''${channels[0]}" | jq -er .guild_id)
      today=$(TZ=Asia/Tokyo date +%Y%m%d)
      parents=$(printf '%s\n' "''${channels[@]}" | jq -R . | jq -sc .)
      active=$(call "$api/guilds/$guild/threads/active")
      mapfile -t old < <(jq -r --argjson parents "$parents" --arg today "$today" '
        .threads[]
        | select((.parent_id as $p | $parents | index($p)) and (.name | test("^[0-9]{8}$")) and .name < $today)
        | "\(.id) \(.name)"' <<<"$active")
      failed=0
      for line in "''${old[@]}"; do
        id=''${line%% *}
        if [ -n "''${DRY_RUN:-}" ]; then
          echo "would close $line"
        elif call -X PATCH -H "Content-Type: application/json" -d '{"archived":true}' "$api/channels/$id" | jq -e '.thread_metadata.archived == true' >/dev/null; then
          echo "closed $line"
        else
          echo "failed to close $line" >&2
          failed=1
        fi
        # stay well under discord's per-route rate limit
        sleep 1
      done
      exit "$failed"
    '';
  };
  # the token and channel id stay in the secret files; only their paths are
  # in the job's argv. each agent closes the threads of its own channel
  # sends a system event into a session and wakes it now. a job can wake
  # only the default agent's main session, so dev's session-bound turns go
  # through this instead
  wakeSession = pkgs.writeShellApplication {
    name = "openclaw-wake-session";
    text = ''
      if [ "$#" -ne 2 ]; then
        echo "usage: openclaw-wake-session <session key> <text>" >&2
        exit 2
      fi
      export OPENCLAW_CONFIG_PATH="${stateDir}/openclaw.json"
      export OPENCLAW_STATE_DIR="${stateDir}"
      ${lib.getExe openclawCli} system event --session-key "$1" --mode now --text "$2" </dev/null
    '';
  };
  # wakes an agent's main session for its check-in unless the workspace pauses
  # it. the agents' `checkin` skill writes `state/checkin-pause` (an epoch
  # second, or `off`) when asked to stay quiet, so a paused hour starts no
  # model turn at all. both agents check in from the session their
  # conversation lives in. the wake is an ordinary turn of that session, and
  # its reply goes to the session's discord channel unless it is exactly
  # `NO_REPLY`
  checkinGate = pkgs.writeShellApplication {
    name = "openclaw-checkin-gate";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      if [ "$#" -ne 3 ]; then
        echo "usage: openclaw-checkin-gate <workspace> <session key> <prompt>" >&2
        exit 2
      fi
      pause="$1/state/checkin-pause"
      if [ -f "$pause" ]; then
        until=$(head -n 1 -- "$pause")
        if [ "$until" = off ] || { [[ $until =~ ^[0-9]+$ ]] && [ "$(date +%s)" -lt "$until" ]; }; then
          echo "paused until $(sed -n 2p "$pause")"
          exit 0
        fi
        # the pause is over (or unreadable); the hour runs as usual
        rm -f -- "$pause"
      fi
      exec "${profileBin}/openclaw-wake-session" "$2" "$3"
    '';
  };
  # the Linux desktop on the wired LAN. the gateway sees only runtimePackages,
  # so the same command also goes to home.packages for the interactive shell
  yanoNixOsAddress = "192.168.11.3";
  yanoNixOsMac = "a8:a1:59:ac:10:fd";
  yanoNixOsPower = pkgs.writeShellApplication {
    name = "yano-nixos-power";
    runtimeInputs = [
      pkgs.openssh
      pkgs.wakeonlan
    ];
    text = ''
      if [ "$#" -ne 1 ]; then
        echo "usage: yano-nixos-power on|off|reboot|hibernate|suspend" >&2
        exit 2
      fi
      case "$1" in
        on)
          wakeonlan -i 192.168.11.255 ${yanoNixOsMac}
          ;;
        off|reboot|hibernate|suspend)
          case "$1" in
            off) action=poweroff ;;
            *) action=$1 ;;
          esac
          status=0
          ssh -o BatchMode=yes -o ConnectTimeout=5 \
            ${username}@${yanoNixOsAddress} \
            "sudo -n /run/current-system/sw/bin/systemctl $action" || status=$?
          if [ "$status" -eq 0 ]; then
            echo "$action requested for yanoNixOs"
          elif [ "$status" -eq 255 ]; then
            echo "SSH connection closed or failed (exit 255); if yanoNixOs was reachable, the $action request may still be in progress. Check the host before retrying." >&2
            exit 255
          else
            exit "$status"
          fi
          ;;
        *)
          echo "usage: yano-nixos-power on|off|reboot|hibernate|suspend" >&2
          exit 2
          ;;
      esac
    '';
  };
  # 2026.11.3 no longer bundles discord, and a plugin from `plugins.load.paths`
  # counts as external: its `message read` / `thread-list` from a cron or agent
  # turn reach only the conversation that turn runs in, so the skills could not
  # read yesterday's or today's thread. copy it under the gateway's
  # dist/extensions the way upstream bundles acpx (built without the peer
  # link), so the loader treats it as bundled. the module swaps in its
  # tool-filtered package only while `package` is the overlay's, so build that
  # one here
  openclawPackage =
    let
      discord = pkgs.callPackage "${inputs.openclaw}/nix/lib/openclaw-runtime-plugin.nix" {
        inherit (pkgs.openclawPackages) nodejs_24;
        linkOpenClawPeer = false;
      } (import "${inputs.openclaw}/nix/generated/openclaw-runtime-plugins").discord;
      gateway = pkgs.openclawPackages.openclaw-gateway.overrideAttrs (old: {
        installPhase = ''
          ${old.installPhase}
          discordRoot="$out/lib/node_modules/openclaw/dist/extensions/discord"
          mkdir -p "$discordRoot"
          cp -R ${discord}/. "$discordRoot/"
        '';
      });
    in
    (pkgs.openclawPackages.withTools {
      toolNamesOverride = null;
      excludeToolNames = lib.optionals config.programs.git.enable [ "git" ];
    }).openclaw.override
      {
        # `installApp = false` below, so skip fetching the unused app bundle
        openclaw-app = null;
        openclaw-gateway = gateway;
      };
  # 2026.12.12 makes the cli authenticate before it opens the gateway
  # websocket. the interactive shell exports the token from credentials.zsh
  # and the zsh function points at the gateway state, but a non-interactive
  # call (an agent's opencode session, a script) gets neither, so give the
  # cli both the way that function does
  openclawCli = pkgs.writeShellScriptBin "openclaw" ''
    state="''${OPENCLAW_STATE_DIR:-${stateDir}}"
    if [ -z "''${OPENCLAW_STATE_DIR:-}" ] && [ -d "$state" ]; then
      export OPENCLAW_STATE_DIR="$state"
    fi
    if [ -z "''${OPENCLAW_GATEWAY_TOKEN:-}" ] && [ -r "$state/secrets/OPENCLAW_GATEWAY_TOKEN" ]; then
      token="$(${pkgs.coreutils}/bin/cat "$state/secrets/OPENCLAW_GATEWAY_TOKEN")"
      if [ -n "$token" ]; then
        OPENCLAW_GATEWAY_TOKEN="$token"
        export OPENCLAW_GATEWAY_TOKEN
      fi
    fi
    # the nix package defaults this to 1; our config is a real file now
    export OPENCLAW_NIX_MODE=0
    exec "${openclawPackage}/bin/openclaw" "$@"
  '';
  runtimePackages = [
    openclawCli
    openclawFeeds
    openclawClaude
    pkgs.gh
    pkgs.gnupg
    pkgs.graphify
    pkgs.docker
    pkgs.grok-build
    pkgs.python3
    yanoNixOsPower
  ];
  planningRulesFile = pkgs.concatText "openclaw-rules.md" [
    ../../../../../configs/agents/ai-stack.md
    ../../../../../configs/agents/planning-and-delegation.md
  ];
  # the gateway reads its keys from the decrypted secret files at start.
  # without OPENCLAW_NIX_MODE the config file is ours to write.
  openclawGateway = pkgs.writeShellApplication {
    name = "openclaw-gateway";
    text = ''
      export HOME="${config.home.homeDirectory}"
      export PATH="${lib.makeBinPath runtimePackages}:$PATH"
      export OPENCLAW_CONFIG_PATH="${configPath}"
      export OPENCLAW_STATE_DIR="${stateDir}"
      export OPENCLAW_IMAGE_BACKEND="sips"
      export CLAWHUB_DISABLE_TELEMETRY="1"
      export OPENCLAW_NO_AUTO_UPDATE="1"
      export CLAUDE_CONFIG_DIR="${config.xdg.configHome}/claude"
      export LANG="ja_JP.UTF-8"
      export GROK_HOME="${config.xdg.configHome}/grok"
      export OPENCLAW_FEEDS="1"
      export COMMON_HOOK_PYTHON_DIR="${pkgs.python3}/bin"
      export OPENCLAW_PLANNING_RULES_FILE="${planningRulesFile}"
      # the nix package defaults this to 1; our config is a real file now
      export OPENCLAW_NIX_MODE=0
      OPENROUTER_API_KEY="$(${pkgs.coreutils}/bin/cat "${secretPath "OPENROUTER_API_KEY"}")"
      export OPENROUTER_API_KEY
      OPENROUTER_PREMIUM_API_KEY="$(${pkgs.coreutils}/bin/cat "${secretPath "OPENROUTER_PREMIUM_API_KEY"}")"
      export OPENROUTER_PREMIUM_API_KEY
      OPENCLAW_DISCORD_BOT_TOKEN="$(${pkgs.coreutils}/bin/cat "${secretPath "OPENCLAW_DISCORD_BOT_TOKEN"}")"
      export OPENCLAW_DISCORD_BOT_TOKEN
      OPENCLAW_DISCORD_CHANNEL_ID="$(${pkgs.coreutils}/bin/cat "${secretPath "OPENCLAW_DISCORD_CHANNEL_ID"}")"
      export OPENCLAW_DISCORD_CHANNEL_ID
      OPENCLAW_DISCORD_DEV_CHANNEL_ID="$(${pkgs.coreutils}/bin/cat "${secretPath "OPENCLAW_DISCORD_DEV_CHANNEL_ID"}")"
      export OPENCLAW_DISCORD_DEV_CHANNEL_ID
      OPENCLAW_DISCORD_USER_ID="$(${pkgs.coreutils}/bin/cat "${secretPath "OPENCLAW_DISCORD_USER_ID"}")"
      export OPENCLAW_DISCORD_USER_ID
      OPENCLAW_GATEWAY_TOKEN="$(${pkgs.coreutils}/bin/cat "${secretPath "OPENCLAW_GATEWAY_TOKEN"}")"
      export OPENCLAW_GATEWAY_TOKEN
      exec "${openclawPackage}/bin/openclaw" "$@"
    '';
  };
in
{
  # home
  home = {
    activation = {
      openclawDirs = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        $DRY_RUN_CMD ${pkgs.coreutils}/bin/mkdir -p "${stateDir}" "${stateDir}/secrets" "${workspaceDir}" "${logDir}" "${runtimeDir}"
        $DRY_RUN_CMD ${pkgs.coreutils}/bin/chmod 700 "${stateDir}/secrets"
      '';
      # one-time seed: replace the old Nix symlink with a real file, or lay
      # down the template on a fresh machine. after this Nix never writes it.
      openclawConfigSeed = lib.hm.dag.entryBetween [ "openclawLaunchdRelink" ] [ "openclawDirs" ] ''
        cfg="${configPath}"
        seeded=0
        if [ -L "$cfg" ]; then
          $DRY_RUN_CMD ${pkgs.coreutils}/bin/cp -L "$cfg" "$cfg.seed"
          $DRY_RUN_CMD ${pkgs.coreutils}/bin/rm -f "$cfg"
          $DRY_RUN_CMD ${pkgs.coreutils}/bin/mv "$cfg.seed" "$cfg"
          seeded=1
        elif [ ! -e "$cfg" ]; then
          $DRY_RUN_CMD ${pkgs.coreutils}/bin/cp ${./openclaw.seed.json} "$cfg"
          seeded=1
        fi
        if [ "$seeded" = 1 ] && [ -f "$cfg" ]; then
          $DRY_RUN_CMD ${pkgs.jq}/bin/jq \
            '.update.checkOnStart = false | .update.auto.enabled = false | .telemetry.enabled = false' \
            "$cfg" > "$cfg.seed" && $DRY_RUN_CMD ${pkgs.coreutils}/bin/mv "$cfg.seed" "$cfg"
          $DRY_RUN_CMD ${pkgs.coreutils}/bin/chmod 600 "$cfg"
        fi
      '';
      openclawDefaultsCleanup = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        $DRY_RUN_CMD /usr/bin/defaults delete ai.openclaw.mac openclaw.nixMode 2>/dev/null || true
      '';
      # copy the plugin and skill sources out of the store so the runtime
      # does not depend on store paths or NixMode's relaxed load checks
      openclawRuntimeCopies = lib.hm.dag.entryBetween [ "openclawLaunchdRelink" ] [ "openclawDirs" ] ''
        $DRY_RUN_CMD ${pkgs.coreutils}/bin/mkdir -p "${runtimeDir}/plugins" "${runtimeDir}/skills"
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (copyRuntime "plugins") runtimePlugins)}
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (copyRuntime "skills") runtimeSkills)}
      '';
      # sops-nix can only place a symlink and `$include` rejects one that
      # resolves out of the config root, so decrypt this one straight in
      openclawGuilds =
        lib.hm.dag.entryBetween [ "openclawLaunchdRelink" ] [ "generateAgeKey" "openclawDirs" ]
          ''
            dst="${stateDir}/guilds.json5"
            # a stale symlink here would redirect the write into the sops store
            $DRY_RUN_CMD ${pkgs.coreutils}/bin/rm -f "$dst"
            $DRY_RUN_CMD env SOPS_AGE_KEY_FILE="${config.xdg.configHome}/sops/age/keys.txt" \
              ${pkgs.sops}/bin/sops --decrypt \
              --extract '["OPENCLAW_DISCORD_GUILDS"]' \
              "${config.sops.defaultSopsFile}" >"$dst"
            $DRY_RUN_CMD ${pkgs.coreutils}/bin/chmod 600 "$dst"
          '';
      # openclaw hardcodes `.claude/projects` and never reads CLAUDE_CONFIG_DIR,
      # so it found no transcript and resumed no claude-cli session
      openclawClaudeProjects = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        link="${config.home.homeDirectory}/.claude/projects"
        $DRY_RUN_CMD ${pkgs.coreutils}/bin/mkdir -p "${config.xdg.configHome}/claude/projects" \
          "${config.home.homeDirectory}/.claude"
        # `ln` would nest the link inside a real directory left here
        if [ -d "$link" ] && [ ! -L "$link" ]; then
          $DRY_RUN_CMD ${pkgs.coreutils}/bin/mv "$link" "$link.$(${pkgs.coreutils}/bin/date +%s).bak"
        fi
        $DRY_RUN_CMD ${pkgs.coreutils}/bin/ln -sfn "${config.xdg.configHome}/claude/projects" "$link"
      '';
      # sops-nix decrypts onto a ram disk on darwin, so at login nothing it
      # places exists yet and launchd hands the gateway these paths verbatim
      openclawSecrets =
        lib.hm.dag.entryBetween [ "openclawLaunchdRelink" ] [ "generateAgeKey" "openclawDirs" ]
          ''
            dir="${stateDir}/secrets"
            $DRY_RUN_CMD ${pkgs.coreutils}/bin/mkdir -p "$dir"
            $DRY_RUN_CMD ${pkgs.coreutils}/bin/chmod 700 "$dir"
            for key in ${lib.concatStringsSep " " secretKeys}; do
              # a stale symlink here would redirect the write into the sops store
              $DRY_RUN_CMD ${pkgs.coreutils}/bin/rm -f "$dir/$key"
              $DRY_RUN_CMD env SOPS_AGE_KEY_FILE="${config.xdg.configHome}/sops/age/keys.txt" \
                ${pkgs.sops}/bin/sops --decrypt \
                --extract "[\"$key\"]" \
                "${config.sops.defaultSopsFile}" >"$dir/$key"
              $DRY_RUN_CMD ${pkgs.coreutils}/bin/chmod 600 "$dir/$key"
            done
          '';
      # upstream points this plist at `/nix/store`, a `noauto` volume a launchd
      # daemon mounts, so at login it can still be a dangling symlink
      openclawLaunchdRelink = lib.mkForce (
        lib.hm.dag.entryAfter [ "linkGeneration" ] ''
          plist="${config.home.homeDirectory}/Library/LaunchAgents/${launchdLabel}.plist"
          if [ -L "$plist" ]; then
            $DRY_RUN_CMD /bin/launchctl bootout "gui/$UID/${launchdLabel}" 2>/dev/null || true
            $DRY_RUN_CMD ${pkgs.coreutils}/bin/rm -f "$plist"
          fi
          # home-manager skips an unchanged plist, so restart for a new config
          $DRY_RUN_CMD /bin/launchctl kickstart -k "gui/$UID/${launchdLabel}" 2>/dev/null || true
        ''
      );
    };
    packages = [
      openclawCli
      openclawFeeds
      closeDailyThreads
      wakeSession
      checkinGate
      yanoNixOsPower
    ];
  };
  launchd.agents = {
    "${launchdLabel}" = {
      enable = true;
      config = {
        Label = launchdLabel;
        ProgramArguments = [
          "${openclawGateway}/bin/openclaw-gateway"
          "gateway"
          "--port"
          "${toString gatewayPort}"
        ];
        RunAtLoad = true;
        KeepAlive = true;
        WorkingDirectory = stateDir;
        StandardOutPath = logPath;
        StandardErrorPath = logPath;
        EnvironmentVariables = {
          HOME = config.home.homeDirectory;
          OPENCLAW_CONFIG_PATH = configPath;
          OPENCLAW_STATE_DIR = stateDir;
          OPENCLAW_IMAGE_BACKEND = "sips";
          CLAWHUB_DISABLE_TELEMETRY = "1";
          OPENCLAW_NO_AUTO_UPDATE = "1";
        };
      };
    };
  };
  # services
  services = {
    # the dev agent signs unattended with my key, so one passphrase entry has
    # to last until the next login. the agent still forgets it on restart
    gpg-agent = {
      defaultCacheTtl = 31536000;
      maxCacheTtl = 31536000;
    };
  };
}
