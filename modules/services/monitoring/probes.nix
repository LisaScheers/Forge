{
  config,
  lib,
  ...
}: let
  nook = config.network.nook;
  cominProbeBlock = {
    jq,
    secret,
    cominBin,
    reportBin,
  }: ''
    # A separately provisioned push token opts this host into monitoring.
    if ${jq} -e '.comin | select(type == "string" and length > 0)' "''${UPTIME_KUMA_TOKENS_FILE:-${secret}}" >/dev/null; then
      if ${cominBin}; then
        ${reportBin} comin up "Release poll healthy" || true
      else
        ${reportBin} comin down "Check Comin and deployment holds" || true
      fi
    fi
  '';
  # Private services report outward; no extra listening ports are needed.
  mkProbes = {
    file,
    probes,
    successReports,
    dynamicUser ? false,
  }: {
    config,
    pkgs,
    ...
  }: let
    secret = config.age.secrets.uptime-kuma-probes.path;
    report = pkgs.writeShellApplication {
      name = "uptime-kuma-report";
      runtimeInputs = [pkgs.curl pkgs.jq];
      text = ''
        token=$(jq -er --arg key "$1" '.[$key] | select(type == "string" and length > 0)' "''${UPTIME_KUMA_TOKENS_FILE:-${secret}}")
        # Keep the push token out of command arguments and journal messages.
        printf 'url = "https://uptime.bylisa.dev/api/push/%s"\n' "$token" |
          curl --config - --silent --fail --max-time 10 --get \
            --data-urlencode "status=''${2:-up}" \
            --data-urlencode "msg=''${3:-Completed successfully}" \
          | jq -e '.ok == true' >/dev/null
      '';
    };
    comin = pkgs.callPackage ../../../packages/forge-comin/health.nix {};
    probeScript = pkgs.writeShellScript "uptime-kuma-probes" ((lib.concatMapStringsSep "\n" (probe: ''
          if ${probe.command} >/dev/null 2>&1; then
            ${lib.getExe report} ${lib.escapeShellArg probe.key} up "Local check passed" || true
          else
            ${lib.getExe report} ${lib.escapeShellArg probe.key} down "Local check failed" || true
          fi
        '')
        (probes {inherit config pkgs;}))
      + lib.optionalString (config.services.comin.enable or false) (cominProbeBlock {
        jq = "${pkgs.jq}/bin/jq";
        inherit secret;
        cominBin = lib.getExe comin;
        reportBin = lib.getExe report;
      }));
  in {
    age.secrets.uptime-kuma-probes = {
      inherit file;
      mode = "0400";
    };

    systemd.services =
      lib.mapAttrs (_: key: {
        serviceConfig.ExecStartPost = ["-+${lib.getExe report} ${key}"];
      })
      successReports
      // {
        uptime-kuma-probes = {
          description = "Report private service health to Uptime Kuma";
          wants = ["network-online.target"];
          after = ["network-online.target"];
          serviceConfig =
            {
              Type = "oneshot";
              ExecStart = probeScript;
              TimeoutStartSec = 180;
              ProtectSystem = "strict";
              ProtectHome = true;
              PrivateTmp = true;
            }
            // lib.optionalAttrs dynamicUser {
              DynamicUser = true;
              LoadCredential = ["tokens:${secret}"];
              Environment = ["UPTIME_KUMA_TOKENS_FILE=%d/tokens"];
            };
        };
        # ExecStartPost runs only after successful oneshot completion. Reporting
        # failure must not turn a successful update or backup into a failed job.
        # The updater's environment file carries SMTP and Git credentials, so the
        # reporter starts with a cleared environment.
        nix-auto-sync-update = lib.mkIf (config.services.autoSyncUpdate.enable or false) {
          serviceConfig.ExecStartPost = [
            "-${pkgs.coreutils}/bin/env -i PATH=/run/current-system/sw/bin ${lib.getExe report} auto-update"
          ];
        };
      };
    systemd.timers.uptime-kuma-probes = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitInactiveSec = "60s";
        AccuracySec = "5s";
      };
    };
  };
in {
  flake.modules.nixos.atlas-local = mkProbes {
    file = ../../security/agenix/secrets/atlas/uptime-kuma-probes.age;
    successReports.postgresqlBackup = "postgresql-backup";
    probes = {
      pkgs,
      config,
    }: [
      {
        key = "postgresql-query";
        command = "${pkgs.util-linux}/bin/runuser -u postgres -- ${config.services.postgresql.package}/bin/psql -X --no-password --dbname=postgres --set=ON_ERROR_STOP=1 --command='SELECT 1'";
      }
    ];
  };
  flake.modules.nixos.nook-local = mkProbes {
    file = ../../security/agenix/secrets/nook/uptime-kuma-probes.age;
    dynamicUser = true;
    successReports = {
      postgresql-backup-pull = "postgresql-backup-copy";
      cognee-backup = "cognee-backup";
    };
    probes = {pkgs, ...}: let
      httpProbe = key: url: {
        inherit key;
        command = "${pkgs.curl}/bin/curl --fail --silent --max-time 10 ${lib.escapeShellArg url}";
      };
    in [
      (httpProbe "sonarr" "http://127.0.0.1:8989/ping")
      (httpProbe "radarr" "http://127.0.0.1:7878/ping")
      (httpProbe "prowlarr" "http://127.0.0.1:9696/ping")
      {
        key = "squid";
        command = "${pkgs.netcat-openbsd}/bin/nc -z -w 5 ${nook.lan} 3128";
      }
      {
        key = "dante";
        command = "${pkgs.netcat-openbsd}/bin/nc -z -w 5 ${nook.lan} 1080";
      }
      {
        # AI captures, ClickHouse and Cognee have no expiry on this disk.
        key = "projects-disk";
        command = toString (pkgs.writeShellScript "projects-disk-free" ''
          used=$(${pkgs.coreutils}/bin/df --output=pcent /srv/disks/projects | ${pkgs.coreutils}/bin/tail -n 1 | ${pkgs.coreutils}/bin/tr -dc 0-9)
          [ -n "$used" ] && [ "$used" -le 90 ]
        '');
      }
    ];
  };

  perSystem = {pkgs, ...}: {
    checks.uptime-kuma-probes = let
      cominStub = pkgs.writeShellScript "comin-stub" ''
        echo called >> "$COMIN_LOG"
        exit "$COMIN_EXIT"
      '';
      reportStub = pkgs.writeShellScript "report-stub" ''
        printf '%s\n' "$*" >> "$REPORT_LOG"
      '';
      probeWithFallback = secret:
        pkgs.writeShellScript "comin-probe-test" (cominProbeBlock {
          jq = "${pkgs.jq}/bin/jq";
          inherit secret;
          cominBin = toString cominStub;
          reportBin = toString reportStub;
        });
    in
      pkgs.runCommand "uptime-kuma-probes-check" {nativeBuildInputs = [pkgs.bash];} ''
        export COMIN_LOG="$TMPDIR/comin.log"
        export REPORT_LOG="$TMPDIR/report.log"
        export COMIN_EXIT=0

        # Missing, empty, null and non-string tokens must skip silently and exit 0.
        for payload in '{}' '{"comin": ""}' '{"comin": null}' '{"comin": true}' '{"comin": 42}'; do
          printf '%s\n' "$payload" > "$TMPDIR/tokens.json"
          : > "$COMIN_LOG"
          : > "$REPORT_LOG"
          : > "$TMPDIR/stderr.log"
          UPTIME_KUMA_TOKENS_FILE="$TMPDIR/tokens.json" ${probeWithFallback "$TMPDIR/missing.json"} 2>"$TMPDIR/stderr.log"
          test ! -s "$COMIN_LOG"
          test ! -s "$REPORT_LOG"
          test ! -s "$TMPDIR/stderr.log"
        done

        # Explicit UPTIME_KUMA_TOKENS_FILE reports both up and down states.
        printf '{"comin": "tok"}\n' > "$TMPDIR/tokens.json"
        : > "$REPORT_LOG"
        UPTIME_KUMA_TOKENS_FILE="$TMPDIR/tokens.json" ${probeWithFallback "$TMPDIR/missing.json"}
        grep -qx 'comin up Release poll healthy' "$REPORT_LOG"

        COMIN_EXIT=1 UPTIME_KUMA_TOKENS_FILE="$TMPDIR/tokens.json" ${probeWithFallback "$TMPDIR/missing.json"}
        grep -qx 'comin down Check Comin and deployment holds' "$REPORT_LOG"

        # Unset or empty UPTIME_KUMA_TOKENS_FILE falls back to the configured secret path.
        : > "$REPORT_LOG"
        env -u UPTIME_KUMA_TOKENS_FILE COMIN_LOG="$COMIN_LOG" REPORT_LOG="$REPORT_LOG" COMIN_EXIT=0 \
          ${probeWithFallback "$TMPDIR/tokens.json"}
        grep -qx 'comin up Release poll healthy' "$REPORT_LOG"

        : > "$REPORT_LOG"
        UPTIME_KUMA_TOKENS_FILE="" ${probeWithFallback "$TMPDIR/tokens.json"}
        grep -qx 'comin up Release poll healthy' "$REPORT_LOG"

        touch "$out"
      '';
  };
}
