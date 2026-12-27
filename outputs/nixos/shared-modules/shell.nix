# nixos shell module
{ pkgs, lib, ... }:
{
  # programs
  programs = {
    zsh = {
      enable = true;
      # compinit comes from sheldon
      enableGlobalCompInit = false;
    };
  };

  # /bin/bash symlink for third-party scripts with hardcoded shebangs
  # (/bin -> usr/bin; linking into old /bin breaks the usr-merge migration)
  system = {
    activationScripts = {
      binbash = lib.stringAfter [ "usrbinenv" ] ''
        ln -sfn "${pkgs.bash}/bin/bash" /usr/bin/bash
      '';
    };
  };
}
