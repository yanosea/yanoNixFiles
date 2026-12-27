# darwin shell module
{
  # programs
  programs = {
    zsh = {
      enable = true;
      # compinit comes from sheldon
      enableGlobalCompInit = false;
    };
  };
}
