{
  flake.modules.nixos.nook-local = {pkgs, ...}: let
    nixRemoteBuilderPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIieHI/7SEDucUh1E+yUK0bxoI3G1LZxD/j31rolB71/ nix-remote-builder home-server";
  in {
    users.users = {
      root.hashedPassword = "!";

      lisa = {
        isNormalUser = true;
        description = "Lisa Scheers";
        extraGroups = ["wheel"];
        linger = true;
        openssh.authorizedKeys = {
          keys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ25EnARSLbWqw6UhR/6GyO2MsxMqE23W9VM495A2xQu"];
          keyFiles = [../../security/ssh/public-keys/ai-agent.pub];
        };
      };

      codex = {
        isNormalUser = true;
        description = "Codex daemon and agents";
        home = "/home/codex";
        createHome = true;
        hashedPassword = "!";
        # Keep background user services running without an interactive login.
        linger = true;
        packages = [pkgs.codex];
      };

      nix-remote-builder = {
        isNormalUser = true;
        description = "Nix remote builder";
        openssh.authorizedKeys.keys = [nixRemoteBuilderPublicKey];
      };
    };
  };
}
