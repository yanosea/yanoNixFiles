# home whisper module (the ear: transcribes inbound voice for openclaw)
{
  pkgs,
  ...
}:
let
  # nixpkgs carries whisper.cpp but no ggml weights, so the model is pinned
  # here. `large-v3-turbo` is the balance point: multilingual accuracy close to
  # `large-v3` at a fraction of the runtime on Metal
  model = pkgs.fetchurl {
    name = "ggml-large-v3-turbo.bin";
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin";
    hash = "sha256-H8cPd0046xaZk6w5Huo1fvR8iHV+9y7llDh5t+jivGk=";
  };
in
{
  # home
  home = {
    packages = [
      pkgs.whisper-cpp
    ];
    # keep the model in the closure so the seeded openclaw.json can keep
    # pointing at its store path now that Nix no longer generates the config
    file.".local/share/openclaw/whisper/ggml-large-v3-turbo.bin".source = model;
  };
}
