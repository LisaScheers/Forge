{
  config,
  inputs,
  lib,
  ...
}: let
  inherit (config.flake.lib) nginxPrivateNetworks;
  domain = "cliproxy.local.bylisa.dev";
  tree = ../../../services/ai-usage;
  source = config.flake.lib.runtimeSource tree;
  secrets = ../../security/agenix/secrets;
  port = 8317;
  gatewayUrl = "http://127.0.0.1:${toString port}";
in {
  # The gateway's loopback address, for Nook services that call it directly.
  flake.lib.aiGatewayUrl = gatewayUrl;
  overlays.ai-proxy = final: _prev: {
    cli-proxy-api-plus-capture = final.callPackage ../../../packages/cli-proxy-api-plus-capture/package.nix {source = inputs.cliproxyapi-plus;};
  };
  perSystem = {pkgs, ...}: {
    packages = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {inherit (pkgs) cli-proxy-api-plus-capture;};
    checks =
      {
        ai-usage = pkgs.runCommand "ai-usage-tests" {} ''
          ${pkgs.python3}/bin/python3 -B -m unittest discover -s ${tree} -v
          touch "$out"
        '';
      }
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        ai-usage-clickhouse =
          pkgs.runCommand "ai-usage-clickhouse-tests" {
            CLICKHOUSE_BINARY = "${pkgs.clickhouse}/bin/clickhouse";
            CLIPROXY_BINARY = "${pkgs.cli-proxy-api-plus-capture}/bin/cli-proxy-api-plus";
            OTELCOL_BINARY = lib.getExe pkgs.opentelemetry-collector-contrib;
            OTELCOL_CONFIG = builtins.toFile "otel-collector.json" (builtins.toJSON config.flake.lib.aiTelemetryCollectorSettings);
            AI_USAGE_CLICKHOUSE_PASSWORD = "test";
          } ''
            ${pkgs.python3.withPackages (ps: [ps.aiohttp])}/bin/python3 -B -m unittest discover -s ${tree} -v
            touch "$out"
          '';
      };
  };
  flake.modules.nixos.nook-local = {
    config,
    pkgs,
    ...
  }: let
    root = "/srv/disks/projects/ai-proxy";
    databaseRoot = "/srv/disks/projects/ai-usage";
    databaseEnv = "/srv/disks/projects/ai-usage-secrets/clickhouse.env";
    archiveEnv = "/srv/disks/projects/ai-usage-secrets/archive.env";
    otelEnv = "/srv/disks/projects/ai-usage-secrets/otel.env";
    template = pkgs.writeText "cli-proxy-api-plus.json" (builtins.toJSON {
      host = "127.0.0.1";
      inherit port;
      auth-dir = "${root}/auth";
      remote-management = {
        allow-remote = false;
        secret-key = "";
        disable-control-panel = true;
      };
      request-log = true;
      commercial-mode = false;
      usage-statistics-enabled = true;
      logging-to-file = false;
      logs-max-total-size-mb = 0;
      error-logs-max-files = 0;
      ws-auth = true;
      routing.session-affinity = true;
      # Antigravity CLI's Gemini mode strips the thinking suffix from its model ID.
      oauth-model-alias.antigravity = [
        {
          name = "gemini-3.8-flash-high";
          alias = "gemini-3.8-flash";
          fork = true;
        }
      ];
      openai-compatibility = [
        {
          name = "openrouter";
          prefix = "openrouter";
          base-url = "https://openrouter.ai/api/v1";
          models = [
            {
              name = "z-ai/glm-5.3-flash";
              alias = "glm-5.3-flash";
            }
          ];
        }
      ];
    });
    hardening = {
      UMask = "0077";
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      ReadWritePaths = [root];
      RestrictSUIDSGID = true;
    };
  in {
    age.secrets = {
      ai-proxy-client-key = {
        file = secrets + /shared/ai-proxy-client-key.age;
        owner = "lisa";
        group = "ai-proxy-clients";
        mode = "0440";
      };
      ai-proxy-openrouter-key.file = secrets + /nook/ai-proxy-openrouter-key.age;
      ai-proxy-codex-auth.file = secrets + /nook/ai-proxy-codex-auth.age;
      ai-proxy-antigravity-auth.file = secrets + /nook/ai-proxy-antigravity-auth.age;
    };
    users.users.ai-proxy = {
      isSystemUser = true;
      group = "ai-proxy";
    };
    users.groups.ai-proxy = {};
    users.groups.ai-proxy-clients.members = ["lisa" "codex"];
    systemd.tmpfiles.rules = [
      "d ${root} 0700 ai-proxy ai-proxy - -"
      "d ${root}/logs 0700 ai-proxy ai-proxy - -"
      "d ${databaseRoot} 0700 clickhouse clickhouse - -"
      "d /srv/disks/projects/ai-usage-secrets 0700 root root - -"
    ];
    systemd.services.ai-usage-secrets = {
      before = ["clickhouse.service"];
      after = ["systemd-tmpfiles-setup.service"];
      unitConfig.RequiresMountsFor = ["/srv/disks/projects"];
      serviceConfig.Type = "oneshot";
      script = ''
        umask 077
        if [ ! -s ${databaseEnv} ]; then
          ${pkgs.python3}/bin/python3 -c 'import secrets; print("AI_USAGE_CLICKHOUSE_PASSWORD=" + secrets.token_hex(32))' > ${databaseEnv}
        fi
        # The archive's read-only account and the telemetry collector each
        # have their own password and file.
        if [ ! -s ${archiveEnv} ]; then
          ${pkgs.python3}/bin/python3 -c 'import secrets; print("AI_ARCHIVE_CLICKHOUSE_PASSWORD=" + secrets.token_hex(32))' > ${archiveEnv}
        fi
        if [ ! -s ${otelEnv} ]; then
          ${pkgs.python3}/bin/python3 -c 'import secrets; print("AI_OTEL_CLICKHOUSE_PASSWORD=" + secrets.token_hex(32))' > ${otelEnv}
        fi
      '';
    };
    services.clickhouse = {
      enable = true;
      serverConfig = {
        listen_host = "127.0.0.1";
        # Home Assistant owns the default ClickHouse HTTP port, 8123.
        http_port = 8124;
        path = "${databaseRoot}/";
        tmp_path = "${databaseRoot}/tmp/";
        user_files_path = "${databaseRoot}/user_files/";
        format_schema_path = "${databaseRoot}/format_schemas/";
        max_server_memory_usage = 2147483648;
      };
      extraUsersConfig = builtins.readFile (tree + /clickhouse-users.xml);
    };
    systemd.services.clickhouse = {
      requires = ["ai-usage-secrets.service"];
      after = ["ai-usage-secrets.service" "systemd-tmpfiles-setup.service"];
      restartTriggers = [config.environment.etc."clickhouse-server/config.d/100-nixos-module-config.yaml".source];
      unitConfig.RequiresMountsFor = ["/srv/disks/projects"];
      serviceConfig.EnvironmentFile = [databaseEnv archiveEnv otelEnv];
    };
    systemd.services.ai-usage-schema = {
      requires = ["clickhouse.service"];
      after = ["clickhouse.service"];
      serviceConfig =
        hardening
        // {
          Type = "oneshot";
          User = "ai-proxy";
          RemainAfterExit = true;
          EnvironmentFile = databaseEnv;
          ExecStart = "${pkgs.python3}/bin/python3 ${source}/ingest.py init";
        };
    };
    systemd.services.cli-proxy-api-plus = {
      description = "Shared AI gateway with complete request capture";
      wantedBy = ["multi-user.target"];
      requires = ["ai-usage-schema.service"];
      after = ["ai-usage-schema.service" "network-online.target" "systemd-tmpfiles-setup.service"];
      wants = ["network-online.target"];
      unitConfig.RequiresMountsFor = ["/srv/disks/projects"];
      restartTriggers = [template config.age.secrets.ai-proxy-client-key.file config.age.secrets.ai-proxy-openrouter-key.file config.age.secrets.ai-proxy-codex-auth.file config.age.secrets.ai-proxy-antigravity-auth.file];
      serviceConfig =
        hardening
        // {
          User = "ai-proxy";
          WorkingDirectory = root;
          LoadCredential = [
            "client-key:${config.age.secrets.ai-proxy-client-key.path}"
            "openrouter-key:${config.age.secrets.ai-proxy-openrouter-key.path}"
            "codex-auth:${config.age.secrets.ai-proxy-codex-auth.path}"
            "antigravity-auth:${config.age.secrets.ai-proxy-antigravity-auth.path}"
          ];
          ExecStartPre = "${pkgs.python3}/bin/python3 ${source}/render_proxy.py ${template} ${root}/config.yaml";
          ExecStart = "${pkgs.cli-proxy-api-plus-capture}/bin/cli-proxy-api-plus -config ${root}/config.yaml";
          Restart = "on-failure";
          RestartSec = 5;
        };
    };
    systemd.services.ai-usage-ingest = {
      description = "Archive all CLIProxy captures in ClickHouse";
      requires = ["ai-usage-schema.service"];
      after = ["ai-usage-schema.service"];
      unitConfig.RequiresMountsFor = ["/srv/disks/projects"];
      serviceConfig =
        hardening
        // {
          Type = "oneshot";
          User = "ai-proxy";
          EnvironmentFile = databaseEnv;
          ExecStart = "${pkgs.python3}/bin/python3 ${source}/ingest.py collect";
        };
    };
    systemd.timers.ai-usage-ingest = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "30s";
        OnUnitInactiveSec = "10s";
      };
    };
    security.acme.certs.${domain} = {
      extraLegoFlags = ["--dns.propagation.wait" "30s"];
      group = "nginx";
      reloadServices = ["nginx.service"];
    };
    services.nginx.virtualHosts.${domain} = {
      forceSSL = true;
      useACMEHost = domain;
      extraConfig =
        nginxPrivateNetworks
        + ''
          access_log off;
          client_max_body_size 0;
        '';
      locations."/" = {
        proxyPass = gatewayUrl;
        proxyWebsockets = true;
        extraConfig = ''
          proxy_buffering off;
          proxy_request_buffering off;
          proxy_read_timeout 24h;
          proxy_send_timeout 24h;
        '';
      };
      locations."^~ /v0/management/".extraConfig = "return 404;";
    };
  };
}
