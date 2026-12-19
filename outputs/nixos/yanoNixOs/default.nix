# nixos configuration
{
  config,
  homePath,
  inputs,
  lib,
  pkgs,
  username,
  ...
}:
{
  imports = [
    # hardware-configuration
    ./hardware-configuration.nix
    # desktop
    ./desktop
  ]
  ++ (with inputs.nixos-hardware.nixosModules; [ common-pc-ssd ]);
  # boot
  boot = {
    binfmt = {
      emulatedSystems = [ "aarch64-linux" ];
    };
    initrd = {
      kernelModules = [
        "fuse"
      ];
    };
    kernelPackages = pkgs.linuxPackages_latest;
    kernelParams = [
      "usbcore.autosuspend=-1"
    ];
    lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
    };
    loader = {
      systemd-boot = {
        configurationLimit = 10;
        enable = lib.mkForce false;
      };
      efi = {
        canTouchEfiVariables = true;
      };
    };
    resumeDevice = "/dev/disk/by-uuid/f05e0a45-44a0-41af-8eaf-7eb065a72a5b";
  };
  # environment
  environment = {
    systemPackages = [
      pkgs.sbctl
    ];
  };
  # hardware
  hardware = {
    graphics = {
      enable = true;
      enable32Bit = true;
      extraPackages = with pkgs; [
        egl-wayland
        libGL
        libglvnd
        mesa
        nvidia-vaapi-driver
        libva-vdpau-driver
      ];
      extraPackages32 = with pkgs.pkgsi686Linux; [
        libGL
        mesa
        libva-vdpau-driver
      ];
    };
    nvidia = {
      forceFullCompositionPipeline = true;
      modesetting = {
        enable = true;
      };
      nvidiaSettings = true;
      open = false;
      package = config.boot.kernelPackages.nvidiaPackages.stable;
      powerManagement = {
        enable = true;
      };
    };
  };
  # networking
  networking = {
    interfaces = {
      enp0s31f6 = {
        wakeOnLan = {
          enable = true;
        };
      };
    };
  };
  # power management
  powerManagement = {
    cpuFreqGovernor = "performance";
  };
  # security
  security = {
    sudo = {
      # mac mini powers yanoNixOs through ssh; the sudoers path is the stable
      # symlink, since sudo does not resolve the last component when matching
      extraRules = [
        {
          commands = [
            {
              command = "/run/current-system/sw/bin/systemctl hibernate";
              options = [ "NOPASSWD" ];
            }
            {
              command = "/run/current-system/sw/bin/systemctl poweroff";
              options = [ "NOPASSWD" ];
            }
            {
              command = "/run/current-system/sw/bin/systemctl reboot";
              options = [ "NOPASSWD" ];
            }
            {
              command = "/run/current-system/sw/bin/systemctl suspend";
              options = [ "NOPASSWD" ];
            }
          ];
          runAs = "root";
          users = [ username ];
        }
      ];
    };
  };
  # services
  services = {
    fstrim = {
      enable = true;
      interval = "daily";
    };
    openssh = {
      enable = true;
      settings = {
        KbdInteractiveAuthentication = false;
        PasswordAuthentication = false;
      };
    };
    upower = {
      enable = true;
    };
  };
  # systemd
  systemd = {
    timers = {
      fstrim = {
        timerConfig = {
          Persistent = true;
        };
      };
    };
    user = {
      settings = {
        Manager = {
          DefaultTimeoutStopSec = "5s";
        };
      };
    };
  };
  # users
  users = {
    users = {
      "${username}" = {
        extraGroups = [
          "fuse"
          "networkmanager"
          "wheel"
          "audio"
          "video"
        ];
        home = "${homePath}/${username}";
        isNormalUser = true;
        # start user services at boot, before any login (the opencode service)
        linger = true;
        shell = pkgs.zsh;
      };
    };
  };
}
