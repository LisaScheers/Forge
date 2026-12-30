{
  config,
  inputs,
  ...
}: {
  den.hosts.aarch64-darwin.lyra = {
    # Future work Mac. Keep the configuration available for explicit local builds.
    active = false;
    instantiate = inputs.nix-darwin.lib.darwinSystem;
    aspect = {
      name = "lyra";
      includes = with config.den.aspects; [lix dev-tools];
      darwin = {
        networking.hostName = "lyra";
        system.stateVersion = 7;
        nix.enable = true;
        nix.settings.experimental-features = "nix-command flakes";
      };
    };
  };
}
