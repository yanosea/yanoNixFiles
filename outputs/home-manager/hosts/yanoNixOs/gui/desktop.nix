# home desktop module
{
  config,
  inputs,
  pkgs,
  ...
}:
let
  hyprlandWallpaperRev = "778bdf730ff957521cc114d170bc82fc44b8be22";
in
{
  imports = [ inputs.hex.homeManagerModules.hex ];
  # dconf
  dconf = {
    settings = {
      "org/gnome/desktop/interface" = {
        color-scheme = "prefer-dark";
      };
    };
  };
  # gtk
  gtk = {
    enable = true;
    theme = {
      name = "adw-gtk3-dark";
      package = pkgs.adw-gtk3;
    };
    iconTheme = {
      package = pkgs.adwaita-icon-theme;
      name = "Adwaita";
    };
    gtk3 = {
      extraConfig = {
        Settings = ''
          gtk-application-prefer-dark-theme=1
        '';
      };
    };
    gtk4 = {
      extraConfig = {
        Settings = ''
          gtk-application-prefer-dark-theme=1
        '';
      };
      theme = config.gtk.theme;
    };
  };
  # home
  home = {
    file = {
      "wall_8K.png" = {
        target = "${config.xdg.dataHome}/wallpapers/wall_8K.png";
        source = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/hyprwm/Hyprland/${hyprlandWallpaperRev}/assets/wall_8K.png";
          sha256 = "sha256-VGwyAF73+1eKAFurOMOxi0dn9lbpwD/u5msWy+DS5kg=";
        };
      };
      "wall_anime_8K.png" = {
        target = "${config.xdg.dataHome}/wallpapers/wall_anime_8K.png";
        source = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/hyprwm/Hyprland/${hyprlandWallpaperRev}/assets/wall_anime_8K.png";
          sha256 = "sha256-0H1sbQthf99ybSSli1DfGtQ+sm+MXDaoqJAGs43fx1U=";
        };
      };
      "wall_anime2_8K.png" = {
        target = "${config.xdg.dataHome}/wallpapers/wall_anime2_8K.png";
        source = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/hyprwm/Hyprland/${hyprlandWallpaperRev}/assets/wall_anime2_8K.png";
          sha256 = "sha256-PNuutAs1WT7vzQSPmvHUIdGcMpXG6Xjzt/pAokiYKTE=";
        };
      };
    };
    packages = with pkgs; [
      app2unit
      cava
      cliphist
      dconf
      ddcutil
      gpu-screen-recorder
      gvfs
      hyprcursor
      hypridle
      hyprpaper
      hyprpicker
      hyprshot
      libnotify
      linux-wallpaperengine
      matugen
      nemo
      niri
      playerctl
      quickshell
      udisks2
      wev
      wf-recorder
      wl-clipboard
      wlsunset
    ];
    pointerCursor = {
      enable = true;
      gtk = {
        enable = true;
      };
      package = pkgs.bibata-cursors;
      name = "Bibata-Original-Classic";
      size = 12;
    };
  };
  # hex (voice dictation); the unit joins the session target hyprland.lua starts
  programs = {
    hex = {
      enable = true;
      autostart = true;
      installModel = true;
      language = "ja";
      model = "whisper_large_v3_turbo";
      settings = {
        "labs.keep_on_clipboard" = true;
      };
      systemdTarget = "hyprland-session.target";
    };
  };
  # wayland
  wayland = {
    windowManager = {
      hyprland = {
        enable = true;
        configType = "hyprlang";
        # dummy
        settings = {
          env = [ ];
        };
        systemd = {
          enable = true;
        };
      };
    };
  };
  # xdg
  xdg = {
    portal = {
      enable = true;
      extraPortals = with pkgs; [
        xdg-desktop-portal-gnome
        xdg-desktop-portal-gtk
      ];
      xdgOpenUsePortal = true;
    };
  };
}
