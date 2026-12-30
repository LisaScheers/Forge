{
  config,
  lib,
  ...
}: let
  inherit (config) den flake;
  inherit (flake.nixosConfigurations) atlas nook asterion;
  pull = host: mode: let
    c = host.config;
    service = c.services.comin;
    remote = lib.head service.remotes;
  in
    service.enable
    && service.deployConfirmer.mode == mode
    && builtins.length service.remotes == 1
    && remote.url == "https://github.com/LisaScheers/Forge.git"
    && remote.branches.main.name == "forge-release"
    && remote.branches.testing.name == ""
    && service.exporter.listen_address == "127.0.0.1"
    && service.grpc.unix_socket_mode == "0600"
    && c.systemd.services.comin.unitConfig.ConditionPathExists == ["/var/lib/forge/enable-comin" "!/var/lib/forge/hold"]
    && !(c.systemd.services ? nix-auto-sync-update)
    && !c.system.autoUpgrade.enable;
  work = flake.darwinConfigurations.work.config;
  isolated =
    !(den.hosts.aarch64-darwin.work.hasAspect.forAnyClass den.aspects.base)
    && !(work ? home-manager)
    && !(work ? age)
    && !(work ? forge.hosts)
    && work.services.openssh.enable == null
    && !work.services.tailscale.enable
    && !work.nix.distributedBuilds
    && work.nix.buildMachines == []
    && !(flake.deploy.nodes ? work)
    && !(flake.deploySystems ? work)
    && flake.checks.aarch64-darwin ? work
    && lib.any (job: job.target == ''darwinConfigurations."work".system'' && job.checks == ''checks.aarch64-darwin."work"'') flake.ciMatrix.include;
  releases =
    pull asterion "manual"
    && pull nook "without"
    && !(atlas.config.systemd.services ? comin)
    && !(flake.darwinConfigurations.vega.config.launchd.daemons ? comin)
    && atlas.config.services.autoSyncUpdate.branch == "forge-release"
    && atlas.config.services.autoSyncUpdate.expectedOrigin == (lib.head nook.config.services.comin.remotes).url
    && lib.all (marker: builtins.elem marker atlas.config.systemd.services.nix-auto-sync-update.unitConfig.ConditionPathExists)
    ["!/var/lib/postgresql/.forge-maintenance" "!/var/lib/forge/hold" "!/run/forge-manual"];
  isServer = host: host.hasAspect.forAnyClass den.aspects.server;
  servers =
    lib.all isServer [den.hosts.x86_64-linux.atlas den.hosts.x86_64-linux.nook]
    && !(isServer den.hosts.aarch64-linux.asterion)
    && lib.all (host: !(isServer host)) (lib.attrValues den.hosts.aarch64-darwin)
    && lib.all (host: let
      c = host.config;
    in
      c.services.nginx.enable
      && c.services.nginx.recommendedTlsSettings
      && c.services.nginx.recommendedProxySettings
      && c.services.openssh.enable
      && !c.services.openssh.settings.PasswordAuthentication
      && c.services.openssh.settings.PermitRootLogin == "no"
      && c.security.sudo.enable
      && !c.security.sudo.wheelNeedsPassword)
    [atlas nook]
    && !atlas.config.services.openssh.openFirewall
    && asterion.config.services.openssh.settings.PermitRootLogin == "prohibit-password"
    && asterion.config.security.sudo.wheelNeedsPassword;
  workstation = host: enabled: let
    home = den.homes.${host.system}."lisa@${host.name}";
    has = entity: entity.hasAspect.forAnyClass den.aspects.workstation;
  in
    has home == enabled && has host.users.lisa == enabled;
  homes =
    workstation den.hosts.aarch64-darwin.vega true
    && workstation den.hosts.aarch64-linux.asterion true
    && workstation den.hosts.x86_64-linux.nook false
    && builtins.attrNames nook.config.home-manager.users == ["codex" "lisa"]
    && !(atlas.config ? home-manager)
    && builtins.attrNames flake.homeConfigurations == ["lisa@asterion" "lisa@nook" "lisa@vega"];
in {
  perSystem = {pkgs, ...}: {
    checks.fleet =
      assert lib.assertMsg (lib.hasInfix "workstation" flake.diagrams."lisa@vega" && !(lib.hasInfix "workstation" flake.diagrams."lisa@nook")) "Den home projections must be scoped by class and recipient";
      assert lib.assertMsg isolated "Work must stay local and independent of personal fleet access";
      assert lib.assertMsg servers "Server membership or SSH and sudo policy changed";
      assert lib.assertMsg releases "A host accepts unintended deployments";
      assert lib.assertMsg homes "Home ownership or workstation routing changed";
      assert lib.assertMsg (lib.all (graph: lib.hasInfix " --> " graph) (lib.attrValues flake.diagrams)) "Invalid Den graph";
        pkgs.runCommand "forge-fleet" {} "touch $out";
  };
}
