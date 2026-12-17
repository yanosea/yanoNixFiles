# colima VM for docker without the Docker Desktop GUI, started at login
_: {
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
        mountType = "virtiofs";
        runtime = "docker";
        vmType = "vz";
      };
    };
  };
}
