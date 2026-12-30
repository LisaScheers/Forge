{
  config,
  inputs,
  lib,
  ...
}: let
  mkSystemModule = agenixModule: {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.forge.security.agenix;
    system = pkgs.stdenv.hostPlatform.system;
  in {
    imports = [agenixModule];

    options.forge.security.agenix.enable =
      lib.mkEnableOption ''
        agenix secret management

        References:
        - https://github.com/ryantm/agenix
        - https://nixos.wiki/wiki/Agenix
      ''
      // {default = true;};

    config = lib.mkIf cfg.enable {
      environment.systemPackages = [
        inputs.agenix.packages.${system}.default
        pkgs.age
      ];
      age.identityPaths = ["/etc/ssh/ssh_host_ed25519_key"];
    };
  };
in {
  options.secrets.pubkeys = lib.mkOption {
    type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
    default = {};
    description = "Public keys used throughout the flake.";
  };

  config = {
    den.aspects.base.includes = [config.den.aspects.agenix];
    den.aspects.agenix.nixos = mkSystemModule inputs.agenix.nixosModules.default;
    den.aspects.agenix.darwin = mkSystemModule inputs.agenix.darwinModules.default;
  };
}
