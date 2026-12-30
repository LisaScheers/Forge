let
  clientSecret = {
    file = ../../security/agenix/secrets/shared/ai-proxy-client-key.age;
    owner = "lisa";
    mode = "0400";
  };
in {
  flake.modules.darwin.vega-local.age.secrets.ai-proxy-client-key = clientSecret;
  flake.modules.nixos.atlas-local.age.secrets.ai-proxy-client-key = clientSecret;
}
