{config, ...}: {
  # Opt in to Forge's private network and secret management together.
  den.aspects.base.includes = with config.den.aspects; [
    agenix
    networking
  ];
}
