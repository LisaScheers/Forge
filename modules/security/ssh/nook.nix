{
  flake.modules.nixos.nook-local = {
    services.openssh = {
      settings = {
        PermitEmptyPasswords = false;
        PermitUserEnvironment = false;
      };
    };
  };
}
