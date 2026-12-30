{inputs, ...}: let
  comicCodeNerdFont = pkgs:
    pkgs.callPackage ../../packages/comic-code-nerd-font/package.nix {
      fontSource = inputs.comic-code-fonts;
    };
in {
  flake.modules.darwin.vega-local = {pkgs, ...}: {
    fonts.packages = [(comicCodeNerdFont pkgs)];
  };
  flake.modules.homeManager.lisa-asterion-local = {pkgs, ...}: {
    fonts.fontconfig.enable = true;
    home.packages = [(comicCodeNerdFont pkgs)];
  };
}
