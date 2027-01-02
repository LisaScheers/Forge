{config, ...}: {
  # Only headless servers allow passwordless sudo for wheel. Each host
  # owns its authorized keys, firewall, certificates and update policy.
  den.aspects.server = {
    includes = [config.den.aspects.nginx];
    nixos = {
      services.openssh.settings.PermitRootLogin = "no";
      security.sudo = {
        enable = true;
        wheelNeedsPassword = false;
      };
      services.nginx = {
        enable = true;
        recommendedProxySettings = true;
        recommendedTlsSettings = true;
      };
    };
  };
}
