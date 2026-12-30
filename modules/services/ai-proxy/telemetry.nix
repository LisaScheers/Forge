# Usage telemetry from the clients that sign in to their providers directly.
# Claude Code and Codex send OpenTelemetry events, without prompt or response
# text, to a collector on Nook that writes them to ClickHouse beside the
# gateway's captures.
{
  config,
  lib,
  ...
}: let
  inherit (config.flake.lib) nginxPrivateNetworks;
  domain = "otel.local.bylisa.dev";
  # The collector's OTLP/HTTP listener; only nginx reaches it.
  listen = "127.0.0.1:4318";
  # The integration test runs this same configuration, with --set for its ports.
  collectorSettings = {
    receivers.otlp.protocols.http.endpoint = listen;
    processors.batch = {};
    exporters.clickhouse = {
      endpoint = "tcp://127.0.0.1:9000";
      database = "otel";
      username = "ai_otel";
      password = "\${env:AI_OTEL_CLICKHOUSE_PASSWORD}";
      create_schema = true;
    };
    service.pipelines = lib.genAttrs ["logs" "metrics" "traces"] (_: {
      receivers = ["otlp"];
      processors = ["batch"];
      exporters = ["clickhouse"];
    });
  };
in {
  # Collector 0.155.0 vendors cockroachdb/swiss, which does not compile with
  # Nixpkgs' default Go 1.27 (undefined hashFn and fastrand64). Drop this once
  # Nixpkgs builds otelcol-contrib with its default Go.
  overlays.opentelemetry-collector = final: prev: {
    opentelemetry-collector-releases = prev.opentelemetry-collector-releases.override {
      go = final.go_1_26;
      buildGoModule = final.buildGo126Module;
    };
  };

  flake.lib.aiTelemetryDomain = domain;
  flake.lib.aiTelemetryCollectorSettings = collectorSettings;

  flake.modules.homeManager.lisa-vega-local.programs.codex.settings.otel.environment = "vega";
  flake.modules.homeManager.lisa-asterion-local.programs.codex.settings.otel.environment = "asterion";
  flake.modules.homeManager.lisa-nook-local.programs.codex.settings.otel.environment = "nook";

  flake.modules.nixos.nook-local = {pkgs, ...}: {
    services.opentelemetry-collector = {
      enable = true;
      package = pkgs.opentelemetry-collector-contrib;
      settings = collectorSettings;
    };
    systemd.services.opentelemetry-collector = {
      requires = ["clickhouse.service"];
      after = ["clickhouse.service"];
      serviceConfig.EnvironmentFile = "/srv/disks/projects/ai-usage-secrets/otel.env";
    };

    security.acme.certs.${domain} = {
      extraLegoFlags = ["--dns.propagation.wait" "30s"];
      group = "nginx";
      reloadServices = ["nginx.service"];
    };
    # Write-only telemetry from LAN and Tailscale clients. Requests are small,
    # so size and rate limits bound what a misbehaving client can store.
    services.nginx.appendHttpConfig = ''
      limit_req_zone $binary_remote_addr zone=otel:1m rate=20r/s;
    '';
    services.nginx.virtualHosts.${domain} = {
      forceSSL = true;
      useACMEHost = domain;
      extraConfig =
        nginxPrivateNetworks
        + ''
          access_log off;
          client_max_body_size 4m;
          limit_req zone=otel burst=100 nodelay;
        '';
      locations."~ ^/v1/(logs|metrics|traces)$".proxyPass = "http://${listen}";
      locations."/".return = "404";
    };
  };
}
