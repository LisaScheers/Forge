{
  flake.modules.nixos.asterion-local = {
    services.gnome.gcr-ssh-agent.enable = false;
    programs._1password.enable = true;
    programs._1password-gui = {
      enable = true;
      polkitPolicyOwners = ["lisa"];
    };
    environment.etc = {
      "1password/custom_allowed_browsers" = {
        mode = "0755";
        text = ''
          helium
        '';
      };
      "chromium/policies/managed/asterion-1password.json".text = builtins.toJSON {
        ExtensionInstallForcelist = [
          # Helium routes its default update URL through its consent-aware proxy.
          "aeblfdkhhhdcdjpifhhbdiojplfjncoa"
        ];
      };
    };
  };

  flake.modules.homeManager.lisa-asterion-local = {
    config,
    lib,
    pkgs,
    osConfig ? null,
    ...
  }: let
    gui =
      if osConfig != null
      then osConfig.programs._1password-gui.package
      else pkgs._1password-gui;
  in {
    xdg.configFile."net.imput.helium/NativeMessagingHosts/com.1password.1password.json".text = builtins.toJSON {
      name = "com.1password.1password";
      description = "1Password browser integration";
      path = "/run/wrappers/bin/1Password-BrowserSupport";
      type = "stdio";
      allowed_origins = ["chrome-extension://aeblfdkhhhdcdjpifhhbdiojplfjncoa/"];
    };

    systemd.user.services.onepassword = {
      Unit = {
        Description = "1Password desktop integration";
        After = ["niri.service"];
        PartOf = ["graphical-session.target"];
      };
      Service = {
        ExecStart = "${lib.getExe gui} --silent";
        Restart = "on-failure";
        RestartSec = 3;
      };
      Install.WantedBy = ["graphical-session.target"];
    };

    home.sessionVariables.SSH_AUTH_SOCK = "${config.home.homeDirectory}/.1password/agent.sock";
    programs.git.settings.gpg.ssh.program = lib.getExe' gui "op-ssh-sign";
  };
}
