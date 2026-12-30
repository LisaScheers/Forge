{
  den.aspects.asterion.nixos = {
    services.upower = {
      enable = true;
      # Native display/GPU resume is unqualified; avoid sleep at critical charge.
      criticalPowerAction = "PowerOff";
    };
  };
}
