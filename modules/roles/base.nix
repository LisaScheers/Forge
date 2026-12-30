{config, ...}: {
  # Opt in to Forge's private network and secret management together.
  den.aspects.base.includes = with config.den.aspects; [
    lix
    agenix
    networking
  ];

  den.aspects.base.nixos = {
    users.users.root.hashedPassword = "!";
    services.openssh = {
      enable = true;
      settings.PasswordAuthentication = false;
    };
    nix.settings.experimental-features = ["nix-command" "flakes"];
  };
}
