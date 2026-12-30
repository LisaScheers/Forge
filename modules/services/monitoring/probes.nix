{
  config,
  lib,
  ...
}: let
  nook = config.network.nook;
  # Private services report outward; no extra listening ports are needed.
  mkProbes = host: {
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
    httpProbe = key: url: {
      inherit key;
      command = "${pkgs.curl}/bin/curl --fail --silent --max-time 10 ${lib.escapeShellArg url}";
    };
    probes =
      if host == "atlas"
      then [
        {
          key = "postgresql-query";
          command = "${pkgs.util-linux}/bin/runuser -u postgres -- ${config.services.postgresql.package}/bin/psql -X --no-password --dbname=postgres --set=ON_ERROR_STOP=1 --command='SELECT 1'";
        }
      ]
      else [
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
    comin = pkgs.writeShellScript "comin-health" ''
      set -eo pipefail
      ${pkgs.curl}/bin/curl -fsS --max-time 10 http://127.0.0.1:4243/metrics |
        ${pkgs.gawk}/bin/awk '
          /^comin_last_fetch_failed[{]/ { fetched = 1 }
          /^comin_(last_.*_failed|is_suspended)/ && $NF != 0 { failed = 1 }
          END { exit !(fetched && !failed) }'
    '';
    probeScript = pkgs.writeShellScript "uptime-kuma-probes" ((lib.concatMapStringsSep "\n" (probe: ''
          if ${probe.command} >/dev/null 2>&1; then
            ${lib.getExe report} ${lib.escapeShellArg probe.key} up "Local check passed" || true
          else
            ${lib.getExe report} ${lib.escapeShellArg probe.key} down "Local check failed" || true
          fi
        '')
        probes)
      + lib.optionalString (config.services.comin.enable or false) ''
        # A separately provisioned push token opts this host into monitoring.
        if ${pkgs.jq}/bin/jq -e '.comin' "$UPTIME_KUMA_TOKENS_FILE" >/dev/null; then
          if ${comin}; then
            ${lib.getExe report} comin up "Release poll healthy" || true
          else
            ${lib.getExe report} comin down "Check Comin and deployment holds" || true
          fi
        fi
      '');
  in {
    age.secrets.uptime-kuma-probes = {
      file = ../../security/agenix/secrets/${host}/uptime-kuma-probes.age;
      mode = "0400";
    };

    systemd.services.uptime-kuma-probes = {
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
        // lib.optionalAttrs (host == "nook") {
          DynamicUser = true;
          LoadCredential = ["tokens:${secret}"];
          Environment = ["UPTIME_KUMA_TOKENS_FILE=%d/tokens"];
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

    # ExecStartPost runs only after successful oneshot completion. Reporting
    # failure must not turn a successful update or backup into a failed job.
    # The updater's environment file carries SMTP and Git credentials, so the
    # reporter starts with a cleared environment.
    systemd.services.nix-auto-sync-update = lib.mkIf (config.services.autoSyncUpdate.enable or false) {
      serviceConfig.ExecStartPost = [
        "-${pkgs.coreutils}/bin/env -i PATH=/run/current-system/sw/bin ${lib.getExe report} auto-update"
      ];
    };
    systemd.services.postgresqlBackup = lib.mkIf (host == "atlas") {
      serviceConfig.ExecStartPost = [
        "-+${lib.getExe report} postgresql-backup"
      ];
    };
    # Nook's copy of that dump; a missed push means the copy failed or hung.
    systemd.services.postgresql-backup-pull = lib.mkIf (host == "nook") {
      serviceConfig.ExecStartPost = [
        "-+${lib.getExe report} postgresql-backup-copy"
      ];
    };
    # Cognee's encrypted archive on Nook.
    systemd.services.cognee-backup = lib.mkIf (host == "nook") {
      serviceConfig.ExecStartPost = [
        "-+${lib.getExe report} cognee-backup"
      ];
    };
  };
in {
  flake.modules.nixos.atlas-local = mkProbes "atlas";
  flake.modules.nixos.nook-local = mkProbes "nook";
}
