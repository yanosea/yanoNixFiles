# home ai module
{ lib, pkgs, ... }:
{
  # home
  home = {
    packages = with pkgs; [
      agentsview
      anthy
      antigravity-cli
      browse
      claude-code
      claude-history
      claude-powerline
      codex
      deja-vu
      dsh
      dsh-code
      grok-build
      graphify
      kiro-cli
      # yanoMac builds its own in hosts/yanoMac/cli/openclaw.nix with discord bundled
      # cli only, so leave out the darwin app bundle
      (lib.lowPrio (openclaw.override { openclaw-app = null; }))
      opencode
      spec-kit
    ];
  };
}
