{
  buildGoModule,
  lib,
  source,
}: let
  pin = import ../tack-pin.nix "cliproxyapi-plus";
in
  buildGoModule rec {
    pname = "cli-proxy-api-plus-capture";
    inherit (pin) version;
    src = source;
    vendorHash = "sha256-Z0FKOc6tCBhfOxbGyAMaR2N6U+pY6KlmeRKrIS2J6QQ=";
    subPackages = ["cmd/server"];
    tags = ["no_plugin"];
    ldflags = ["-X main.Version=${version}" "-X main.Commit=${pin.rev}"];
    env.CGO_ENABLED = "0";
    checkPhase = ''
      runHook preCheck
      go test -tags no_plugin ./internal/logging
      go test -tags no_plugin ./sdk/cliproxy/auth -run 'Test.*Responses|Test.*OpenAIResponse|TestForge'
      go test -tags no_plugin ./sdk/api/handlers/openai -run 'Test.*Interrupt' -timeout 120s
      runHook postCheck
    '';
    postInstall = ''
      mv "$out/bin/server" "$out/bin/cli-proxy-api-plus"
    '';
    meta = {
      description = "CLIProxyAPIPlus with lossless streaming log backpressure";
      mainProgram = "cli-proxy-api-plus";
      license = lib.licenses.mit;
      platforms = lib.platforms.linux;
    };
  }
