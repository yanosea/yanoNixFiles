# home openclaw module
{
  agentPackages,
  config,
  hostname,
  inputs,
  lib,
  openclawFeeds,
  pkgs,
  system,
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
  launchdLabel = config.programs.openclaw.launchd.label;
  stateDir = "${config.xdg.stateHome}/openclaw";
  workspaceDir = "${config.home.homeDirectory}/ghq/github.com/${username}/openclaw/workspace";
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
  devWorkspaceDir = "${config.home.homeDirectory}/ghq/github.com/${username}/openclaw/workspace-dev";
  # the private details live in the workspace skills AGENTS.md names, so the
  # prompt itself says nothing private. the check-in goes out through the
  # message tool into the day's thread, so the turn itself ends in `NO_REPLY`,
  # which discord does not deliver. the main session is long-lived, so the
  # prompt makes the agent load the skill again each turn; otherwise it skips
  # check-ins from stale context
  checkinPrompt = "Read the SKILL.md of the check-in skill named in AGENTS.md now (it may have changed), read today's thread, and send exactly one check-in with the message tool unless that skill says to stay silent. Then reply exactly NO_REPLY.";
  # feedsArgv <workspace>: the command a feeds job runs; its config is private
  # and sits in the workspace
  feedsArgv =
    workspace:
    lib.escapeShellArg (
      builtins.toJSON [
        "${profileBin}/openclaw-feeds"
        "${workspace}/skills/feeds/config.json"
      ]
    );
  # main and dev run the same model as opencode's manager. a job that ran on
  # an oauth provider keeps that account in its `inferenceBinding`, and a later
  # change of provider here fails it ("incompatible with its recorded inference
  # account"); re-declaring keeps the binding, so `openclaw automations rm` it
  # and switch again
  managerModel = "openrouter/deepseek/deepseek-v4.1-flash-1214";
  # explore reads many files and reports; worker implements. deepseek writes
  # code better (Terminal-Bench 4.1 61.1 against 39.2 for 1017), and
  # haiku's price quintuples past 100K tokens
  exploreModel = managerModel;
  workerModel = managerModel;
  reviewerModel = "openrouter/z-ai/glm-5.3-flash";
  premiumOpus = "openrouter-premium/anthropic/claude-opus-5.5";
  premiumFable = "openrouter-premium/anthropic/claude-fable-5.2";
  # the opencode roles (configs/opencode/agents), as agents main and dev spawn
  # across agents: a child of the same agent keeps the parent's tools, so
  # only a separate agent can be read-only. each reads the AGENTS.md in its
  # workspace, which the openclaw repository keeps under helpers/
  readOnly = [
    "write"
    "edit"
    "apply_patch"
    "exec"
    "process"
    "code_execution"
  ];
  helperRoles = {
    explore = {
      name = "read-only research";
      model = exploreModel;
      deny = readOnly;
    };
    worker = {
      name = "isolated implementation";
      model = workerModel;
      deny = [ ];
    };
    # deliberates the way forward and the helper-usage policy; never edits. it is
    # an input to the manager, not a second planner, so it runs the manager's model
    smart = {
      name = "approach deliberation";
      model = managerModel;
      deny = readOnly;
    };
    # the opencode planner: reads and plans before any edit, never edits. like
    # opencode's plan mode, it runs the manager's model; deepseek-v4-pro was not
    # better on the coding benchmarks and used 22x the allowance per output token
    planner = {
      name = "read-only planning";
      model = managerModel;
      deny = readOnly;
    };
    # another family than the manager, so it does not favour its own output
    reviewer = {
      name = "independent read-only review";
      model = reviewerModel;
      deny = readOnly;
    };
    # premium models on their own key, behind a fresh discord approval each
    # time (configs/agents/hooks/bridges/openclaw-premium-guard keys on these
    # names)
    premium-opus = {
      name = "premium planning and review";
      model = premiumOpus;
      deny = readOnly;
    };
    premium-opus-heavy = {
      name = "premium heavy implementation";
      model = premiumOpus;
      deny = [ ];
    };
    premium-fable-architect = {
      name = "premium design decisions";
      model = premiumFable;
      deny = readOnly;
    };
  };
  helperIds = owner: map (role: "${owner}-${role}") (builtins.attrNames helperRoles);
  # each helper may run its own model only, so neither `/model` nor a spawn
  # override moves it
  helpers =
    owner:
    lib.mapAttrs' (
      role: spec:
      lib.nameValuePair "${owner}-${role}" {
        name = "${owner}-${role}: ${spec.name}";
        workspace = "${config.home.homeDirectory}/ghq/github.com/${username}/openclaw/helpers/${owner}-${role}";
        inherit (spec) model;
        modelPolicy = {
          allow = [ spec.model ];
        };
        tools = lib.optionalAttrs (spec.deny != [ ]) { inherit (spec) deny; };
      }
    ) helperRoles;
  # main and dev run the same manager model, and a session may switch to
  # grok on the supergrok login (models.providers.xai) with `/model`
  managerPolicy = {
    allow = [
      managerModel
      "xai/grok-4.7"
    ];
  };
  # openrouter's provider routing per model, as opencode.jsonc sets it. only,
  # not order: order turns off sticky routing and with it the prompt cache
  routing = only: zdr: {
    provider = {
      inherit only;
    }
    // lib.optionalAttrs zdr { inherit zdr; };
  };
  # the xai login also turns these on, and they call api.x.ai, the separately
  # billed console, rather than the supergrok proxy. web_search stays:
  # tools.web.search pins it to parallel-free
  xaiConsoleTools = {
    deny = [
      "x_search"
      "code_execution"
    ];
  };
  secretKeys = [
    # deepseek and glm, capped by month on openrouter
    "OPENROUTER_API_KEY"
    # the premium helpers' own key, with its own cap and guardrail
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
  closeThreadsArgv =
    channel:
    lib.escapeShellArg (
      builtins.toJSON [
        "${profileBin}/openclaw-close-daily-threads"
        (secretPath "OPENCLAW_DISCORD_BOT_TOKEN")
        (secretPath channel)
      ]
    );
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
      export OPENCLAW_NIX_MODE=1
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
  checkinGateArgv =
    workspace: sessionKey:
    lib.escapeShellArg (
      builtins.toJSON [
        "${profileBin}/openclaw-checkin-gate"
        workspace
        sessionKey
        checkinPrompt
      ]
    );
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
  # `imports` is resolved before the module system settles, so the `pkgs`
  # module argument cannot be used to build one. take a bare nixpkgs instead
  patchPkgs = inputs.nixpkgs.legacyPackages.${system};
  # upstream declares every provider record open — zod `.catchall` for tts,
  # typebox `additionalProperties: true` for talk — because the provider keys
  # come from the extensions, not the core schema. nix-openclaw's generator
  # drops that tail, so the options it emits accept `apiKey` and nothing else
  # and `tts.providers."tts-local-cli".command` fails to evaluate. restore the
  # freeform tail on the six records that have it upstream; the count is
  # asserted so a regenerated file cannot quietly stop matching
  openclawSrc = patchPkgs.runCommand "nix-openclaw-freeform-providers" { } ''
    ${patchPkgs.coreutils}/bin/cp -r ${inputs.openclaw} $out
    ${patchPkgs.coreutils}/bin/chmod -R u+w $out
    ${patchPkgs.lib.getExe patchPkgs.python3} - "$out/nix/generated/openclaw-config-options.nix" <<'PY'
    import re, sys, pathlib

    path = pathlib.Path(sys.argv[1])
    text = path.read_text()
    # `apiKey` as the first field is what marks the open provider records
    # (tts x4, talk x2). `models.providers` and `secrets.providers` share the
    # shape but are closed upstream, and lead with a different field
    pattern = re.compile(
        r"(providers = lib\.mkOption \{\n\s*type = t\.nullOr "
        r"\(t\.attrsOf \(t\.submodule \{) (options = \{\n\s*apiKey = )"
    )
    text, count = pattern.subn(r"\1 freeformType = t.attrsOf t.anything; \2", text)
    if count != 6:
        raise SystemExit(f"expected 6 open provider records, patched {count}")
    path.write_text(text)
    PY
  '';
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
      cfg = config.programs.openclaw;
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
      toolNamesOverride = cfg.toolNames;
      excludeToolNames = lib.unique (
        cfg.excludeTools ++ lib.optionals config.programs.git.enable [ "git" ]
      );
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
    exec "${openclawPackage}/bin/openclaw" "$@"
  '';
in
{
  imports = [
    "${openclawSrc}/nix/modules/home-manager/openclaw.nix"
  ];
  # home
  home = {
    activation = {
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
      # openclaw has no config surface for scheduled jobs: `cron` in the schema
      # only carries global behaviour, and the jobs shipped by features declare
      # themselves in code. so the jobs these workspaces want are declared from
      # here instead, where it is reviewable and survives a rebuild.
      # `--declaration-key` is an upsert: re-running this updates the existing
      # job in place rather than adding a second one, so activation is safe to
      # repeat. that key is the job's identity — renaming it creates a second
      # job and orphans the first, so it has to stay put. after
      # setupLaunchAgents, which is what loads a changed plist: before it the
      # gateway still has the old env and refuses a job whose model needs a new key
      openclawAutomations = lib.hm.dag.entryAfter [ "openclawLaunchdRelink" "setupLaunchAgents" ] ''
        # without the env the cli reads its own default config, points at
        # `ws://` and never reaches this gateway. the redirections matter just
        # as much: the cli reaches for the terminal, and activation does not
        # always own one, so a bare call earns SIGTTOU and suspends the switch
        openclaw() {
          ${lib.getExe openclawCli} "$@" \
            </dev/null >/dev/null 2>&1
        }
        # the gateway answers reads before each agent's startup inspection
        # ends, and refuses writes with UNAVAILABLE until then
        declareAutomation() {
          for _ in $(${pkgs.coreutils}/bin/seq 1 30); do
            if openclaw automations add "$@"; then
              return 0
            fi
            ${pkgs.coreutils}/bin/sleep 2
          done
          return 1
        }
        export OPENCLAW_CONFIG_PATH="${stateDir}/openclaw.json"
        export OPENCLAW_STATE_DIR="${stateDir}"
        # the cli's paired device token holds operator.read and write only,
        # and `automations add` needs operator.admin. the shared token is what
        # the gateway's own command jobs authenticate with
        OPENCLAW_GATEWAY_TOKEN="$(${pkgs.coreutils}/bin/cat "${secretPath "OPENCLAW_GATEWAY_TOKEN"}")"
        export OPENCLAW_GATEWAY_TOKEN
        # the gateway was just kicked; the cli talks to it over the socket, so
        # wait for it to answer before declaring anything
        ready=""
        for _ in $(${pkgs.coreutils}/bin/seq 1 30); do
          if openclaw automations list; then
            ready=1
            break
          fi
          ${pkgs.coreutils}/bin/sleep 1
        done
        devChannel="${secretPath "OPENCLAW_DISCORD_DEV_CHANNEL_ID"}"
        if [ -z "$ready" ]; then
          echo "openclaw gateway did not answer; skipped declaring automations" >&2
        else
          # the main session, not an isolated one: an isolated run would sit
          # apart from the conversation it continues
          if ! $DRY_RUN_CMD declareAutomation \
            --name daily-thread \
            --display-name "Daily thread" \
            --declaration-key workspace:daily-thread \
            --cron "0 0 * * *" --tz Asia/Tokyo --exact \
            --session main \
            --system-event "Use the daily-thread skill."; then
            echo "failed to declare the daily-thread automation" >&2
          fi
          # a minute after the new threads open, close the older daily ones
          # in each agent's own channel
          if ! $DRY_RUN_CMD declareAutomation \
            --name close-daily-threads \
            --display-name "Close daily threads" \
            --declaration-key workspace:close-daily-threads \
            --agent main \
            --cron "1 0 * * *" --tz Asia/Tokyo --exact \
            --no-deliver \
            --timeout-seconds 300 \
            --command-argv ${closeThreadsArgv "OPENCLAW_DISCORD_CHANNEL_ID"}; then
            echo "failed to declare the close-daily-threads automation" >&2
          fi
          if ! $DRY_RUN_CMD declareAutomation \
            --name dev-close-daily-threads \
            --display-name "Dev close daily threads" \
            --declaration-key workspace-dev:close-daily-threads \
            --agent dev \
            --cron "1 0 * * *" --tz Asia/Tokyo --exact \
            --no-deliver \
            --timeout-seconds 300 \
            --command-argv ${closeThreadsArgv "OPENCLAW_DISCORD_DEV_CHANNEL_ID"}; then
            echo "failed to declare the dev-close-daily-threads automation" >&2
          fi
          # the hourly check-in: `checkin-gate` wakes main's session on the hour
          # unless mizuki has paused the check-ins (dev-checkin-gate below does
          # the same for dev). 7 and 19 belong to `trends`, the 0:00 one comes
          # from the daily-thread skill once the thread is up, and none from 1
          # to 5
          if ! $DRY_RUN_CMD declareAutomation \
            --name checkin-gate \
            --display-name "Check-in gate" \
            --declaration-key workspace:checkin-gate \
            --agent main \
            --cron "0 6,8-18,20-23 * * *" --tz Asia/Tokyo --exact \
            --no-deliver \
            --timeout-seconds 60 \
            --command-argv ${checkinGateArgv workspaceDir "agent:main:main"}; then
            echo "failed to declare the checkin-gate automation" >&2
          fi
          # main's feeds reached mizuki only through the check-ins, so they went
          # quiet with them; like dev-trends, an isolated turn posts them to
          # today's thread at 7 and 19 whether or not the check-ins are paused
          mainChannel="${secretPath "OPENCLAW_DISCORD_CHANNEL_ID"}"
          if [ ! -s "$mainChannel" ]; then
            echo "missing $mainChannel; skipped declaring the trends automation" >&2
          elif ! $DRY_RUN_CMD declareAutomation \
            --name trends \
            --display-name "Trends" \
            --declaration-key workspace:trends \
            --agent main \
            --cron "0 7,19 * * *" --tz Asia/Tokyo --exact \
            --session isolated \
            --no-deliver --channel discord \
            --to "channel:$(${pkgs.coreutils}/bin/cat "$mainChannel")" \
            --message "Use the onee-trends skill."; then
            echo "failed to declare the trends automation" >&2
          fi
          # the feeds jobs run openclaw-feeds with no model turn. the scheduler
          # kills a command after 10 minutes by default, and the grok sections
          # alone may take 20. GROK_HOME is where grok signs in, and
          # OPENCLAW_FEEDS keeps my grok hooks out of the run. once each morning:
          # the grok sections have to fit the plan's weekly allowance
          if ! $DRY_RUN_CMD declareAutomation \
            --name feeds \
            --display-name "Feeds" \
            --declaration-key workspace:feeds \
            --agent main \
            --cron "0 6 * * *" --tz Asia/Tokyo --exact \
            --no-deliver \
            --timeout-seconds 1800 \
            --command-argv ${feedsArgv workspaceDir} \
            --command-env "GROK_HOME=${config.xdg.configHome}/grok" \
            --command-env OPENCLAW_FEEDS=1; then
            echo "failed to declare the feeds automation" >&2
          fi
          if ! $DRY_RUN_CMD declareAutomation \
            --name dev-feeds \
            --display-name "Dev feeds" \
            --declaration-key workspace-dev:feeds \
            --agent dev \
            --cron "0 6 * * *" --tz Asia/Tokyo --exact \
            --no-deliver \
            --timeout-seconds 1800 \
            --command-argv ${feedsArgv devWorkspaceDir} \
            --command-env "GROK_HOME=${config.xdg.configHome}/grok" \
            --command-env OPENCLAW_FEEDS=1; then
            echo "failed to declare the dev-feeds automation" >&2
          fi
          # the dev jobs post with the message tool into today's thread, so
          # nothing is delivered from the final reply. `--to` stays because
          # it is what gives the run its current channel; an empty id would
          # leave the run with no channel to post in. the hour lead on
          # dev-trends leaves dev-feeds time to refresh the file it reads
          if [ ! -s "$devChannel" ]; then
            echo "missing $devChannel; skipped declaring the dev jobs" >&2
          else
            # dev's daily model catalogue watch: after dev-feeds (6:00) and
            # before dev-trends (7:00), so a new model is evaluated before the
            # day's threads fill. the skill decides, and says nothing when the
            # catalogue did not change
            if ! $DRY_RUN_CMD declareAutomation \
              --name dev-models-watch \
              --display-name "Dev models watch" \
              --declaration-key workspace-dev:models-watch \
              --agent dev \
              --cron "30 6 * * *" --tz Asia/Tokyo --exact \
              --session isolated \
              --timeout-seconds 600 \
              --no-deliver --channel discord \
              --to "channel:$(${pkgs.coreutils}/bin/cat "$devChannel")" \
              --message "Use the models-watch skill."; then
              echo "failed to declare the dev models-watch automation" >&2
            else
              # add has no failure-alert flags, so edit the declared job in place
              modelsWatchId="$(${lib.getExe openclawCli} automations list --json </dev/null 2>/dev/null | ${pkgs.jq}/bin/jq -r '.jobs[]? | select(.declarationKey == "workspace-dev:models-watch") | .id // empty' | ${pkgs.coreutils}/bin/head -n 1)" || true
              if [ -n "$modelsWatchId" ]; then
                modelsWatchEdited=""
                for _ in $(${pkgs.coreutils}/bin/seq 1 10); do
                  if $DRY_RUN_CMD ${lib.getExe openclawCli} automations edit "$modelsWatchId" \
                    --failure-alert --failure-alert-mode announce \
                    --failure-alert-channel discord \
                    --failure-alert-to "channel:$(${pkgs.coreutils}/bin/cat "$devChannel")" \
                    --failure-alert-cooldown 1h </dev/null >/dev/null 2>&1; then
                    modelsWatchEdited=1
                    break
                  fi
                  ${pkgs.coreutils}/bin/sleep 1
                done
                if [ -z "$modelsWatchEdited" ]; then
                  echo "failed to set failure alert on dev-models-watch" >&2
                fi
              else
                echo "missing dev-models-watch job id; skipped failure alert" >&2
              fi
            fi
            if ! $DRY_RUN_CMD declareAutomation \
              --name dev-trends \
              --display-name "Dev trends" \
              --declaration-key workspace-dev:dev-trends \
              --agent dev \
              --cron "0 7,19 * * *" --tz Asia/Tokyo --exact \
              --session isolated \
              --no-deliver --channel discord \
              --to "channel:$(${pkgs.coreutils}/bin/cat "$devChannel")" \
              --message "Use the dev-trends skill."; then
              echo "failed to declare the dev-trends automation" >&2
            fi
            # dev's 0:00 turn is an ordinary isolated agent turn, not a wake:
            # a command wake reaches the gateway as a turn with an internal
            # identity, and that turn's Discord admin calls (thread-create) are
            # refused with "Gateway requester authority changed". `--to` gives
            # the run its channel; the skill takes the thread id from memory
            if ! $DRY_RUN_CMD declareAutomation \
              --name dev-daily-thread-wake \
              --display-name "Dev daily thread" \
              --declaration-key workspace-dev:daily-thread-wake \
              --agent dev \
              --cron "0 0 * * *" --tz Asia/Tokyo --exact \
              --session isolated \
              --no-deliver --channel discord \
              --to "channel:$(${pkgs.coreutils}/bin/cat "$devChannel")" \
              --message "Use the daily-thread skill."; then
              echo "failed to declare the dev-daily-thread-wake automation" >&2
            fi
            # dev's hourly check-in, woken in dev's own session by the gate.
            # 7 and 19 belong to dev-trends, 0 is the daily-thread skill's, and
            # none from 1 to 5
            if ! $DRY_RUN_CMD declareAutomation \
              --name dev-checkin-gate \
              --display-name "Dev check-in gate" \
              --declaration-key workspace-dev:checkin-gate \
              --agent dev \
              --cron "0 6,8-18,20-23 * * *" --tz Asia/Tokyo --exact \
              --no-deliver \
              --timeout-seconds 60 \
              --command-argv ${checkinGateArgv devWorkspaceDir "agent:dev:main"}; then
              echo "failed to declare the dev-checkin-gate automation" >&2
            fi
            # the updater opens the flake.lock pr around 5:00 and darwin takes
            # up to two hours, so by 7:00 the run has settled either way.
            # 07:30, not 07:00: dev-trends opens the day thread at 07:00, and
            # two turns racing to create it is what produced the duplicate
            if ! $DRY_RUN_CMD declareAutomation \
              --name dev-triage-update-pr \
              --display-name "Dev triage update PR" \
              --declaration-key workspace-dev:triage-update-pr \
              --agent dev \
              --cron "30 7 * * *" --tz Asia/Tokyo --exact \
              --session isolated \
              --no-deliver --channel discord \
              --to "channel:$(${pkgs.coreutils}/bin/cat "$devChannel")" \
              --message "Use the triage-update-pr skill."; then
              echo "failed to declare the dev-triage-update-pr automation" >&2
            fi
          fi
        fi
      '';
      # upstream points this plist at `/nix/store`, a `noauto` volume a launchd
      # daemon mounts, so at login it can still be a dangling symlink
      openclawLaunchdRelink = lib.mkForce (
        lib.hm.dag.entryAfter [ "linkGeneration" "openclawConfigFiles" ] ''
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
  # services
  services = {
    # the dev agent signs unattended with my key, so one passphrase entry has
    # to last until the next login. the agent still forgets it on restart
    gpg-agent = {
      defaultCacheTtl = 31536000;
      maxCacheTtl = 31536000;
    };
  };
  # programs
  programs = {
    openclaw = {
      enable = true;
      package = openclawCli;
      # the mac app ships as a bundle of ~80k files, and upstream places it
      # through `home.file` with `recursive = true`, so every rebuild relinked
      # all of them one at a time — 99% of this generation's links and most of
      # `make home`'s wall clock. nothing here uses the gui; the gateway runs
      # under launchd, which this does not touch
      installApp = false;
      # sessions, sqlite and logs; the generated config sits here too
      inherit stateDir;
      # keeps the persona files out of this public repo; `bootstrapFiles` stays
      # unset because it would rewrite them on every activation. activation
      # mkdirs this, so put the repository here before the first switch
      inherit workspaceDir;
      # the generated wrapper cats a value that names a file, unless the key
      # ends in _FILE; openclaw itself would take the path as the secret
      environment = {
        OPENROUTER_API_KEY = secretPath "OPENROUTER_API_KEY";
        OPENROUTER_PREMIUM_API_KEY = secretPath "OPENROUTER_PREMIUM_API_KEY";
        OPENCLAW_DISCORD_BOT_TOKEN = secretPath "OPENCLAW_DISCORD_BOT_TOKEN";
        OPENCLAW_DISCORD_CHANNEL_ID = secretPath "OPENCLAW_DISCORD_CHANNEL_ID";
        OPENCLAW_DISCORD_DEV_CHANNEL_ID = secretPath "OPENCLAW_DISCORD_DEV_CHANNEL_ID";
        OPENCLAW_DISCORD_USER_ID = secretPath "OPENCLAW_DISCORD_USER_ID";
        # launchd inherits no login shell, and the claude cli keeps its
        # credentials here rather than in its default ~/.claude
        CLAUDE_CONFIG_DIR = "${config.xdg.configHome}/claude";
        # without a fixed token every paired client drops on restart
        OPENCLAW_GATEWAY_TOKEN = secretPath "OPENCLAW_GATEWAY_TOKEN";
        # launchd sets no locale, and the agents count characters: with none,
        # `wc -m` counts bytes
        LANG = "ja_JP.UTF-8";
        # the agents ask grok about x; it signs in from here, and my grok hooks
        # skip when this is set instead of editing the dotfiles repository
        GROK_HOME = "${config.xdg.configHome}/grok";
        OPENCLAW_FEEDS = "1";
        # the common hooks need python 3.11 or later, and openclaw puts
        # /usr/bin first in PATH. a directory, because the wrapper would cat a
        # file path into the value
        COMMON_HOOK_PYTHON_DIR = "${pkgs.python3}/bin";
        # the shared ai stack and planning rules, which opencode reads from
        # `instructions`; the common-hooks bridge appends this to the prompt.
        # `_FILE` keeps the wrapper from catting the path into the value
        OPENCLAW_PLANNING_RULES_FILE = "${pkgs.concatText "openclaw-rules.md" [
          ../../../../../configs/agents/ai-stack.md
          ../../../../../configs/agents/planning-and-delegation.md
        ]}";
      };
      # the subscription route delegates to the claude cli. gpg lets the dev
      # agent sign its commits as me: branch protection rejects unsigned ones.
      # openclaw-feeds is there for an agent to refresh its feeds by hand. gh
      # is for the dev agent's PR and CI checks: job turns get only this path
      runtimePackages = [
        openclawFeeds
        openclawClaude
        pkgs.gh
        pkgs.gnupg
        # the graphify skill calls its cli
        pkgs.graphify
        pkgs.grok-build
        # yomiyasu's linter
        pkgs.python3
        # yano-nixos-power: wake, power and sleep the Linux desktop
        yanoNixOsPower
      ];
      config = {
        agents = {
          defaults = {
            model = {
              primary = managerModel;
            };
            modelPolicy = managerPolicy;
            # the bundled openrouter provider forwards params.provider; the
            # custom premium one only merges extra_body into the request
            models = {
              ${managerModel}.params = routing [ "fireworks" ] false;
              # built-in openrouter skips serviceTier as OpenAI-only shaping;
              # extra_body merges service_tier into the request for fireworks flex
              ${reviewerModel}.params = (routing [ "fireworks" ] false) // {
                extra_body = {
                  service_tier = "flex";
                };
              };
              # bedrock and vertex are opus's only zdr endpoints
              ${premiumOpus}.params.extra_body = routing [ "amazon-bedrock" "google-vertex" ] true;
              # no zdr endpoint; anthropic keeps it up to 30 days without training
              ${premiumFable}.params.extra_body = routing [ "anthropic" ] false;
            };
            # children are leaves, like opencode's subagents; a run has no
            # time limit by default
            subagents = {
              maxSpawnDepth = 1;
              maxConcurrent = 2;
              maxChildrenPerAgent = 3;
              runTimeoutSeconds = 900;
            };
            # 2026.11.3 drops the `default` marker; main owns the system turns
            systemAgent = {
              agentId = "main";
            };
          };
          ownership = "explicit";
          # the helpers carry no binding, so neither cron nor discord reaches
          # them
          entries = {
            main = {
              workspace = workspaceDir;
              # main answers with voice without waiting for tts tags; the
              # host-wide /tts prefs file is shared by every agent and would
              # voice dev too, so keep the switch per agent here and leave
              # dev on the global tagged mode
              tts = {
                auto = "always";
              };
              tools = xaiConsoleTools;
              # requireAgentId keeps it from spawning copies of itself
              subagents = {
                allowAgents = helperIds "main";
                requireAgentId = true;
                # the shared rules make delegation mandatory; this widens the
                # prefer guidance from the canonical main session to every
                # session of this agent. It does not enforce.
                delegationMode = "prefer";
              };
            };
            dev = {
              workspace = devWorkspaceDir;
              # dev replies stay text-only; never voice them
              tts = {
                auto = "off";
              };
              tools = xaiConsoleTools;
              subagents = {
                allowAgents = helperIds "dev";
                requireAgentId = true;
                delegationMode = "prefer";
              };
            };
          }
          // helpers "main"
          // helpers "dev";
        };
        # the dev channel and its threads go to the dev agent; everything
        # else falls to main
        bindings = [
          {
            agentId = "dev";
            match = {
              channel = "discord";
              peer = {
                kind = "channel";
                id = "\${OPENCLAW_DISCORD_DEV_CHANNEL_ID}";
              };
            };
          }
          {
            agentId = "main";
            match = {
              channel = "discord";
              accountId = "*";
            };
          }
        ];
        commands = {
          # only pairing registers a command owner, and an allowlisted sender
          # counts as approved without the handshake, so none was ever
          # recorded and every owner-only command came back unauthorized.
          # the pairing bootstrap writes the owner into the config too, which
          # nix owns here, so it could not have landed either way
          ownerAllowFrom = [ "discord:\${OPENCLAW_DISCORD_USER_ID}" ];
          # the only sender that reaches this gateway is already the owner, so
          # the second allowlist layer has nothing left to keep out
          allowFrom = {
            discord = [ "*" ];
          };
          # the rest of the chat commands that ship disabled. `/config`,
          # `/mcp` and `/plugins` persist into `openclaw.json`, which is a
          # read-only nix symlink here, so those read fine and fail on write
          bash = true;
          config = true;
          debug = true;
          mcp = true;
          plugins = true;
        };
        gateway = {
          # reachable from the home lan; the fixed token and this origin list are
          # what a non-loopback bind requires
          bind = "lan";
          controlUi = {
            allowedOrigins = [
              "https://${hostname}.local:${toString gatewayPort}"
              "https://${hostname}:${toString gatewayPort}"
            ];
          };
          # the ios app refuses full access over plaintext lan `ws://` and
          # silently pairs limited, so `operator.admin` is unreachable without
          # this. `autoGenerate` writes a self-signed pair on first start when
          # both files are missing; the phone has to accept that cert once
          tls = {
            enabled = true;
            autoGenerate = true;
            certPath = "${stateDir}/gateway-tls.crt";
            keyPath = "${stateDir}/gateway-tls.key";
          };
        };
        memory = {
          search = {
            # threads and dms are separate sessions, so recall across them is the
            # only way the agent carries context between them
            rememberAcrossConversations = true;
            # unset means openai embeddings, which this gateway has no key for:
            # every sync aborted. keyword search needs nothing, and trigram
            # lets it match japanese, which has no spaces to split on
            provider = "none";
            store = {
              fts = {
                tokenizer = "trigram";
              };
            };
          };
        };
        models = {
          providers = {
            # openai-compatible on the premium key. a custom route gets no
            # prompt-cache hints, so anthropic caches nothing here; the helpers
            # run rarely enough for that
            openrouter-premium = {
              api = "openai-completions";
              baseUrl = "https://openrouter.ai/api/v1";
              apiKey = {
                source = "env";
                provider = "default";
                id = "OPENROUTER_PREMIUM_API_KEY";
              };
              models = [
                {
                  id = "anthropic/claude-opus-5.5";
                  name = "Claude Opus 5.5";
                  reasoning = true;
                  input = [
                    "text"
                    "image"
                  ];
                  contextWindow = 1000000;
                  maxTokens = 128000;
                  cost = {
                    input = 4;
                    output = 20;
                    cacheRead = 0.2;
                  };
                }
                {
                  id = "anthropic/claude-fable-5.2";
                  name = "Claude Fable 5.2";
                  reasoning = true;
                  input = [
                    "text"
                    "image"
                  ];
                  contextWindow = 1000000;
                  # openrouter reserves credit for the whole output limit, and
                  # 128k of fable's output outran a small balance
                  maxTokens = 32000;
                  cost = {
                    input = 8;
                    output = 40;
                    cacheRead = 0.2;
                  };
                }
              ];
            };
            # what `openclaw models auth login --provider xai --method oauth`
            # would write here if this file were not nix-managed: the
            # supergrok route rather than the console api (api.x.ai). the
            # sign-in sits in each agent's own auth store; openclaw does not
            # read the grok cli's
            xai = {
              baseUrl = "https://cli-chat-proxy.grok.com/v1";
              api = "openai-responses";
              auth = "oauth";
              models = [
                {
                  id = "grok-4.7";
                  name = "Grok 4.7";
                  reasoning = true;
                  input = [
                    "text"
                    "image"
                  ];
                  # the window the grok cli's catalog lists for this route
                  contextWindow = 256000;
                  maxTokens = 64000;
                  # list prices; the turns draw on the weekly allowance the
                  # feeds share
                  cost = {
                    input = 2;
                    output = 6;
                    cacheRead = 0.5;
                    cacheWrite = 0;
                  };
                }
              ];
            };
          };
        };
        plugins = {
          # Use the complete source directory: per-file Home Manager symlinks
          # escape the plugin root and fail OpenClaw's path-safety validation.
          load = {
            paths = [
              "${runtimeDir}/plugins/openclaw"
              "${runtimeDir}/plugins/openclaw-power-guard"
              "${runtimeDir}/plugins/openclaw-premium-guard"
              "${runtimeDir}/plugins/parallel"
            ];
          };
          # bundled but off until named here
          entries = {
            "common-hooks" = {
              enabled = true;
              hooks = {
                allowConversationAccess = true;
              };
            };
            "power-guard" = {
              enabled = true;
            };
            "premium-guard" = {
              enabled = true;
            };
            # carries parallel-free, which needs no key; no apiKey here, so
            # its paid `parallel` provider stays unusable
            "parallel" = {
              enabled = true;
            };
            # OpenCode was retired; keep its provider plugin off
            "opencode" = {
              enabled = false;
            };
            "active-memory" = {
              enabled = true;
            };
            "discord" = {
              enabled = true;
            };
            "document-extract" = {
              enabled = true;
            };
            # 2026.11.3 asks for these to keep the tool's model parameters
            "llm-task" = {
              enabled = true;
              llm = {
                allowAuthProfileOverride = true;
                allowModelOverride = true;
              };
            };
            "logbook" = {
              enabled = true;
            };
            "memory-wiki" = {
              enabled = true;
            };
            "migrate-claude" = {
              enabled = true;
            };
            "oc-path" = {
              enabled = true;
            };
            "policy" = {
              enabled = true;
            };
            "web-readability" = {
              enabled = true;
            };
            "workboard" = {
              enabled = true;
            };
          };
        };
        session = {
          groupScope = "main";
        };
        talk = {
          agentId = "main";
        };
        # a custom stateDir excludes home skill roots. use the shared source
        # directly: home-manager's per-file symlinks escape the skill root.
        skills = {
          load = {
            extraDirs = [
              "${runtimeDir}/skills/agents-skills"
              "${runtimeDir}/skills/host-skills"
              "${runtimeDir}/skills/yomiyasu-skills"
            ];
          };
        };
        tools = {
          # the two agents keep separate workspaces and memories; neither
          # should be able to drive the other
          agentToAgent = {
            enabled = false;
          };
          # parallel's free search mcp, no key and no bill. a key-free
          # provider never wins auto-detection, so it has to be named, and a
          # named one gets no fallback: a failed search fails rather than
          # moving on. the pin also keeps the xai login (or a key added
          # later) from routing searches to a billed provider such as grok
          web = {
            search = {
              enabled = true;
              provider = "parallel-free";
            };
          };
          elevated = {
            enabled = true;
            allowFrom = {
              discord = [
                "\${OPENCLAW_DISCORD_USER_ID}"
              ];
            };
          };
        };
        channels = {
          discord = {
            enabled = true;
            # an allowlisted sender counts as approved, so no pairing handshake
            allowFrom = [
              "\${OPENCLAW_DISCORD_USER_ID}"
            ];
            dmPolicy = "allowlist";
            # brings premium-guard's approvals to discord as buttons, in the
            # channel the request came from rather than a dm; the approvers
            # are commands.ownerAllowFrom
            execApprovals = {
              enabled = true;
              target = "channel";
            };
            # with streaming off, text the model writes between tool calls ends
            # up in the reply. progress mode files it as the headline of a
            # temporary status message, deleted once the reply lands. no
            # narration: its filler costs extra model calls. no label: the
            # default is an english "Working" while the turn runs
            streaming = {
              mode = "progress";
              progress = {
                label = false;
                narration = false;
              };
            };
            # a thread otherwise starts blank; seed it from the channel it grew out of
            thread = {
              inheritParent = true;
            };
            # keyed by the numeric server id, which ${VAR} cannot template out
            guilds = {
              "$include" = "${stateDir}/guilds.json5";
            };
            token = {
              source = "env";
              provider = "default";
              id = "OPENCLAW_DISCORD_BOT_TOKEN";
            };
          };
        };
      };
    };
  };
}
