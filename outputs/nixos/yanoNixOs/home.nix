# nixos home configuration
{
  homePath,
  username,
  ...
}:
{
  imports = [
    # host specific
    ../../home-manager/hosts/yanoNixOs
    # nixos specific
    ../../home-manager/os/nixos
    # configs (dotfiles)
    ../../../configs
  ];
  # agent memory: this host's syncthing device id in sops
  agentMemory = {
    deviceIdKey = "SYNCTHING_DEVICE_ID_YANONIXOS";
  };
  # home
  home = {
    enableNixpkgsReleaseCheck = true;
    homeDirectory = "${homePath}/${username}";
    stateVersion = "24.05"; # DO NOT CHANGE
    inherit username;
  };
}
