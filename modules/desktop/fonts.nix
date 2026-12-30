{inputs, ...}: let
  comicCodeNerdFont = pkgs:
    pkgs.callPackage ../../packages/comic-code-nerd-font/package.nix {
      fontSource = inputs.comic-code-fonts;
    };
in {
  den.aspects.vega.darwin = {pkgs, ...}: {
    fonts.packages = [(comicCodeNerdFont pkgs)];
  };
  den.aspects."lisa@asterion".homeManager = {pkgs, ...}: {
    fonts.fontconfig.enable = true;
    home.packages = [(comicCodeNerdFont pkgs)];
  };
}
