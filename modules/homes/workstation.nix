{config, ...}: {
  # What Lisa's workstation homes (Vega and Asterion) share beyond home.lisa.
  # Each still names its own 1Password signer, Java 8 build and GUI apps.
  den.aspects.workstation.includes = [config.den.aspects.chrome-tab config.den.aspects.ssh-public-keys config.den.aspects.onepassword];
  den.aspects.workstation.homeManager = {pkgs, ...}: {
    xdg.enable = true;
    programs.home-manager.enable = true;
    home.sessionVariables = {
      FJ_FALLBACK_HOST = "https://git.bylisa.dev";
      NIXPKGS_ALLOW_UNFREE = "1";
    };
    home.packages = with pkgs; [
      just
      sops
      age
      ssh-to-age
      alejandra
      fh
      nil
      ripgrep
      oxfmt
      oxlint
      forgejo-cli
      tree
      pnpm
      nodejs_24
    ];
    xdg.dataFile = {
      "java/17".source = "${pkgs.jdk17}";
      "java/21".source = "${pkgs.jdk21}";
      "java/25".source = "${pkgs.jdk25}";
    };
  };
}
