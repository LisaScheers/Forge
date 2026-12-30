{
  den.aspects.networking.darwin = {
    services.tailscale = {
      enable = true;
      overrideLocalDns = false;
    };
  };
}
