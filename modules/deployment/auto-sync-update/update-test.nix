{
  config,
  lib,
  withSystem,
  ...
}: let
  autoSyncModule = config.flake.modules.nixos.auto-sync-update;
  atlasHoldPaths = config.flake.nixosConfigurations.atlas.config.services.autoSyncUpdate.holdPaths;
in {
  flake.checks.x86_64-linux = withSystem "x86_64-linux" ({pkgs, ...}: {
    auto-sync-update = pkgs.testers.runNixOSTest {
      name = "auto-sync-update";
      nodes.machine = {pkgs, ...}: {
        imports = [autoSyncModule];
        services.autoSyncUpdate = {
          branch = "forge-release";
          expectedOrigin = "/root/origin.git";
          repositoryPath = "/root/repository";
          flakeHost = "lock-fixture";
          environmentFile = "/run/auto-sync.env";
          emailTo = "";
          intervalSeconds = 86400;
          lockPath = "/run/shared-update.lock";
          rebuildCommand = [
            (toString (pkgs.writeShellScript "test-rebuild" ''
              touch /run/rebuild-start
              printf '%s\n' "$@" > /run/rebuild-args
              # Local Git never asks for credentials, so record the askpass helper here.
              if test -n "''${GIT_ASKPASS:-}" && test -x "$GIT_ASKPASS"; then
                "$GIT_ASKPASS" Password > /run/askpass-answer
              fi
              if test -e /run/fail-rebuild; then echo rebuild-failure-marker; exit "$(cat /run/fail-rebuild)"; fi
              while ! test -e /run/allow-rebuild-finish; do sleep 0.1; done
              touch /run/rebuild-finished
            ''))
          ];
          rebootRequiredCommand = [(toString (pkgs.writeShellScript "test-reboot-required" "test -e /run/reboot-required"))];
          holdPaths = atlasHoldPaths;
        };
        # The checkout belongs to another user, as on Atlas, so Git's
        # ownership check applies.
        users.users.fixture.isNormalUser = true;
        # The real fetch subtest uses Lix, as Atlas does.
        nix.package = pkgs.lixPackageSets.latest.lix;
        nix.settings.experimental-features = ["nix-command" "flakes"];
        # The test starts the unit more often than systemd's default start limit allows.
        systemd.services.nix-auto-sync-update.unitConfig.StartLimitIntervalSec = 0;
        # A temporary directory of its own, so the cleanup subtest sees only this unit's files.
        systemd.services.nix-auto-sync-update.environment.TMPDIR = "/run/updater-tmp";
        systemd.tmpfiles.rules = ["d /run/updater-tmp 0700 root root -"];
        environment.systemPackages = [pkgs.git pkgs.python3 pkgs.util-linux];
        virtualisation.memorySize = 1024;
        system.stateVersion = "26.05";
      };
      testScript = ''
        start_all()
        machine.wait_for_unit("multi-user.target")
        machine.succeed("git init --bare --initial-branch=main /root/origin.git")
        machine.succeed("git init --initial-branch=main /root/seed")
        machine.succeed("git -C /root/seed config user.name Fixture; git -C /root/seed config user.email fixture@example.invalid")
        machine.succeed("echo base > /root/seed/value; git -C /root/seed add value; git -C /root/seed -c commit.gpgsign=false commit -m base")
        machine.succeed("git -C /root/seed remote add origin /root/origin.git; git -C /root/seed push origin main")
        machine.succeed("git clone /root/origin.git /root/repository; chown -R fixture /root/repository")
        old = machine.succeed("git -c safe.directory='*' -C /root/repository rev-parse HEAD").strip()
        machine.succeed("echo update >> /root/seed/value; git -C /root/seed -c commit.gpgsign=false commit -am update; git -C /root/seed push origin main")
        machine.succeed("git -C /root/seed push origin main:forge-release")
        latest = machine.succeed("git -C /root/seed rev-parse HEAD").strip()

        machine.succeed("git -C /root/seed commit --allow-empty -m unapproved && git -C /root/seed push origin main")

        with subtest("manual and maintenance holds prevent updates and hold directory exists before first run"):
            # /var/lib/forge must exist from tmpfiles before the updater ever runs.
            machine.succeed("test -d /var/lib/forge && test $(stat -c %a /var/lib/forge) = 700")
            machine.succeed("mkdir -p /var/lib/postgresql")
            for marker in ("/run/forge-manual", "/var/lib/forge/hold", "/var/lib/postgresql/.forge-maintenance"):
                machine.succeed(f"touch {marker}; systemctl start nix-auto-sync-update.service")
                machine.fail("test -e /run/rebuild-start")
                machine.succeed(f"rm {marker}")
            assert machine.succeed("git -c safe.directory='*' -C /root/repository rev-parse HEAD").strip() == old

        with subtest("a database maintenance hold survives reboot"):
            machine.succeed("touch /var/lib/postgresql/.forge-maintenance")
            machine.shutdown()
            machine.start()
            machine.wait_for_unit("multi-user.target")
            machine.succeed("systemctl start nix-auto-sync-update.service")
            machine.fail("test -e /run/rebuild-start")
            machine.succeed("rm /var/lib/postgresql/.forge-maintenance")

        with subtest("a different origin cannot supply a release"):
            machine.succeed("git -c safe.directory='*' -C /root/repository remote set-url origin /root/seed")
            machine.fail("systemctl start nix-auto-sync-update.service")
            machine.succeed("journalctl -u nix-auto-sync-update.service | grep -q 'unexpected release origin'")
            machine.fail("test -e /run/rebuild-start")
            machine.succeed("git -c safe.directory='*' -C /root/repository remote set-url origin /root/origin.git")

        with subtest("another holder of the lock file prevents updates"):
            machine.succeed("touch /run/shared-update.lock")
            machine.succeed("flock -n /run/shared-update.lock -c 'systemctl start nix-auto-sync-update.service'")
            assert machine.succeed("git -c safe.directory='*' -C /root/repository rev-parse HEAD").strip() == old
            machine.fail("test -e /run/rebuild-start")

        with subtest("the persistent file permits a later update after release"):
            machine.succeed("touch /run/allow-rebuild-finish")
            machine.succeed("systemctl start nix-auto-sync-update.service")
            assert machine.succeed("git -c safe.directory='*' -C /root/repository rev-parse HEAD").strip() == latest
            machine.succeed("test -f /run/shared-update.lock; test -f /run/rebuild-finished")
            # The rebuild gets the committed tree.
            assert machine.succeed("cat /run/rebuild-args").split() == ["--flake", f"git+file:///root/repository?rev={latest}#lock-fixture"]

        with subtest("a running updater holds the lock until it finishes"):
            machine.succeed("rm /run/rebuild-start /run/rebuild-finished /run/allow-rebuild-finish")
            machine.succeed("systemctl start --no-block nix-auto-sync-update.service")
            machine.wait_for_file("/run/rebuild-start")
            machine.fail("flock -n /run/shared-update.lock -c true")
            machine.succeed("touch /run/allow-rebuild-finish")
            machine.wait_until_succeeds("test $(systemctl show nix-auto-sync-update.service -p ActiveState --value) = inactive")
            machine.succeed("flock -n /run/shared-update.lock -c true")

        with subtest("a failed rebuild fails the unit even without new commits"):
            machine.succeed("echo 1 > /run/fail-rebuild")
            machine.fail("systemctl start nix-auto-sync-update.service")
            machine.succeed("test $(systemctl show nix-auto-sync-update.service -p Result --value) = exit-code")
            machine.succeed("rm /run/fail-rebuild")
            machine.succeed("systemctl start nix-auto-sync-update.service")

        machine.succeed("systemd-run --unit smtp-fixture python3 ${./smtp-fixture.py}")
        machine.wait_for_open_port(2525)
        smtp = "AUTO_SYNC_SMTP_URL=smtp://127.0.0.1:2525\nAUTO_SYNC_SMTP_REQUIRE_TLS=0\n"

        with subtest("the failure mail carries the full log and the exit status"):
            machine.succeed(f"printf '{smtp}' > /run/auto-sync.env; echo 1 > /run/fail-rebuild")
            machine.fail("systemctl start nix-auto-sync-update.service")
            machine.wait_until_succeeds("grep -q rebuild-failure-marker /run/mail.txt", timeout=30)
            mail = machine.succeed("cat /run/mail.txt")
            assert "failed on lock-fixture with exit status 1" in mail, mail
            machine.succeed("rm /run/fail-rebuild /run/mail.txt")

        with subtest("the environment file is read as data, never run"):
            # A command line is not an assignment: systemd skips it and the
            # updater still mails with the file's SMTP settings.
            machine.succeed(f"printf 'touch /run/env-file-ran\\n{smtp}' > /run/auto-sync.env; echo 1 > /run/fail-rebuild")
            machine.fail("systemctl start nix-auto-sync-update.service")
            machine.wait_until_succeeds("grep -q rebuild-failure-marker /run/mail.txt", timeout=30)
            machine.fail("test -e /run/env-file-ran")
            machine.succeed("rm /run/fail-rebuild /run/mail.txt /run/auto-sync.env")

        with subtest("an environment file without an SMTP URL fails visibly"):
            # A malformed line is skipped by systemd, which would lose mail silently.
            machine.succeed("printf 'export AUTO_SYNC_SMTP_URL=smtp://127.0.0.1:2525\\n' > /run/auto-sync.env; touch /run/reboot-required")
            machine.fail("systemctl start nix-auto-sync-update.service")
            invocation = machine.succeed("systemctl show -p InvocationID --value nix-auto-sync-update.service").strip()
            run_log = f"journalctl --no-pager _SYSTEMD_INVOCATION_ID={invocation}"
            machine.wait_until_succeeds(f"{run_log} | grep -q 'Not sending the failure mail'", timeout=30)
            # Reported once: the failure mail does not repeat the same complaint.
            assert machine.succeed(f"{run_log} | grep -c 'AUTO_SYNC_SMTP_URL is not set'").strip() == "1"
            machine.succeed("rm /run/reboot-required")
            machine.succeed("systemctl stop nix-auto-sync-update-reboot.timer || true")

        with subtest("an undeliverable reboot notice fails the unit"):
            machine.succeed("printf 'AUTO_SYNC_SMTP_URL=smtp://127.0.0.1:9\\nAUTO_SYNC_SMTP_REQUIRE_TLS=0\\n' > /run/auto-sync.env; touch /run/reboot-required")
            machine.fail("systemctl start nix-auto-sync-update.service")
            invocation = machine.succeed("systemctl show -p InvocationID --value nix-auto-sync-update.service").strip()
            run_log = f"journalctl --no-pager _SYSTEMD_INVOCATION_ID={invocation}"
            machine.wait_until_succeeds(f"{run_log} | grep -q 'Not sending the failure mail'", timeout=30)
            # One attempt only: the failure mail is not retried against the same server.
            assert machine.succeed(f"{run_log} | grep -c 'Failed to send email'").strip() == "1"
            machine.succeed("rm /run/reboot-required")
            machine.succeed("systemctl stop nix-auto-sync-update-reboot.timer || true")

        with subtest("a failed rebuild keeps its exit status when the mail cannot be sent"):
            # Both ways mail fails: no SMTP URL, and a server that refuses the connection.
            for env in ["AUTO_SYNC_SMTP_REQUIRE_TLS=0\\n", "AUTO_SYNC_SMTP_URL=smtp://127.0.0.1:9\\nAUTO_SYNC_SMTP_REQUIRE_TLS=0\\n"]:
                machine.succeed(f"printf '{env}' > /run/auto-sync.env; echo 23 > /run/fail-rebuild")
                machine.fail("systemctl start nix-auto-sync-update.service")
                assert machine.succeed("systemctl show -p ExecMainStatus --value nix-auto-sync-update.service").strip() == "23", env
            machine.succeed("rm /run/fail-rebuild /run/auto-sync.env")

        with subtest("a run with a Git token and a mail leaves no temporary files behind"):
            machine.succeed("printf 'AUTO_SYNC_GIT_TOKEN=fixture-token\\nAUTO_SYNC_SMTP_URL=smtp://127.0.0.1:9\\nAUTO_SYNC_SMTP_REQUIRE_TLS=0\\n' > /run/auto-sync.env; echo 23 > /run/fail-rebuild")
            machine.fail("systemctl start nix-auto-sync-update.service")
            # The run reached the rebuild and tried to mail, so every file was created before cleanup.
            assert machine.succeed("systemctl show -p ExecMainStatus --value nix-auto-sync-update.service").strip() == "23"
            invocation = machine.succeed("systemctl show -p InvocationID --value nix-auto-sync-update.service").strip()
            machine.wait_until_succeeds(f"journalctl --no-pager _SYSTEMD_INVOCATION_ID={invocation} | grep -q 'Failed to send email'", timeout=30)
            # Git would have got the token from the executable askpass helper.
            assert machine.succeed("cat /run/askpass-answer").strip() == "fixture-token"
            # The askpass helper, log, message and mail marker all lived in one private directory.
            machine.succeed("test -d /run/updater-tmp && test -z \"$(ls -A /run/updater-tmp)\"")
            machine.succeed("rm /run/auto-sync.env /run/fail-rebuild /run/askpass-answer")

        with subtest("Lix fetches a pinned revision from a checkout root does not own"):
            machine.succeed(
                "mkdir /root/flake && cp ${pkgs.writeText "flake.nix" "{outputs = _: {answer = \"42\";};}"} /root/flake/flake.nix"
                " && git -C /root/flake init -q && git -C /root/flake add flake.nix"
                " && git -C /root/flake -c user.name=x -c user.email=x@example.invalid -c commit.gpgsign=false commit -qm flake"
                " && chown -R fixture /root/flake"
            )
            rev = machine.succeed("git -c safe.directory='*' -C /root/flake rev-parse HEAD").strip()
            url = f"git+file:///root/flake?rev={rev}#answer"
            # No safe.directory exception: this is what the updater's rebuild relies on.
            assert machine.succeed(f"nix eval --raw '{url}'") == "42"

        with subtest("local commits that are not on origin are never rebuilt"):
            machine.succeed("git -c safe.directory='*' -C /root/repository -c user.name=x -c user.email=x@example.invalid -c commit.gpgsign=false commit --allow-empty -m local")
            machine.succeed("rm -f /run/rebuild-start")
            machine.fail("systemctl start nix-auto-sync-update.service")
            machine.fail("test -e /run/rebuild-start")
            machine.succeed("journalctl -u nix-auto-sync-update.service | grep -q 'not on origin/forge-release'")
            machine.succeed("git -c safe.directory='*' -C /root/repository reset --hard origin/forge-release")

        with subtest("an older release cannot undo a manual activation"):
            machine.succeed("mkdir /etc/forge; git -C /root/seed rev-parse HEAD > /etc/forge/revision")
            machine.fail("systemctl start nix-auto-sync-update.service")
            machine.fail("test -e /run/rebuild-start")
            machine.succeed("rm /etc/forge/revision")

        with subtest("a pending reboot is scheduled once, even without a system change"):
            machine.succeed("touch /run/reboot-required")
            machine.succeed("systemctl start nix-auto-sync-update.service")
            machine.succeed("systemctl is-active nix-auto-sync-update-reboot.timer")
            scheduled = machine.succeed("systemctl show -p ActiveEnterTimestampMonotonic --value nix-auto-sync-update-reboot.timer")
            machine.succeed("systemctl start nix-auto-sync-update.service")
            assert machine.succeed("systemctl show -p ActiveEnterTimestampMonotonic --value nix-auto-sync-update-reboot.timer") == scheduled
      '';
    };

    auto-sync-update-rebuild = let
      # Exercise Atlas's real forge-rebuild wrapper (forge-prepare -> nix build
      # -> forge-activate) with Lix, a realistic Tack `_nested` trap, and the
      # in-flight PostgreSQL maintenance hold race.
      flake = pkgs.writeText "flake.nix" ''
        { outputs = _: let
            version = builtins.readFile ./version;
          in {
            nixosConfigurations.atlas.config.system.build.toplevel = builtins.derivation {
              name = "atlas-fixture-" + version;
              system = "x86_64-linux";
              builder = "/bin/sh";
              args = [ "-exc" '''
                export PATH=/run/current-system/sw/bin
                if test -e /run/build-sync/pause-build; then
                  touch /run/build-sync/in-flight
                  while ! test -e /run/build-sync/release-build; do sleep 0.1; done
                fi
                mkdir -p "$out/bin"
                ln -s /run/original/sw "$out/sw"
                cat > "$out/bin/switch-to-configuration" <<END
                #!/bin/sh
                echo "$version" >> /run/activations
                ln -sfn "$out" /run/current-system
                END
                chmod +x "$out/bin/switch-to-configuration"
                echo "created $out"
              ''' ];
              inherit version;
            };
          };
        }
      '';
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
      pkgs.testers.runNixOSTest {
        name = "auto-sync-update-rebuild";
        nodes.machine = {
          config,
          pkgs,
          ...
        }: let
          inherit (pkgs.callPackage ../../../packages/forge-activation/package.nix {
            nix = config.nix.package;
            comin = false;
            extraHoldPaths = config.services.autoSyncUpdate.holdPaths;
            flakeHost = "atlas";
          }) rebuild;
        in {
          imports = [autoSyncModule];
          services.autoSyncUpdate = {
            branch = "forge-release";
            expectedOrigin = "/root/origin.git";
            repositoryPath = "/root/repository";
            flakeHost = "atlas";
            emailTo = "";
            intervalSeconds = 86400;
            rebuildCommand = [(lib.getExe rebuild)];
            holdPaths = atlasHoldPaths;
          };
          nix.package = pkgs.lixPackageSets.latest.lix;
          nix.settings = {
            experimental-features = ["nix-command" "flakes"];
            substituters = lib.mkForce [];
            # The synthetic /bin/sh builder coordinates with the test via /run/build-sync.
            sandbox = false;
          };
          system.switch.enable = true;
          systemd.services.nix-auto-sync-update.unitConfig.StartLimitIntervalSec = 0;
          virtualisation.memorySize = 2048;
          virtualisation.writableStore = true;
          environment.systemPackages = [pkgs.git];
          system.stateVersion = "26.05";
        };
        testScript = ''
          start_all()
          machine.wait_for_unit("multi-user.target")
          # /var/lib/forge is pre-created by tmpfiles before the first run.
          machine.succeed("test -d /var/lib/forge && test $(stat -c %a /var/lib/forge) = 700")
          machine.succeed("ln -s $(readlink -f /run/current-system) /run/original")
          machine.succeed("nix-env -p /nix/var/nix/profiles/system --set $(readlink -f /run/current-system)")

          machine.succeed("git init --bare --initial-branch=main /root/origin.git")
          machine.succeed("git init --initial-branch=main /root/seed && git -C /root/seed remote add origin /root/origin.git")
          machine.succeed("mkdir -p /root/seed/.tack && cp ${flake} /root/seed/flake.nix && cp ${tack} /root/seed/.tack/default.nix")

          def promote(version):
              machine.succeed(
                  f"cd /root/seed && printf %s {version} > version && git add . && "
                  f"git -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false commit -m {version} && "
                  f"git push origin main && git push origin main:forge-release"
              )

          promote("one")
          machine.succeed("git clone --branch forge-release /root/origin.git /root/repository")

          with subtest("real Atlas rebuild wrapper prepares Tack without _nested and activates cleanly"):
              machine.succeed("systemctl start nix-auto-sync-update.service")
              machine.succeed("test -e /var/lib/forge/patched && grep -qx patched /var/lib/forge/patched")
              machine.succeed("test $(stat -c %a /var/lib/forge) = 700")
              machine.succeed("grep -qx one /run/activations && test ! -e /var/lib/forge/hold")
              machine.succeed("test /run/current-system -ef /nix/var/nix/profiles/system && test /run/current-system -ef /var/lib/forge/candidate")

          with subtest("in-flight PostgreSQL maintenance marker aborts activation under lock"):
              promote("two")
              machine.succeed("mkdir -p /var/lib/postgresql /run/build-sync && chmod 1777 /run/build-sync && touch /run/build-sync/pause-build")
              machine.succeed("systemctl start --no-block nix-auto-sync-update.service")
              machine.wait_for_file("/run/build-sync/in-flight", timeout=60)
              # Operator starts maintenance while nix build is already in flight.
              machine.succeed("touch /var/lib/postgresql/.forge-maintenance /run/build-sync/release-build")
              machine.wait_until_succeeds("test $(systemctl show nix-auto-sync-update.service -p ActiveState --value) = failed", timeout=60)
              machine.succeed("journalctl -u nix-auto-sync-update.service | grep -q 'Automatic activation held by /var/lib/postgresql/.forge-maintenance'")
              machine.fail("grep -qx two /run/activations")
              machine.fail("test -e /var/lib/forge/hold")
              machine.succeed("test /run/current-system -ef /nix/var/nix/profiles/system && test $(tail -1 /run/activations) = one")
              # Subsequent timer runs skip via ConditionPathExists while maintenance remains active.
              machine.succeed("systemctl start nix-auto-sync-update.service")
              assert machine.succeed("systemctl show -p ConditionResult --value nix-auto-sync-update.service").strip() == "no"
              machine.fail("grep -qx two /run/activations")

          with subtest("lifting the maintenance marker lets the queued release activate"):
              machine.succeed("rm -rf /var/lib/postgresql/.forge-maintenance /run/build-sync")
              machine.succeed("systemctl start nix-auto-sync-update.service")
              machine.succeed("grep -qx two /run/activations && test ! -e /var/lib/forge/hold")
              machine.succeed("test /run/current-system -ef /nix/var/nix/profiles/system && test /run/current-system -ef /var/lib/forge/candidate")
        '';
      };
  });
}
