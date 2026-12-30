{
  config,
  inputs,
  ...
}: {
  # Local builds only. Leave accounts, networking and device policy to macOS.
  den.hosts.aarch64-darwin.work = {
    instantiate = inputs.nix-darwin.lib.darwinSystem;
    aspect = {
      name = "work";
      includes = [config.den.aspects.lix];
      darwin = {
        system.stateVersion = 7;
        nix.enable = true;
        nix.settings.experimental-features = "nix-command flakes";
      };
    };
  };
}
