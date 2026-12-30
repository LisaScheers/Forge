{
  config,
  withSystem,
  ...
}: {
  flake.checks.x86_64-linux.forge-comin = withSystem "x86_64-linux" ({pkgs, ...}: let
    # A tiny repository with no network inputs. Only the fixture activation
    # script is synthetic. Comin, Lix, GC roots and profile changes are real.
    flake = ./flake.nix.in;
    tack = pkgs.writeText "default.nix" ''
      { _patched = builtins.derivation {
          name = "patched-tree";
          system = "x86_64-linux";
          builder = "/bin/sh";
          args = ["-ec" "echo patched > $out"];
        };
      }
    '';
  in
    pkgs.testers.runNixOSTest {
      name = "forge-comin";
      nodes.machine = {lib, ...}: {
        imports = [config.flake.modules.nixos.forge-comin];
        services.comin = {
          remotes = lib.mkForce [
            {
              name = "origin";
              url = "/root/origin";
              branches.main.name = "forge-release";
              branches.testing.name = "";
              poller.period = 2;
            }
          ];
          deployConfirmer.mode = "manual";
          buildAttemptsLimit = 1;
        };
        nix.package = pkgs.lixPackageSets.latest.lix;
        nix.settings = {
          experimental-features = ["nix-command" "flakes"];
          substituters = lib.mkForce [];
          # The two /bin/sh fixture builders use the VM's /run and /var.
          sandbox = false;
        };
        system.switch.enable = true;
        virtualisation.memorySize = 2048;
        virtualisation.writableStore = true;
        environment.systemPackages = [pkgs.git];
        system.stateVersion = "26.05";
      };
      testScript = ''
        start_all()
        machine.wait_for_unit("multi-user.target")
        machine.fail("systemctl is-active comin")
        machine.succeed("ln -s $(readlink -f /run/current-system) /run/original")
        machine.succeed("nix-env -p /nix/var/nix/profiles/system --set $(readlink -f /run/current-system)")
        machine.succeed("git init -b main /root/origin; mkdir /root/origin/.tack; cp ${flake} /root/origin/flake.nix; cp ${tack} /root/origin/.tack/default.nix")

        def commit(version, promote=True):
            machine.succeed(f"cd /root/origin && printf %s {version} > version && git add . && git -c user.email=test@example.org -c user.name=test commit -m {version}")
            if promote:
                machine.succeed("git -C /root/origin branch -f forge-release HEAD")

        def confirm():
            machine.wait_until_succeeds("comin confirmation show | grep 'needed for deploying'", timeout=65)
            machine.succeed("comin confirmation accept --for deploy")

        with subtest("manual deployment only sees the promoted head"):
            commit("one")
            commit("testing", False)
            machine.succeed("git -C /root/origin branch testing-machine; chmod 755 /var/lib/forge; touch /var/lib/forge/enable-comin; systemctl start comin")
            machine.wait_until_succeeds("comin confirmation show | grep 'needed for deploying'", timeout=65)
            machine.fail("test -e /run/activations")
            confirm()
            machine.wait_until_succeeds("grep -qx one /run/activations && test ! -f /var/lib/forge/hold", timeout=45)
            machine.fail("grep testing /run/activations")

        with subtest("offline catch-up and materialization after GC"):
            machine.succeed("systemctl stop comin; rm /var/lib/forge/patched; nix-store --gc")
            commit("two")
            commit("three")
            machine.succeed("systemctl start comin")
            confirm()
            machine.wait_until_succeeds("grep -qx three /run/activations && test ! -f /var/lib/forge/hold", timeout=45)
            machine.fail("grep -E 'two|testing' /run/activations")

        with subtest("build failure, then failed switch restores both pointers"):
            commit("broken")
            machine.wait_until_succeeds("comin status | grep -i failed", timeout=45)
            machine.fail("grep broken /run/activations")
            commit("fail")
            confirm()
            machine.wait_until_succeeds("grep -qx fail /run/activations && test $(tail -1 /run/activations) = three", timeout=45)
            machine.succeed("test -f /var/lib/forge/hold && test /run/current-system -ef /nix/var/nix/profiles/system")
            machine.succeed("systemctl restart comin")
            machine.fail("systemctl is-active comin")
            commit("fixed")
            machine.succeed("rm /var/lib/forge/hold; systemctl start comin")
            confirm()
            machine.wait_until_succeeds("grep -qx fixed /run/activations", timeout=45)
      '';
    });
}
