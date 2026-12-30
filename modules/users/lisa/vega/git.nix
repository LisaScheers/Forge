{
  flake.modules.homeManager.lisa-vega-local = {
    programs.git.settings = {
      pull.rebase = true;
    };
    # Retire the old global overrides, including obsolete store-path helpers.
    home.file.".gitconfig".text = "# Git settings are managed in .config/git/config by Home Manager.\n";
  };
}
