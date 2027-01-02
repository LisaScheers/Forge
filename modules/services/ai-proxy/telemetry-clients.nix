{
  config,
  lib,
  ...
}: let
  nook = config.network.nook;
  domain = config.flake.lib.aiTelemetryDomain;
  endpoint = "https://${domain}";
in {
  den.aspects.base.nixos.networking.hosts.${nook.tailscale} = [domain];
  den.aspects.base.darwin.forge.hosts.${nook.tailscale} = [domain];

  den.aspects.lisa.homeManager = {
    programs.claude-code.settings.env = {
      CLAUDE_CODE_ENABLE_TELEMETRY = "1";
      OTEL_METRICS_EXPORTER = "otlp";
      OTEL_LOGS_EXPORTER = "otlp";
      OTEL_EXPORTER_OTLP_PROTOCOL = "http/protobuf";
      OTEL_EXPORTER_OTLP_ENDPOINT = endpoint;
      # Flush every 10 s rather than 60 s, so short sessions keep their last metrics.
      OTEL_METRIC_EXPORT_INTERVAL = "10000";
      # Spans linking each prompt to its API requests and tool runs; they carry
      # timings and token counts, with prompt and tool text redacted.
      CLAUDE_CODE_ENHANCED_TELEMETRY_BETA = "1";
      OTEL_TRACES_EXPORTER = "otlp";
      # Prompt text, tool details and tool output stay out unless these are 1.
      OTEL_LOG_USER_PROMPTS = "0";
      OTEL_LOG_TOOL_DETAILS = "0";
      OTEL_LOG_TOOL_CONTENT = "0";
    };
    programs.codex.settings.otel = {
      # Each host overrides this with its own name, so events can be told apart.
      environment = lib.mkDefault "forge";
      exporter.otlp-http = {
        endpoint = "${endpoint}/v1/logs";
        protocol = "binary";
      };
      trace_exporter = "none";
      # Unset, Codex sends metrics to its vendor's Statsig instead.
      metrics_exporter = "none";
      log_user_prompt = false;
      log_agent_responses = false;
      # Unset, Codex copies the first 2,048 bytes of every tool result into its events.
      tool_result.max_bytes = 0;
    };
  };
}
