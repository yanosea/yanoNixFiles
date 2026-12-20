# karabiner compile module
{ lib, pkgs, ... }:
{
  home = {
    activation = {
      # compile karabiner.edn to karabiner.json on activation, since goku's
      # watcher service isn't enabled; must run after linkGeneration, when
      # the edn symlink is updated to the new generation
      compileKarabinerConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        if [ -x /opt/homebrew/bin/goku ]; then
          # goku reads ~/.config/karabiner.edn by default; the config lives under
          # karabiner/ and activation has no SHELL, so pass both explicitly
          $DRY_RUN_CMD env SHELL="${pkgs.zsh}/bin/zsh" /opt/homebrew/bin/goku -c "$HOME/.config/karabiner/karabiner.edn"
        fi
      '';
    };
  };
}
