{
  config,
  lib,
  withSystem,
  ...
}: {
  flake.checks.x86_64-linux = withSystem "x86_64-linux" ({pkgs, ...}: let
    # A tiny repository with no network inputs. Only the fixture activation
    # script is synthetic. Comin, Lix, GC roots and profile changes are real.
    # Model Tack's real `_patched` shape where `_nested` scans every pin and
    # would fail on unauthenticated private inputs if forced.
    flake = ./flake.nix.in;
    tack = pkgs.writeText "default.nix" ''
      let
        call = { ... }: {
          _patched = {
            patched-tree = builtins.derivation {
              name = "patched-tree";
              system = "x86_64-linux";
              builder = "/bin/sh";
              args = ["-ec" "echo patched > $out"];
            };
            _nested = {
              recurseForDerivations = true;
              private = throw "unexpected fetch of unauthenticated private pin";
            };
          };
          __functor = _: args: call args;
        };
      in
        call {}
    '';
  in
    lib.genAttrs ["forge-comin" "forge-comin-auto"] (name: let
      manual = name == "forge-comin";
    in
      pkgs.testers.runNixOSTest {
        inherit name;
        nodes.machine = {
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
            deployConfirmer.mode =
              if manual
              then "manual"
              else "without";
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
          # A previously healthy service can fail despite a zero switch status.
          systemd.services.nginx = {
            wantedBy = ["multi-user.target"];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${pkgs.coreutils}/bin/true";
            };
          };
          virtualisation.memorySize = 2048;
          virtualisation.writableStore = true;
          environment.systemPackages = [
            pkgs.git
            (pkgs.callPackage ../../../packages/forge-comin/health.nix {})
          ];
          system.stateVersion = "26.05";
        };
        testScript = ''
          start_all()
          machine.wait_for_unit("multi-user.target")
          machine.fail("systemctl is-active comin")
          machine.fail("comin-health")
          machine.succeed("ln -s $(readlink -f /run/current-system) /run/original")
          machine.succeed("nix-env -p /nix/var/nix/profiles/system --set $(readlink -f /run/current-system)")
          machine.succeed("git init -b main /root/origin; mkdir /root/origin/.tack; cp ${flake} /root/origin/flake.nix; cp ${tack} /root/origin/.tack/default.nix")

          def commit(version, promote=True):
              machine.succeed(f"cd /root/origin && printf %s {version} > version && git add . && git -c user.email=test@example.org -c user.name=test commit -m {version}")
              if promote:
                  machine.succeed("git -C /root/origin branch -f forge-release HEAD")

          manual = ${
            if manual
            then "True"
            else "False"
          }

          def confirm():
              if not manual:
                  return
              machine.wait_until_succeeds("comin confirmation show | grep 'needed for deploying'", timeout=65)
              machine.succeed("comin confirmation accept --for deploy")

          with subtest("only the promoted head can be deployed"):
              commit("one")
              commit("testing", False)
              machine.succeed("git -C /root/origin branch testing-machine; chmod 755 /var/lib/forge; touch /var/lib/forge/enable-comin; systemctl start comin")
              if manual:
                  machine.wait_until_succeeds("comin confirmation show | grep 'needed for deploying'", timeout=65)
                  machine.fail("test -e /run/activations")
              confirm()
              machine.wait_until_succeeds("grep -qx one /run/activations && test ! -f /var/lib/forge/hold", timeout=45)
              machine.fail("grep testing /run/activations")
              machine.wait_until_succeeds("comin-health", timeout=15)

          with subtest("post-startup fetch outage and release branch errors fail comin-health"):
              machine.succeed("mv /root/origin /root/origin.offline")
              machine.wait_until_succeeds("! comin-health", timeout=20)
              machine.succeed("curl -fsS http://127.0.0.1:4243/metrics | grep -q '^comin_last_fetch_failed{remote_name=\"origin\"} 1$'")
              machine.succeed("mv /root/origin.offline /root/origin")
              machine.wait_until_succeeds("comin-health", timeout=20)
              # Deleted release branch must be pruned and alert.
              machine.succeed("rev=$(git -C /root/origin rev-parse forge-release); git -C /root/origin branch -D forge-release; echo $rev > /run/saved-release")
              machine.wait_until_succeeds("! comin-health", timeout=20)
              machine.succeed("curl -fsS http://127.0.0.1:4243/metrics | grep -q '^comin_last_fetch_failed{remote_name=\"origin\"} 1$'")
              machine.succeed("git -C /root/origin branch forge-release $(cat /run/saved-release)")
              machine.wait_until_succeeds("comin-health", timeout=20)
              # Non-fast-forward / hard-reset release branch must also alert.
              machine.succeed("git -C /root/origin checkout --orphan diverged && git -C /root/origin -c user.email=test@example.org -c user.name=test commit -m diverged && git -C /root/origin branch -f forge-release HEAD && git -C /root/origin checkout main")
              machine.wait_until_succeeds("! comin-health", timeout=20)
              machine.succeed("curl -fsS http://127.0.0.1:4243/metrics | grep -q '^comin_last_fetch_failed{remote_name=\"origin\"} 1$'")
              machine.succeed("git -C /root/origin branch -f forge-release $(cat /run/saved-release) && git -C /root/origin branch -D diverged")
              machine.wait_until_succeeds("comin-health", timeout=20)

          with subtest("offline catch-up, materialization after GC, and pending candidate rooting"):
              machine.succeed("systemctl stop comin; patched=$(readlink -e /var/lib/forge/patched); rm /var/lib/forge/patched; nix-store --gc >/dev/null 2>&1 && test ! -e $patched")
              commit("two")
              commit("three")
              machine.succeed("systemctl start comin")
              if manual:
                  machine.wait_until_succeeds("comin confirmation show | grep 'needed for deploying'", timeout=65)
                  # Lix GC while awaiting manual confirmation must retain the built candidate.
                  machine.succeed("candidate=$(readlink -e /var/lib/forge/candidate); test -x $candidate/bin/switch-to-configuration")
                  machine.succeed("test $(readlink -e /nix/var/nix/gcroots/comin-last-built) = $(readlink -e /var/lib/forge/candidate)")
                  machine.succeed("nix-store --gc >/dev/null 2>&1 && test -x $(readlink -e /var/lib/forge/candidate)/bin/switch-to-configuration")
              confirm()
              machine.wait_until_succeeds("grep -qx three /run/activations && test ! -f /var/lib/forge/hold", timeout=45)
              machine.fail("grep -E 'two|testing' /run/activations")

          with subtest("manual recovery excludes a simultaneous switch and failed commit persists across restart"):
              machine.succeed("systemd-run --unit=busy flock /run/forge-activation.lock /bin/sh -c '/run/current-system/sw/bin/touch /run/busy; /run/current-system/sw/bin/sleep 120'")
              machine.wait_for_file("/run/busy", timeout=20)
              commit("race")
              confirm()
              machine.wait_until_succeeds("journalctl -u comin | grep 'Deployment in progress'", timeout=45)
              machine.fail("grep race /run/activations")
              machine.wait_until_succeeds("! comin-health", timeout=15)
              # Restarting Comin while the last deployment failed must not clear the alert.
              machine.succeed("systemctl restart comin")
              machine.wait_until_succeeds("curl -fsS http://127.0.0.1:4243/metrics | grep -q '^comin_last_fetch_failed{remote_name=\"origin\"} 0$'", timeout=20)
              machine.fail("comin-health")
              machine.succeed("curl -fsS http://127.0.0.1:4243/metrics | grep -q '^comin_last_deployment_failed 1$'")
              machine.succeed("curl -fsS http://127.0.0.1:4243/metrics | grep -Eq '^comin_deployment_info\\{.*status=\"failed\"\\} 1$'")
              machine.succeed("systemctl stop busy; systemctl restart comin")
              confirm()
              machine.wait_until_succeeds("grep -qx race /run/activations && test ! -f /var/lib/forge/hold", timeout=45)
              machine.wait_until_succeeds("comin-health", timeout=15)

          with subtest("build failure, then failed switch restores both pointers"):
              commit("broken")
              machine.wait_until_succeeds("journalctl -u comin | grep 'fixture-broken.*failed'", timeout=45)
              machine.fail("grep broken /run/activations")
              machine.wait_until_succeeds("! comin-health", timeout=15)
              commit("fail")
              confirm()
              machine.wait_until_succeeds("grep -qx fail /run/activations && test $(tail -1 /run/activations) = race", timeout=45)
              machine.succeed("test -f /var/lib/forge/hold && test /run/current-system -ef /nix/var/nix/profiles/system")
              machine.succeed("systemctl restart comin")
              machine.fail("systemctl is-active comin")
              commit("fixed")
              machine.succeed("rm /var/lib/forge/hold; systemctl start comin")
              confirm()
              machine.wait_until_succeeds("grep -qx fixed /run/activations && test ! -f /var/lib/forge/hold", timeout=45)

              machine.wait_until_succeeds("comin-health", timeout=15)

          with subtest("service regression despite successful switch"):
              commit("unhealthy")
              confirm()
              machine.wait_until_succeeds("grep -qx unhealthy /run/activations && test $(tail -1 /run/activations) = fixed && systemctl is-active nginx", timeout=45)
              machine.succeed("test -f /var/lib/forge/hold && test /run/current-system -ef /nix/var/nix/profiles/system")
        '';
      }));
}
