# darwin status bar module (borders + sketchybar)
{
  config,
  pkgs,
  lib,
  ...
}:
let
  sbar-lua = pkgs.stdenv.mkDerivation rec {
    pname = "SbarLua";
    version = "2024-08-13";
    src = pkgs.fetchFromGitHub {
      owner = "FelixKratz";
      repo = pname;
      rev = "437bd2031da38ccda75827cb7548e7baa4aa9978";
      sha256 = "sha256-F0UfNxHM389GhiPQ6/GFbeKQq5EvpiqQdvyf7ygzkPg=";
    };
    buildInputs = with pkgs; [
      gcc
      lua5_4
      readline
    ];
    installPhase = ''
      mkdir -p $out/bin
      cp ./bin/sketchybar.so $out/bin/
    '';
    meta = with lib; {
      description = "SketchyBar Lua Plugin";
      homepage = "https://github.com/FelixKratz/SbarLua";
      platforms = platforms.darwin;
    };
  };
  # both agents start at login, restart on exit and log to /tmp under their name
  mkAgent = name: program: path: {
    enable = true;
    config = {
      ProgramArguments = [
        program
      ];
      EnvironmentVariables = {
        PATH = path;
      };
      KeepAlive = true;
      RunAtLoad = true;
      StandardErrorPath = "/tmp/${name}.error.log";
      StandardOutPath = "/tmp/${name}.log";
    };
  };
in
{
  # home
  home = {
    packages = with pkgs; [
      jankyborders
      nowplaying-cli
      sbar-lua
      sketchybar
      switchaudio-osx
    ];
  };
  # launchd
  launchd = {
    enable = true;
    agents = {
      borders =
        mkAgent "borders" "${pkgs.jankyborders}/bin/borders"
          "${config.home.homeDirectory}/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin";
      # /opt/homebrew/bin is needed for `aerospace`, which items/spaces.lua shells out to
      sketchybar =
        mkAgent "sketchybar" "${pkgs.sketchybar}/bin/sketchybar"
          "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/bin:/bin:/usr/sbin:/sbin:${config.home.homeDirectory}/.nix-profile/bin:/nix/var/nix/profiles/default/bin";
    };
  };
}
