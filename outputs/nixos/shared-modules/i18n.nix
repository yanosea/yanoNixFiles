# nixos i18n module
{ inputs, pkgs, ... }:
let
  # the addon is built against this system's fcitx5, and the prebuilt core skips
  # the .NET NativeAOT build
  meltypePkgs = pkgs.extend inputs.nix-meltype.overlays.default;
in
{
  # where the 1.5 native library and Mozc helper live (read by meltype in vim / nvim)
  environment.sessionVariables = {
    MELTYPE_NATIVE_DIR = "${meltypePkgs.meltype-bin}/lib/meltype";
  };
  # i18n
  i18n = {
    defaultLocale = "en_US.UTF-8";
    inputMethod = {
      enable = true;
      type = "fcitx5";
      fcitx5 = {
        addons = with pkgs; [
          fcitx5-gtk
          (meltypePkgs.fcitx5-meltype.override { meltype = meltypePkgs.meltype-bin; })
          fcitx5-mozc
        ];
        waylandFrontend = true;
      };
    };
  };
}
