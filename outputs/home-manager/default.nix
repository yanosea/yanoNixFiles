# home-manager configurations
{ username, ... }@inputs:
let
  lib = import ../../lib inputs;
  inherit (lib) mkHomeManagerConfiguration getSystemConfig;
  overlays = import ../../overlays inputs;

  # the system each os type builds for
  systemsByOs = {
    darwin = "aarch64-darwin";
    nixos = "x86_64-linux";
  };

  # host configurations mapping: the os type each host runs
  hostConfigs = {
    yanoNixOs = "nixos";
    yanoNixOsWsl = "nixos";
    yanoMac = "darwin";
    yanoMacBook = "darwin";
  };

  # helper function to create home-manager configuration
  mkHostHomeConfig =
    hostname: osType:
    let
      systemConfig = getSystemConfig systemsByOs.${osType};
    in
    mkHomeManagerConfiguration {
      modules = [
        ./shared-modules
        ../${osType}/${hostname}/home.nix
      ];
      inherit hostname username overlays;
      inherit (systemConfig) system homePath;
    };
in
# generate configurations for all hosts
inputs.nixpkgs.lib.mapAttrs' (hostname: osType: {
  name = "${username}@${hostname}";
  value = mkHostHomeConfig hostname osType;
}) hostConfigs
