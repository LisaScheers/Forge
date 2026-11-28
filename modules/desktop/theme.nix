{
  config,
  inputs,
  ...
}: {
  home.lisa = {
    imports = [config.home.catppuccin];
    catppuccin = {
      enable = true;
      flavor = "mocha";
      accent = "pink";
      autoEnable = true;
    };
  };
  home.catppuccin = inputs.catppuccin.homeModules.catppuccin;
}
