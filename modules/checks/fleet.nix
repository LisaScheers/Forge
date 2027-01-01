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
    && builtins.elem "L+ /nix/var/nix/gcroots/comin-last-built - - - - /var/lib/comin/gcroots/last-built-generation" c.systemd.tmpfiles.rules
    && !(c.systemd.services ? nix-auto-sync-update)
    && !c.system.autoUpgrade.enable;
  lyra = flake.darwinConfigurations.lyra.config;
  lyraHost = den.hosts.aarch64-darwin.lyra;
  lyraJobs = lib.filter (job: job.target == ''darwinConfigurations."lyra".system'') flake.ciMatrix.include;
  reporting = let
    collector = nook.config.systemd.services.forge-reports.environment;
    inventory = builtins.fromJSON atlas.config.systemd.services.home-dashboard.environment.FORGE_HOSTS;
    peers = builtins.fromJSON collector.FORGE_PEERS;
    active = ["atlas" "nook" "vega"];
  in
    lib.all (host: host.config.systemd.timers ? forge-report) [atlas nook]
    && !(asterion.config.systemd.timers ? forge-report)
    && !inventory.asterion.active
    && flake.darwinConfigurations.vega.config.launchd.daemons ? forge-report
    && !(lyra.launchd.daemons ? forge-report)
    && !(atlas.config.systemd.services ? forge-reports)
    && collector.FORGE_READER == config.network.atlas.tailscale
    && lib.sort builtins.lessThan (lib.attrValues peers) == active
    && lib.all (host: peers.${config.network.${host}.tailscale} == host && inventory.${host}.active) active
    && !inventory.lyra.active;
  # Reading Vega's Home Manager packages materializes Darwin Catppuccin
  # themes during evaluation. Only the native runner can build them.
  darwinTools =
    lib.all (name: let
      installed = packages: lib.any (p: lib.getName p == name) packages;
    in
      installed lyra.environment.systemPackages
      && installed flake.homeConfigurations."lisa@vega".config.home.packages
      && installed flake.darwinConfigurations.vega.config.home-manager.users.lisa.home.packages
      && !(installed flake.darwinConfigurations.vega.config.environment.systemPackages))
    ["just" "alejandra" "nil" "ripgrep" "tree" "pnpm" "nodejs" "oxlint" "oxfmt"];
  isolated =
    !(lyraHost.hasAspect.forAnyClass den.aspects.base)
    && lyraHost.hasAspect.forAnyClass den.aspects.dev-tools
    && lyra.networking.hostName == "lyra"
    && !(lyra ? home-manager)
    && !(lyra ? age)
    && !(lyra ? forge.hosts)
    && lyra.services.openssh.enable == null
    && !lyra.services.tailscale.enable
    && !lyra.nix.distributedBuilds
    && lyra.nix.buildMachines == []
    && !(flake.deploy.nodes ? lyra)
    && !(flake.deploySystems ? lyra)
    && (flake.checks.aarch64-darwin ? lyra) == lyraHost.active
    && map (job: job.checks) lyraJobs == lib.optional lyraHost.active ''checks.aarch64-darwin."lyra"'';
  testDevice = let
    jobs = map (job: job.target) flake.ciMatrix.include;
  in
    !den.hosts.aarch64-linux.asterion.active
    && !(asterion.config.systemd.services ? comin)
    && !(asterion.config.systemd.services ? nix-auto-sync-update)
    && !asterion.config.system.autoUpgrade.enable
    && flake.deploy.nodes ? asterion
    && lib.all (name: flake.checks.aarch64-linux ? ${name}) ["asterion" "deploy-schema-asterion" "deploy-activate-asterion" "home-lisa@asterion"]
    && lib.all (target: builtins.elem target jobs) [
      ''nixosConfigurations."asterion".config.system.build.toplevel''
      "packages.aarch64-linux.asterion-installer"
      "packages.aarch64-linux.asterion-tethered-installer"
      "ciChecks.aarch64-linux"
    ];
  releases =
    testDevice
    && pull nook "without"
    && !(atlas.config.systemd.services ? comin)
    && !(flake.darwinConfigurations.vega.config.launchd.daemons ? comin)
    && atlas.config.services.autoSyncUpdate.branch == "forge-release"
    && atlas.config.services.autoSyncUpdate.expectedOrigin == (lib.head nook.config.services.comin.remotes).url
    && lib.all (marker: builtins.elem marker atlas.config.systemd.services.nix-auto-sync-update.unitConfig.ConditionPathExists)
    ["!/var/lib/postgresql/.forge-maintenance" "!/var/lib/forge/hold" "!/run/forge-manual"];
  isServer = host: host.hasAspect.forAnyClass den.aspects.server;
  attic = let
    c = atlas.config;
    cache = c.services.atticd;
    vhost = c.services.nginx.virtualHosts."cache.bylisa.dev";
  in
    cache.enable
    && !nook.config.services.atticd.enable
    && !asterion.config.services.atticd.enable
    && cache.environmentFile == c.age.secrets.atticd-env.path
    && c.age.secrets.atticd-env.mode == "0400"
    && builtins.elem "atticd" c.forge.postgresqlRestore.expectedDatabases
    && cache.settings.storage.type == "s3"
    && !(cache.settings.storage ? credentials)
    && cache.settings.storage.endpoint == "https://nbg1.your-objectstorage.com"
    && vhost.enableACME
    && vhost.forceSSL
    && vhost.locations."/".proxyPass == "http://${cache.settings.listen}";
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
    && builtins.attrNames flake.homeConfigurations == ["lisa@asterion" "lisa@nook" "lisa@vega"]
    && !(lib.any (job: lib.hasPrefix "homeConfigurations." job.target) flake.ciMatrix.include)
    && config.ci.evaluateOnly.aarch64-darwin == ["home-lisa@vega"]
    && config.ci.evaluateOnly.x86_64-linux == ["home-lisa@nook"]
    && config.ci.evaluateOnly.aarch64-linux == [];
in {
  perSystem = {pkgs, ...}: {
    checks.fleet =
      assert lib.assertMsg (lib.hasInfix "workstation" flake.diagrams."lisa@vega" && !(lib.hasInfix "workstation" flake.diagrams."lisa@nook")) "Den home projections must be scoped by class and recipient";
      assert !pkgs.stdenv.hostPlatform.isDarwin || lib.assertMsg darwinTools "Lyra and Vega must share the selected tools without installing them system-wide on Vega";
      assert lib.assertMsg isolated "Lyra must stay local and independent of personal fleet access";
      assert lib.assertMsg servers "Server membership or SSH and sudo policy changed";
      assert lib.assertMsg attic "Attic must use the private Atlas credentials, HTTPS, S3 and backed-up metadata";
      assert lib.assertMsg releases "A host accepts unintended deployments";
      assert lib.assertMsg reporting "Dashboard inventory, collection or Tailscale peer identity changed";
      assert lib.assertMsg homes "Home ownership or workstation routing changed";
      assert lib.assertMsg (lib.all (graph: lib.hasInfix " --> " graph) (lib.attrValues flake.diagrams)) "Invalid Den graph";
        pkgs.runCommand "forge-fleet" {} "touch $out";
  };
}
