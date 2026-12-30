{
  config,
  inputs,
  ...
}: let
  # Atlas also uses the running revision to reject a backwards update.
  revision = inputs.self.rev or "uncommitted";
in {
  den.aspects.base.darwin.environment.etc."forge/revision".text = revision;
  den.aspects.base.nixos.environment.etc."forge/revision".text = revision;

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
