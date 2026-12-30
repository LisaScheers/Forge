{
  # Service identity only. No standalone home or personal capabilities.
  flake.modules.nixos.nook-local = {pkgs, ...}: {
    users.users.codex = {
      isNormalUser = true;
      description = "Codex daemon and agents";
      home = "/home/codex";
      createHome = true;
      hashedPassword = "!";
      # Keep background user services running without an interactive login.
      linger = true;
      packages = [pkgs.codex];
    };

    home-manager.users.codex = {
      home = {
        username = "codex";
        homeDirectory = "/home/codex";
        stateVersion = "26.11";
      };
      programs.codex = {
        enable = true;
        mutableSettings = true;
        settings = {
          model_provider = "openai";
        };
      };
    };
  };
}
