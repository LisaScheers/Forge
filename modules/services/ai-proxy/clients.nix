{config, ...}: let
  nook = config.network.nook;
  endpoint = "https://cliproxy.local.bylisa.dev";
  keyFile = ../../security/agenix/secrets/shared/ai-proxy-client-key.age;
  # Tailscale chooses a direct LAN path at home and keeps the same address remotely.
  addresses.${nook.tailscale} = ["cliproxy.local.bylisa.dev"];
  clientSecret = {
    file = keyFile;
    owner = "lisa";
    mode = "0400";
  };
in {
  den.aspects.base.nixos.networking.hosts = addresses;
  den.aspects.base.darwin.forge.hosts = addresses;
  flake.modules.darwin.vega-local.age.secrets.ai-proxy-client-key = clientSecret;
  flake.modules.nixos.atlas-local.age.secrets.ai-proxy-client-key = clientSecret;

  den.aspects.lisa.homeManager = {
    config,
    lib,
    pkgs,
    osConfig ? null,
    ...
  }: let
    secretPath =
      if osConfig != null && osConfig.age.secrets ? ai-proxy-client-key
      then osConfig.age.secrets.ai-proxy-client-key.path
      else "${config.xdg.configHome}/cli-proxy-api-plus/client-api-key";
  in {
    # `ai-gateway-probe`: exit 0 when the gateway lists every model its clients
    # use, 1 when one is missing, 2 when it is unreachable or refuses the key.
    # `ai-gateway-probe --infer` also asks each model for one token.
    # Antigravity sends gemini-3.8-flash (server.nix aliases it); Cognee uses
    # openrouter/glm-5.3-flash (cognee/server.nix).
    home.packages = [
      (pkgs.writeShellApplication {
        name = "ai-gateway-probe";
        text = ''exec ${pkgs.python3}/bin/python3 -I ${../../../services/ai-usage/gateway_probe.py} "$@" ${endpoint} ${lib.escapeShellArg secretPath} gemini-3.8-flash openrouter/glm-5.3-flash'';
      })
    ];
  };
}
