{
  inputs,
  lib,
  ...
}: {
  imports = [inputs.devenv.flakeModule];

  perSystem = {
    config,
    pkgs,
    ...
  }: {
    devenv.shells.dev = {
      packages = with pkgs; [
        alejandra
        deadnix
        nil
        nixd
        nix-output-monitor
        statix
        inputs.tack.packages.${pkgs.stdenv.hostPlatform.system}.default
        shellcheck
        ruff
        actionlint
        gh
        gh-dash
        markdownlint-cli
        just
        age
        jq
        ssh-to-age
        yq-go
        nixos-anywhere
      ];

      enterShell = ''
        echo ""; echo -e "\e[1;37;42mWelcome to the Forge devshell!\e[0m"; echo ""
      '';

      languages.nix.enable = true;
      # Container outputs need extra devenv inputs this flake does not use.
      containers = lib.mkForce {};

      git-hooks = {
        enable = true;
        hooks = {
          alejandra = {
            enable = true;
            files = "^(flake\\.nix|(modules|packages)/.*\\.nix)$";
          };
          nil.enable = true;
        };
      };

      devenv.flakesIntegration = true;

      # Pure flake checks cannot read PWD. Interactive shells evaluate impurely
      # (direnv and `just dev`); checks use the read-only flake copy.
      devenv.root = pkgs.lib.mkOverride 90 (let
        currentDirectory = builtins.getEnv "PWD";
      in
        if currentDirectory != ""
        then currentDirectory
        else toString ../..);

      difftastic.enable = true;
    };

    devShells.default = config.devShells.dev;
  };
}
