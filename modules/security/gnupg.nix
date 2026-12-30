{
  flake.modules.homeManager.lisa-vega-local = {pkgs, ...}: {
    programs.gpg = {
      enable = true;
      settings = {
        default-key = "15E498C97D78301A8CB89660EDB37F80DA8CAD84";
        auto-key-retrieve = true;
      };
      dirmngrSettings.keyserver = "hkps://keys.openpgp.org";
      scdaemonSettings = {
        # Share macOS's smartcard service with other YubiKey applications.
        disable-ccid = true;
        pcsc-shared = true;
      };
    };

    services.gpg-agent = {
      enable = true;
      enableScDaemon = true;
      # SSH and Git signing continue to use 1Password.
      enableSshSupport = false;
      defaultCacheTtl = 600;
      maxCacheTtl = 7200;
      defaultCacheTtlSsh = 600;
      maxCacheTtlSsh = 7200;
      pinentry.package = pkgs.pinentry_mac;
    };

    home.packages = [pkgs.yubikey-manager];
  };
}
