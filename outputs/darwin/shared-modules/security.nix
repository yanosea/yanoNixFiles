# darwin security module
{
  # security
  security = {
    sudo = {
      # the update app and ssh agents run sudo non-interactively
      adminNeedsPassword = false;
    };
  };
}
