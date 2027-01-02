{inputs, ...}: {
  flake.modules.nixos.atlas-local = {
    imports = [inputs.personal-website.nixosModules.default];
    services.lisaWebsite.enable = true;
  };
}
