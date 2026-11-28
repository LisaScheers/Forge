{inputs, ...}: {
  nixos.atlas = {
    imports = [inputs.personal-website.nixosModules.default];
    services.lisaWebsite.enable = true;
  };
}
