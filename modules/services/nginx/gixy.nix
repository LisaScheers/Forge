let
  gixySkips = {lib, ...}: {
    # gixy 0.13.1 added checks that flag intentional patterns on Atlas and Nook:
    # - proxy_set_header_redefinition: locations with recommendedProxySettings = false
    #   deliberately replace the http-level proxy headers (Authentik forward-auth
    #   outposts and local Unix-socket backends).
    # - stale_dns_cache: forward-auth outposts proxy to https://auth.bylisa.dev,
    #   which resolves statically via /etc/hosts rather than rotating DNS.
    # mkOptionDefault merges with NixOS's default skips instead of replacing them.
    services.nginx.checkConfig.skips = lib.mkOptionDefault [
      "proxy_set_header_redefinition"
      "stale_dns_cache"
    ];
  };
in {
  den.aspects.atlas.nixos = gixySkips;
  den.aspects.nook.nixos = gixySkips;
}
