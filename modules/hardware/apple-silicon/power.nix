{
  flake.modules.nixos.asterion-local = {
    services.upower = {
      enable = true;
      # Native display/GPU resume is unqualified; avoid sleep at critical charge.
      criticalPowerAction = "PowerOff";
    };
  };
}
