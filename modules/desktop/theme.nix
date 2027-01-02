{
  config,
  inputs,
  ...
}: {
  den.aspects.lisa.includes = [config.den.aspects.catppuccin];
  den.aspects.lisa.homeManager = {
    catppuccin = {
      enable = true;
      flavor = "mocha";
      accent = "pink";
      autoEnable = true;
    };
  };
  den.aspects.catppuccin.homeManager = inputs.catppuccin.homeModules.catppuccin;
}
