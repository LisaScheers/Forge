{
  config,
  inputs,
  ...
}: {
  # Local builds only. Leave accounts and device policy to macOS.
  den.hosts.aarch64-darwin.lyra = {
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
