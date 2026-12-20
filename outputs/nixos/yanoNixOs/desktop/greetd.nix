# nixos desktop greetd module
{ pkgs, username, ... }:
let
  prefsFile = "/var/lib/greetd/preferred-compositor";
  pickSession = ''
    SESSION=$(cat "${prefsFile}" 2>/dev/null | tr -d '[:space:]')
    case "$SESSION" in
      niri-session|start-hyprland) ;;
      *) SESSION="start-hyprland" ;;
    esac
  '';
  sessionLauncher = pkgs.writeShellScript "greetd-session-launcher" ''
    ${pickSession}
    exec ${pkgs.tuigreet}/bin/tuigreet --time --remember --cmd "$SESSION"
  '';
  # the compositor picked in the greeter starts right at boot; quitting it
  # falls back to the greeter below
  sessionCommand = pkgs.writeShellScript "greetd-session-command" ''
    export PATH="/run/current-system/sw/bin:$PATH"
    ${pickSession}
    exec "$SESSION"
  '';
in
{
  systemd = {
    tmpfiles = {
      rules = [
        "d /var/lib/greetd 0770 ${username} greeter -"
        "f /var/lib/greetd/preferred-compositor 0660 ${username} greeter - start-hyprland"
      ];
    };
  };

  services = {
    greetd = {
      enable = true;
      settings = {
        default_session = {
          command = "${sessionLauncher}";
          user = "greeter";
        };
        initial_session = {
          command = "${sessionCommand}";
          user = username;
        };
      };
    };
  };
}
