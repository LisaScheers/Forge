{config, ...}: let
  cacheModule = config.flake.modules.nixos.attic-cache;
  domain = "cache.bylisa.dev";
  listen = "127.0.0.1:8480";
  secret = ../../security/agenix/secrets/atlas/atticd-env.age;
in {
  perSystem = {pkgs, ...}: {
    packages.attic-client = pkgs.attic-client;
  };

  flake.modules.nixos.atlas-local = {config, ...}: {
    imports = [cacheModule];
    age.secrets.atticd-env = {
      file = secret;
      mode = "0400";
    };
    systemd.services.atticd.restartTriggers = [secret];
    services.atticd.environmentFile = config.age.secrets.atticd-env.path;
  };

  flake.modules.nixos.attic-cache = {
    services.postgresql = {
      enable = true;
      ensureDatabases = ["atticd"];
      ensureUsers = [
        {
          name = "atticd";
          ensureDBOwnership = true;
        }
      ];
    };

    services.atticd = {
      enable = true;
      settings = {
        inherit listen;
        allowed-hosts = [domain];
        api-endpoint = "https://${domain}/";
        database.url = "postgresql://atticd@localhost/atticd?host=/run/postgresql";
        storage = {
          type = "s3";
          bucket = "lisa-nix-cache";
          region = "nbg1";
          endpoint = "https://nbg1.your-objectstorage.com";
        };
        # Avoid tens of thousands of small S3 requests for large Rust outputs.
        chunking = {
          nar-size-threshold = 4 * 1024 * 1024;
          min-size = 1024 * 1024;
          avg-size = 4 * 1024 * 1024;
          max-size = 8 * 1024 * 1024;
        };
        require-proof-of-possession = true;
        garbage-collection.default-retention-period = "30 days";
      };
    };

    services.nginx.virtualHosts.${domain} = {
      enableACME = true;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://${listen}";
        # Stream large NARs directly. Attic validates Bearer and Nix netrc tokens.
        extraConfig = ''
          client_max_body_size 8g;
          proxy_http_version 1.1;
          proxy_request_buffering off;
          proxy_buffering off;
          proxy_read_timeout 600s;
          proxy_send_timeout 600s;
        '';
      };
    };
  };
}
