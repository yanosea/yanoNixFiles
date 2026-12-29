# system configurations
let
  # system-specific configurations; the attribute name is the system
  systemConfigs = {
    "x86_64-linux" = {
      homePath = "/home";
    };
    "aarch64-darwin" = {
      homePath = "/Users";
    };
  };
  # supported systems are exactly the keys of systemConfigs
  supportedSystems = builtins.attrNames systemConfigs;
in
{
  # export configurations
  inherit supportedSystems;
  # helper function to get system config
  getSystemConfig = system: systemConfigs.${system} // { inherit system; };
}
