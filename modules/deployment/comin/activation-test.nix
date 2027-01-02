{withSystem, ...}: {
  flake.checks.x86_64-linux.forge-activation = withSystem "x86_64-linux" ({pkgs, ...}:
    pkgs.testers.runNixOSTest {
      name = "forge-activation";
      nodes.machine = {
        config,
        pkgs,
        ...
      }: let
        inherit (pkgs.callPackage ../../../packages/forge-activation/package.nix {
          nix = config.nix.package;
          comin = false;
          extraHoldPaths = ["/var/lib/postgresql/.forge-maintenance"];
        }) activate;
      in {
        nix.package = pkgs.lixPackageSets.latest.lix;
        system.switch.enable = true;
        virtualisation.useBootLoader = true;
        boot.loader.grub.extraInstallCommands = ''
          if test -e /run/fail-boot; then
            touch /run/boot-failed
            exit 1
          fi
        '';
        virtualisation.memorySize = 2048;
        environment.systemPackages = [activate];
        specialisation.broken.configuration.systemd.services.broken = {
          wantedBy = ["multi-user.target"];
          serviceConfig.Type = "oneshot";
          script = ''
            touch /run/attempted
            if test -e /run/inject; then touch /run/fail-boot; fi
            exit 1
          '';
        };
        specialisation.fixed.configuration.environment.etc."forge-fixed".text = "healthy";
        system.stateVersion = "26.05";
      };
      testScript = ''
        start_all()
        machine.wait_for_unit("multi-user.target")
        machine.succeed("mkdir -p /var/lib/forge; ln -s $(readlink -e /run/current-system) /run/original")
        profile = "/nix/var/nix/profiles/system"
        machine.succeed(f"nix-env -p {profile} --set $(readlink -e /run/original)")
        broken = "forge-activate switch $(readlink -e /run/original/specialisation/broken)"
        fixed = "forge-activate switch $(readlink -e /run/original/specialisation/fixed)"

        with subtest("a real failed NixOS switch reactivates the prior generation"):
            machine.fail(broken)
            machine.succeed("test -e /run/attempted && test -e /var/lib/forge/hold")
            machine.succeed(f"test /run/current-system -ef /run/original && test {profile} -ef /run/original")
            machine.fail("systemctl cat broken.service")
            machine.fail(fixed)

        with subtest("boot loader failure during rollback still restores runtime"):
            machine.succeed("rm /var/lib/forge/hold /run/attempted; touch /run/inject")
            machine.fail(broken)
            machine.succeed("test -e /run/boot-failed && test -e /var/lib/forge/hold")
            machine.succeed(f"test /run/current-system -ef /run/original && test {profile} -ef /run/original")
            machine.succeed("rm /run/fail-boot")

        with subtest("extra maintenance hold blocks activation under lock without leaving a recovery hold"):
            machine.succeed("rm /var/lib/forge/hold; mkdir -p /var/lib/postgresql && touch /var/lib/postgresql/.forge-maintenance")
            status, output = machine.execute(f"{fixed} 2>&1")
            assert status != 0 and ".forge-maintenance" in output, (status, output)
            machine.succeed(f"test /run/current-system -ef /run/original && test {profile} -ef /run/original")
            machine.fail("test -e /var/lib/forge/hold")
            machine.succeed("rm /var/lib/postgresql/.forge-maintenance")

        with subtest("a reviewed repair can switch after the hold is lifted"):
            machine.succeed(fixed)
            machine.succeed(f"test /run/current-system -ef /run/original/specialisation/fixed && test {profile} -ef /run/current-system")
            machine.succeed("grep -q healthy /etc/forge-fixed && test ! -e /var/lib/forge/hold")
      '';
    });
}
