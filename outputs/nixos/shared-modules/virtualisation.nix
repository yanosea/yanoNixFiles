# nixos virtualisation module
{ lib, pkgs, ... }:
{
  # virtualisation
  virtualisation = {
    docker = {
      enable = true;
      rootless = {
        enable = true;
        setSocketVariable = true;
      };
    };
  };
  # docker-rootless.nix applies `wantedBy = [ "default.target" ]` to every
  # non-root user session (no per-user opt-out), so greetd's "greeter"
  # session also tries to start it and fails with "No subuid ranges found".
  # Disable the global autostart and start it explicitly from the real
  # user's Hyprland session instead (see configs/hypr/hyprland.lua).
  systemd = {
    services = {
      docker = {
        # dockerd prefers nft and warns when the unit PATH lacks it
        path = [ pkgs.nftables ];
      };
    };
    user = {
      services = {
        docker = {
          # dockerd prefers nft and warns when the unit PATH lacks it
          path = [ pkgs.nftables ];
          wantedBy = lib.mkForce [ ];
        };
      };
    };
  };
}
