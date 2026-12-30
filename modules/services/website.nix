{inputs, ...}: {
  den.aspects.atlas.nixos = {
    imports = [inputs.personal-website.nixosModules.default];
    services.lisaWebsite.enable = true;
  };
}
