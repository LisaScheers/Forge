{config, ...}: let
  # https://emudhra.we-have-a-problem.com/ — compromised intermediates can
  # chain through either of these roots, including Sectigo cross-signs.
  pki.security.pki.caCertificateBlacklist = [
    "Comodo AAA Services root"
    "emSign ECC Root CA - G3"
  ];
  filterApple = pkgs:
    pkgs.callPackage ../../packages/certificate-trust/package.nix {};
  compatibleBuilder = pkgs:
    pkgs.buildcatrust.overridePythonAttrs (old: {
      postPatch =
        (old.postPatch or "")
        + ''
          substituteInPlace buildcatrust/cli.py --replace-fail \
            'unseen_blocklist = blocklist - saw_blocklist' \
            'unseen_blocklist = blocklist - saw_blocklist - {"emSign ECC Root CA - G3", "emSign Root CA - C1", "emSign ECC Root CA - C3"}'
        '';
    });
in {
  # The pinned Darwin PKI module still lists these NSS 3.131.1 removals.
  # Patch only blacklisted bundles so the default cacert and its dependents
  # keep their existing derivations. Other unknown names still fail.
  overlays.certificate-trust = _final: prev:
    {
      cacert = prev.lib.makeOverridable (args:
        prev.cacert.override (args
          // prev.lib.optionalAttrs ((args.blacklist or []) != [] && !(args ? buildcatrust)) {
            buildcatrust = compatibleBuilder prev;
          })) {};
    }
    // prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
      # Nixpkgs sets CLAUDE_CODE_CERT_STORE=system on Darwin and relies on
      # NIX_SSL_CERT_FILE to populate NODE_EXTRA_CA_CERTS. GUI apps such as
      # T3 Code can start before launchd env vars are applied (or with a
      # scrubbed environment), leaving Claude with no trusted roots.
      claude-code = prev.symlinkJoin {
        inherit (prev.claude-code) pname version meta passthru;
        paths = [prev.claude-code];
        nativeBuildInputs = [prev.makeWrapper];
        postBuild = ''
          wrapProgram "$out/bin/claude" \
            --run ${prev.lib.escapeShellArg ''
            if [ -z "''${NODE_EXTRA_CA_CERTS:-}" ] && [ -z "''${NIX_SSL_CERT_FILE:-}" ] && [ -r /etc/ssl/certs/ca-certificates.crt ]; then
              export NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
              export NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt
            fi
          ''}
        '';
      };
    };
  den.aspects.base.nixos = pki;
  den.aspects.base.darwin = {
    lib,
    pkgs,
    ...
  }: {
    imports = [pki];
    security.pki.installCACerts = true;
    # Apple's command-line clients use this static file independently of
    # the OS intermediate blocklist and nix-darwin's Mozilla CA bundle.
    system.activationScripts.postActivation.text = ''
      ${filterApple pkgs}/bin/filter-apple-ca-roots /etc/ssl/cert.pem
    '';
    # Built-in pip has its own CA bundle. Honor explicit user overrides.
    environment.variables.PIP_CERT = lib.mkDefault "/etc/ssl/certs/ca-certificates.crt";
    launchd.user.envVariables.PIP_CERT = lib.mkDefault "/etc/ssl/certs/ca-certificates.crt";
    # Shells get this from nix-darwin, but GUI apps such as T3 Code only see the
    # launchd environment. Without it, Nix-built Claude Code can't verify TLS.
    launchd.user.envVariables.NIX_SSL_CERT_FILE = lib.mkDefault "/etc/ssl/certs/ca-certificates.crt";
  };
  perSystem = {
    lib,
    pkgs,
    ...
  }: let
    filter = filterApple pkgs;
    darwinChecks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin (let
      vega = config.flake.darwinConfigurations.vega.config;
      envAgent = vega.launchd.user.agents.env-variables.serviceConfig;
      envCommand = lib.elemAt envAgent.ProgramArguments 2;
    in {
      claudeWrapper = "${pkgs.claude-code}/bin/claude";
      envAgentOk = assert lib.assertMsg (envAgent.RunAtLoad
        == true
        && lib.hasInfix "NIX_SSL_CERT_FILE" envCommand
        && lib.hasInfix "PIP_CERT" envCommand)
      "Vega's launchd env-variables login agent must re-apply NIX_SSL_CERT_FILE and PIP_CERT at load"; "1";
    });
  in {
    packages.filter-apple-ca-roots = filter;
    checks.certificate-trust = pkgs.runCommand "certificate-trust-check" ({
        nativeBuildInputs = [pkgs.python3 (compatibleBuilder pkgs) filter];
        NSS_CERTDATA = pkgs.cacert.src;
      }
      // darwinChecks) ''
      python3 -B ${./test_certificate_trust.py}
      ${lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
        grep -Fq '/etc/ssl/certs/ca-certificates.crt' "$claudeWrapper"
        grep -Fq 'NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt' "$claudeWrapper"
      ''}
      touch "$out"
    '';
  };
}
