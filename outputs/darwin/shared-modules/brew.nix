# darwin brew module
{
  # homebrew
  homebrew = {
    enable = true;
    onActivation = {
      autoUpdate = true;
      cleanup = "zap";
      # a failed upgrade (a cask whose download is gone) aborts the whole
      # activation, so `nix run .#update` upgrades in a step of its own that
      # only warns
      upgrade = false;
      extraEnv = {
        HOMEBREW_NO_REQUIRE_TAP_TRUST = "1";
      };
    };
    brews = [
      "yqrashawn/goku/goku"
      "pinentry-mac"
    ];
    casks = [
      "ableton-live-suite"
      "anomalyco/tap/hex"
      "antigravity"
      "appcleaner"
      "arc"
      "bitwarden"
      "bitwig-studio"
      "blackhole-16ch"
      "blender"
      "chatgpt"
      "chrome-remote-desktop-host"
      "claude"
      "contexts"
      "coteditor"
      "daisydisk"
      "deepseek-harness"
      "easyfind"
      "font-sf-mono"
      "font-sf-pro"
      "github@beta"
      "google-chrome"
      "google-drive"
      "homerow"
      "karabiner-elements"
      "libreoffice"
      "libreoffice-language-pack"
      "mediosz/tap/swipeaerospace"
      "microsoft-auto-update"
      "nikitabobko/tap/aerospace"
      "obs"
      "omnidisksweeper"
      "opencode-desktop"
      "processing"
      "qmk-toolbox"
      "raycast"
      "readdle-spark"
      "rustdesk"
      "sf-symbols"
      "sonic-pi"
      "splice"
      "spotify"
      "supercollider"
      "the-unarchiver"
      "touchdesigner"
      "vesktop"
      "via"
      "visual-studio-code"
      "vivaldi"
      "wezterm"
      "yksr-melt/Meltype/meltype"
    ];
    taps = [
      "anomalyco/tap"
      "mediosz/tap"
      "nikitabobko/tap"
      {
        name = "yksr-melt/Meltype";
        clone_target = "https://github.com/yksr-melt/Meltype.git";
        trusted = true;
      }
      "yqrashawn/goku"
    ];
  };
}
