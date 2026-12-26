# lib
inputs:
let
  # import system and constant configurations
  systems = import ./systems.nix;
  constants = import ./constants.nix;
  # the args every system and home module set receives from the flake
  mkSpecialArgs =
    {
      homePath,
      hostname,
      username,
      ...
    }:
    {
      inherit
        homePath
        hostname
        inputs
        username
        ;
    };
  # the nixosSystem wiring both linux hosts share; each prepends its host module
  mkNixOsSystemWith =
    hostModule:
    args@{
      modules,
      system,
      ...
    }:
    inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [ hostModule ] ++ modules;
      specialArgs = mkSpecialArgs args;
    };
in
{
  # export system and constant configurations
  inherit (systems) supportedSystems getSystemConfig;
  inherit (constants) username;
  mkNixOsSystem = mkNixOsSystemWith inputs.lanzaboote.nixosModules.lanzaboote;
  mkNixOsWslSystem = mkNixOsSystemWith inputs.nixos-wsl.nixosModules.wsl;
  mkDarwinSystem =
    args@{
      modules,
      system,
      ...
    }:
    inputs.darwin.lib.darwinSystem {
      inherit modules system;
      specialArgs = mkSpecialArgs args;
    };
  mkHomeManagerConfiguration =
    args@{
      homePath,
      modules,
      overlays,
      system,
      username,
      ...
    }:
    inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = import inputs.nixpkgs {
        inherit overlays system;
        config = {
          allowUnfree = true;
        };
      };
      extraSpecialArgs = mkSpecialArgs args // {
        inherit system;
        # the claude model tier pins, shared by the claude and openclaw configs
        aiModels = import ./ai-models.nix;
        # the third-party agent packages every agent cli shares
        agentPackages = import ./agent-packages.nix { inherit (inputs.nixpkgs) lib; };
        # status messages shared with the apps
        messages = import ./messages.nix;
      };
      modules = modules ++ [
        inputs.sops-nix.homeManagerModules.sops
        {
          home = {
            inherit username;
            homeDirectory = "${homePath}/${username}";
          };
        }
      ];
    };
}
