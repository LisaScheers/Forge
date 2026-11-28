{inputs, ...}: {
  darwin.vega = let
    homebrewTaps = {
      "homebrew/core" = inputs.homebrew-core;
      "homebrew/cask" = inputs.homebrew-cask;
    };
  in {
    imports = [inputs.nix-homebrew.darwinModules.nix-homebrew];
    homebrew = {
      enable = true;
      onActivation.autoUpdate = true;
      onActivation.cleanup = "zap";
      brews = [];
      casks = ["moonlight" "orcaslicer"];
    };

    nix-homebrew = {
      enable = true;
      user = "lisa";
      taps = homebrewTaps;
      mutableTaps = false;
      enableRosetta = true;
    };
  };
}
