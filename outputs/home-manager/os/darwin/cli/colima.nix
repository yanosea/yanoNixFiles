# colima VM for docker without the Docker Desktop GUI, started at login
{ config, ... }: {
  services.colima = {
    enable = true;
    colimaHomeDir = ".config/colima";
    profiles.default = {
      isActive = true;
      isService = true;
      mutableSettings = true;
      settings = {
        arch = "aarch64";
        autoActivate = true;
        cpu = 4;
        disk = 30;
        memory = 6;
        # only the paths OpenClaw sandbox bind mounts need are shared; the
        # rest of the home (including secrets) stays outside the VM
        mounts = [
          "${config.home.homeDirectory}/.local/state/openclaw/sandboxes"
          "${config.home.homeDirectory}/.local/state/openclaw/tmp"
          "${config.home.homeDirectory}/.local/state/openclaw/workspace-mail-reader"
        ];
        mountType = "virtiofs";
        runtime = "docker";
        vmType = "vz";
      };
    };
  };
}
