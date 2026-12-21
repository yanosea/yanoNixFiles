# home irodori module (the voice: speaks openclaw's tagged replies)
{
  config,
  lib,
  pkgs,
  ...
}:
let
  dataRoot = "${config.home.homeDirectory}/.local/share/openclaw/irodori-tts";
  serverDir = "${dataRoot}/src/Irodori-TTS-Server";
  # the script reads its voice settings from the runtime data dir, so advice
  # and voice choices stay out of the repo
  irodori-say = pkgs.writeShellScriptBin "irodori-say" ''
    exec ${pkgs.python3}/bin/python3 ${pkgs.writeText "irodori-say.py" (builtins.readFile ./irodori-say.py)} "$@"
  '';
in
{
  # home
  home = {
    packages = [ irodori-say ];
    activation = {
      irodoriTtsDirs = lib.hm.dag.entryBefore [ "setupLaunchAgents" ] ''
        $DRY_RUN_CMD mkdir -p "${dataRoot}/logs" "${dataRoot}/voices" "${dataRoot}/hf" "${dataRoot}/uv-cache" "${dataRoot}/config"
      '';
    };
  };
  # programs
  programs = {
    openclaw = {
      config = {
        tts = {
          auto = "tagged";
          provider = "tts-local-cli";
          providers = {
            "tts-local-cli" = {
              command = "${irodori-say}/bin/irodori-say";
              args = [
                "{{Text}}"
                "{{OutputPath}}"
              ];
              outputFormat = "wav";
              # a freshly started model loads on the first request
              timeoutMs = 300000;
            };
          };
        };
      };
    };
  };
  # launchd
  launchd = {
    enable = true;
    agents = {
      irodori-tts-server = {
        enable = true;
        config = {
          ProgramArguments = [
            "${serverDir}/.venv/bin/python"
            "-m"
            "irodori_openai_tts"
          ];
          WorkingDirectory = serverDir;
          EnvironmentVariables = {
            IRODORI_HOST = "127.0.0.1";
            IRODORI_PORT = "10101";
            IRODORI_MODEL_DEVICE = "mps";
            IRODORI_CODEC_DEVICE = "mps";
            IRODORI_MODEL_PRECISION = "fp32";
            IRODORI_CODEC_PRECISION = "fp32";
            # the distilled meanflow checkpoint; its default is 4 steps, but
            # 40 keeps the 40-step RF voice quality while halving the time
            IRODORI_HF_CHECKPOINT = "Aratako/Irodori-TTS-v5-Small-MF";
            IRODORI_DEFAULT_NUM_STEPS = "40";
            IRODORI_PRELOAD = "true";
            IRODORI_MAX_CONCURRENT_SYNTHESIS = "1";
            IRODORI_EMPTY_CACHE_INTERVAL = "1";
            IRODORI_ALLOW_NO_REF_VOICE = "true";
            IRODORI_VOICES_DIR = "${dataRoot}/voices";
            HF_HOME = "${dataRoot}/hf";
            UV_CACHE_DIR = "${dataRoot}/uv-cache";
            IRODORI_SAY_CONFIG = "${dataRoot}/config/voice.json";
            PYTHONUNBUFFERED = "1";
            PATH = "${config.home.homeDirectory}/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin";
          };
          KeepAlive = true;
          RunAtLoad = true;
          StandardErrorPath = "${dataRoot}/logs/irodori-tts-server.err.log";
          StandardOutPath = "${dataRoot}/logs/irodori-tts-server.out.log";
        };
      };
    };
  };
}
