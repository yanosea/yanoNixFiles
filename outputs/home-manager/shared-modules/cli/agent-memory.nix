# agent memory shared between the hosts
{
  config,
  lib,
  pkgs,
  username,
  ...
}:
let
  cfg = config.agentMemory;
  memory = "${config.xdg.dataHome}/agent-memory";
  # one SYNCTHING_DEVICE_ID_<HOST> key per host in sops. key names are plain
  # text in the encrypted file; the values exist only after activation
  deviceIdKeys = lib.concatMap (
    line:
    let
      match = builtins.match "(SYNCTHING_DEVICE_ID_[A-Z0-9]+):.*" line;
    in
    lib.optional (match != null) (builtins.head match)
  ) (lib.splitString "\n" (builtins.readFile config.sops.defaultSopsFile));
  secretPath = key: config.sops.secrets.${key}.path;
  registerPeers = pkgs.writeShellApplication {
    name = "agent-memory-peers";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      jq
      libxml2
    ];
    text = builtins.readFile ./agent-memory-peers.sh;
  };
  environment = {
    MEMORY_DIR = memory;
    PEER_ID_FILES = lib.concatMapStringsSep "\n" (
      key: "${lib.toLower (lib.removePrefix "SYNCTHING_DEVICE_ID_" key)}=${secretPath key}"
    ) (lib.remove cfg.deviceIdKey deviceIdKeys);
    SELF_ID_FILE = lib.optionalString (cfg.deviceIdKey != null) (secretPath cfg.deviceIdKey);
    # where home-manager's syncthing module keeps config.xml
    SYNCTHING_CONFIG_DIR =
      if pkgs.stdenv.hostPlatform.isDarwin then
        "${config.home.homeDirectory}/Library/Application Support/Syncthing"
      else
        "${config.xdg.stateHome}/syncthing";
  };
in
{
  options = {
    agentMemory = {
      deviceIdKey = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "sops key holding this host's syncthing device id";
      };
    };
  };
  config = {
    assertions = [
      {
        assertion = cfg.deviceIdKey == null || lib.elem cfg.deviceIdKey deviceIdKeys;
        message = "agentMemory.deviceIdKey: ${toString cfg.deviceIdKey} is not in the sops file";
      }
    ];
    # home
    home = {
      activation = {
        # <repo>/.agents/memory points at the synced notes of that repository; ai
        # keeps its notes in aistudio's own store, and its copy here is an old one
        linkAgentMemory = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          for notes in "${memory}"/*/; do
            name=$(basename "$notes")
            repo="$HOME/ghq/github.com/${username}/$name"
            [ "$name" = ai ] || [ ! -f "$notes/MEMORY.md" ] || [ ! -d "$repo" ] && continue
            [ -e "$repo/.agents/memory" ] || [ -L "$repo/.agents/memory" ] && continue
            run mkdir -p "$repo/.agents"
            run ln -s "''${notes%/}" "$repo/.agents/memory"
          done
        '';
      };
    };
    # launchd
    launchd = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      agents = {
        agent-memory-peers = {
          enable = true;
          config = {
            ProgramArguments = [ (lib.getExe registerPeers) ];
            # the sops file path changes the plist, so a new id runs it again
            EnvironmentVariables = environment // {
              SOPS_FILE = "${config.sops.defaultSopsFile}";
            };
            RunAtLoad = true;
            StandardOutPath = "${config.home.homeDirectory}/Library/Logs/Syncthing/agent-memory-peers.log";
            StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/Syncthing/agent-memory-peers.log";
          };
        };
      };
    };
    # services
    services = {
      syncthing = {
        enable = true;
        # the peers and the folder are registered by agent-memory-peers
        overrideDevices = false;
        overrideFolders = false;
        settings = {
          options = {
            urAccepted = -1;
          };
        };
      };
    };
    # sops
    sops = {
      secrets = lib.genAttrs deviceIdKeys (_: { });
    };
    # systemd
    systemd = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      user = {
        services = {
          agent-memory-peers = {
            Unit = {
              Description = "Register the agent memory syncthing peers";
              Requires = [ "syncthing.service" ];
              After = [
                "sops-nix.service"
                "syncthing.service"
                "syncthing-init.service"
              ];
              # run again when a device id changes
              X-Restart-Triggers = [ "${config.sops.defaultSopsFile}" ];
            };
            Service = {
              Type = "oneshot";
              RemainAfterExit = true;
              Environment = lib.mapAttrsToList (name: value: builtins.toJSON "${name}=${value}") environment;
              ExecStart = lib.getExe registerPeers;
            };
            Install = {
              WantedBy = [ "default.target" ];
            };
          };
        };
      };
    };
  };
}
