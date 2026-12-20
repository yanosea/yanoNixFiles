# nixos scurity module
{
  # security
  security = {
    sudo = {
      # the update app and ssh agents run sudo non-interactively
      wheelNeedsPassword = false;
    };
  };
}
