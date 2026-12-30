{inputs, ...}: let
  comicCodeNerdFont = pkgs:
    pkgs.callPackage ../../packages/comic-code-nerd-font/package.nix {
      fontSource = inputs.comic-code-fonts;
    };
in {
  flake.modules.darwin.vega-local = {pkgs, ...}: {
    fonts.packages = [(comicCodeNerdFont pkgs)];
  };
  # This is an installed-system input, never part of a public installer.
  # The Asahi boot stack overrides extraDependencies for its boot chain.
  flake.modules.nixos.asterion-local.system.systemBuilderCommands = ''
    echo ${inputs.comic-code-fonts} > "$out/forge-font-source"
  '';
  flake.modules.homeManager.lisa-asterion-local = {pkgs, ...}: {
    fonts.fontconfig.enable = true;
    home.packages = [(comicCodeNerdFont pkgs)];
  };
}
