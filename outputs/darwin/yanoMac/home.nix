# mac home configuration
{
  homePath,
  username,
  ...
}:
{
  imports = [
    # host specific
    ../../home-manager/hosts/yanoMac
    # darwin specific
    ../../home-manager/os/darwin
    # configs (dotfiles)
    ../../../configs
  ];
  # agent memory: this host's syncthing device id in sops
  agentMemory = {
    deviceIdKey = "SYNCTHING_DEVICE_ID_YANOMAC";
  };
  # home
  home = {
    enableNixpkgsReleaseCheck = true;
    homeDirectory = "${homePath}/${username}";
    stateVersion = "24.05"; # DO NOT CHANGE
    inherit username;
  };
}
