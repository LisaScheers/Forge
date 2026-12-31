{
  config,
  withSystem,
  ...
}: {
  flake.checks.x86_64-linux.attic = withSystem "x86_64-linux" ({pkgs, ...}:
    pkgs.testers.runNixOSTest {
      name = "attic-private-s3";
      nodes.machine = {
        lib,
        pkgs,
        ...
      }: let
        tls = pkgs.runCommand "attic-test-tls" {nativeBuildInputs = [pkgs.openssl];} ''
          mkdir "$out"
          openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=TestCA \
            -days 3650 -keyout ca.key -out "$out/ca"
          openssl req -new -newkey rsa:2048 -nodes -subj /CN=cache.bylisa.dev \
            -addext subjectAltName=DNS:cache.bylisa.dev -keyout "$out/key" -out req
          openssl x509 -req -in req -CA "$out/ca" -CAkey ca.key -copy_extensions copy \
            -days 3650 -out "$out/cert"
        '';
      in {
        imports = [config.flake.modules.nixos.attic-cache];
        nix.enable = true;
        nix.package = pkgs.lix;
        nix.settings.substituters = lib.mkForce [];
        virtualisation.memorySize = 2048;
        virtualisation.additionalPaths = [pkgs.bash pkgs.coreutils ../../../.github/scripts/attic.sh];
        services.postgresql.package = pkgs.postgresql_18;
        environment.systemPackages = [pkgs.attic-client pkgs.curl];
        networking.hosts."127.0.0.1" = ["cache.bylisa.dev"];
        security.pki.certificateFiles = ["${tls}/ca"];
        services.nginx = {
          enable = true;
          recommendedProxySettings = true;
          virtualHosts."cache.bylisa.dev" = {
            enableACME = lib.mkForce false;
            sslCertificate = "${tls}/cert";
            sslCertificateKey = "${tls}/key";
          };
        };
        services.atticd = {
          environmentFile = pkgs.runCommand "attic-test-env" {} ''
            echo ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64="$(
              ${pkgs.openssl}/bin/openssl genrsa -traditional 2048 | base64 -w0
            )" > "$out"
            echo AWS_ACCESS_KEY_ID=GKaaaaaaaaaaaaaaaaaaaaaaaa >> "$out"
            echo AWS_SECRET_ACCESS_KEY=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa >> "$out"
          '';
          settings.storage.endpoint = lib.mkForce "http://127.0.0.1:3900";
        };
        services.garage = {
          enable = true;
          package = pkgs.garage_2;
          settings = {
            rpc_bind_addr = "127.0.0.1:3901";
            rpc_public_addr = "127.0.0.1:3901";
            rpc_secret = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
            replication_factor = 1;
            s3_api = {
              s3_region = "nbg1";
              api_bind_addr = "127.0.0.1:3900";
            };
          };
        };
      };

      testScript = ''
        machine.start()
        machine.wait_for_unit("garage.service")
        machine.wait_for_open_port(3901)
        machine.succeed(
            "garage layout assign -c 100MB -z test $(garage status | tail -n1 | awk '{print $1}')",
            "garage layout apply --version 1",
            "garage key import GKaaaaaaaaaaaaaaaaaaaaaaaa aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --yes",
            "garage bucket create lisa-nix-cache",
            "garage bucket allow --read --write lisa-nix-cache --key GKaaaaaaaaaaaaaaaaaaaaaaaa"
        )
        machine.wait_for_unit("atticd.service")
        machine.wait_for_unit("nginx.service")
        url = "https://cache.bylisa.dev"
        client = "bash ${../../../.github/scripts/attic.sh}"
        machine.wait_until_succeeds(f"curl -fsS {url}/")
        machine.fail("curl -fsS http://127.0.0.1:8480/")
        machine.succeed("ss -lnt | grep -F '127.0.0.1:8480'")
        machine.succeed("sudo -u postgres psql -d atticd -Atc 'SELECT count(*) FROM pg_tables WHERE schemaname = $$public$$' | grep -E '^[1-9]'")

        with subtest("private cache and separate writer and reader"):
            admin = machine.succeed("atticd-atticadm make-token --sub admin --validity 1h --create-cache forge --pull forge --push forge").strip()
            machine.succeed(f"attic login test {url}/ {admin}", "attic cache create forge")
            machine.succeed(f"test $(curl -s -o /dev/null -w '%{{http_code}}' {url}/forge/nix-cache-info) = 401")
            machine.fail(f"curl -fsS -H 'Authorization: Bearer invalid' {url}/forge/nix-cache-info")
            path = machine.succeed("""nix-build --no-out-link -E 'derivation {
              name = "sample";
              system = builtins.currentSystem;
              builder = builtins.storePath ${pkgs.bash} + "/bin/bash";
              args = [ "-c" (builtins.storePath ${pkgs.coreutils} + "/bin/head -c 6000000 /dev/urandom > $out") ];
            }'""").strip()
            machine.succeed(f"cp {path} /tmp/sample")
            reader = machine.succeed("atticd-atticadm make-token --sub reader --validity 1h --pull forge").strip()
            writer = machine.succeed("atticd-atticadm make-token --sub writer --validity 1h --pull forge --push forge").strip()
            machine.fail(f"ATTIC_TOKEN={reader} {client} push {path}")
            machine.succeed(f"ATTIC_TOKEN={writer} {client} push {path}")

        with subtest("signed Lix substitution from S3 after restart"):
            machine.succeed("systemctl restart atticd")
            machine.wait_until_succeeds(f"curl -fsS {url}/")
            key = machine.succeed("attic cache info test:forge 2>&1 | awk '/Public Key:/ {print $NF}'").strip()
            assert key.startswith("forge:")
            machine.succeed(f"nix-store --delete {path}")
            machine.fail(f"ATTIC_TOKEN={reader} ATTIC_PUBLIC_KEY=forge:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA= {client} pull {path}")
            machine.succeed(f"ATTIC_TOKEN={reader} ATTIC_PUBLIC_KEY={key} {client} pull {path}", f"cmp /tmp/sample {path}")
      '';
    });
}
