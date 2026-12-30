{
  config,
  lib,
  ...
}: let
  inherit (config.network) atlas nook;
  domain = config.flake.lib.aiTelemetryDomain;
  hosts = lib.concatMap lib.attrValues (lib.attrValues config.den.hosts);
  reporters = builtins.filter (host: host.active && host.hasAspect.forAnyClass config.den.aspects.deployment-reporter) hosts;
  peers = lib.listToAttrs (map (host: lib.nameValuePair config.network.${host.name}.tailscale host.name) reporters);
  inventory = lib.listToAttrs (map (host:
      lib.nameValuePair host.name {
        inherit (host) active system;
      })
    hosts);
  endpoint = "https://${domain}/forge";
  # Use the private route even on the LAN. Keep TLS hostname verification.
  curl = "curl -q -fsS --noproxy '*' --max-time 8 --resolve ${domain}:443:${nook.tailscale}";
  reporter = pkgs: extras:
    pkgs.writeShellApplication {
      name = "forge-report";
      runtimeInputs = [pkgs.curl pkgs.python3] ++ extras;
      text = ''
        python3 ${../../../services/home-dashboard/report.py} |
          ${curl} -H 'Content-Type: application/json' --data-binary @- ${endpoint}/report
      '';
    };
in {
  den.aspects.deployment-reporter = {
    nixos = {
      config,
      pkgs,
      ...
    }: let
      comin = config.services.comin.enable or false;
      timer = config.services.autoSyncUpdate.enable or false;
      report = reporter pkgs ([pkgs.systemd]
        ++ lib.optionals comin [
          config.services.comin.package
          (pkgs.callPackage ../../../packages/forge-comin/health.nix {})
        ]);
    in {
      systemd.services.forge-report = {
        description = "Report the running Forge generation to Nook";
        environment = lib.optionalAttrs comin {FORGE_COMIN = "1";} // lib.optionalAttrs timer {FORGE_TIMER = "1";};
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe report;
          TimeoutStartSec = 35;
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
        };
      };
      systemd.timers.forge-report = {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitInactiveSec = "2min";
          AccuracySec = "10s";
        };
      };
    };
    darwin = {pkgs, ...}: {
      launchd.daemons.forge-report.serviceConfig = {
        ProgramArguments = [(lib.getExe (reporter pkgs []))];
        RunAtLoad = true;
        StartInterval = 120;
      };
    };
  };

  flake.modules.nixos.nook-local = {pkgs, ...}: let
    socket = {
      proxyPass = "http://unix:/run/forge-reports/api.sock:";
      recommendedProxySettings = false;
      extraConfig = ''
        client_max_body_size 1k;
        proxy_set_header X-Forge-Peer $remote_addr;
        proxy_set_header Authorization "";
        proxy_set_header Cookie "";
      '';
    };
  in {
    assertions = [
      {
        assertion = builtins.length reporters == builtins.length (builtins.attrNames peers);
        message = "Deployment reporters require distinct Tailscale addresses.";
      }
    ];
    services.nginx.virtualHosts.${domain}.locations = {
      "= /forge/report" =
        socket
        // {
          extraConfig = socket.extraConfig + lib.concatMapStrings (ip: "allow ${ip};\n") (builtins.attrNames peers) + "deny all;";
        };
      "= /forge/status" =
        socket
        // {
          extraConfig = socket.extraConfig + "allow ${atlas.tailscale}; deny all;";
        };
    };
    systemd.services.forge-reports = {
      description = "Retain recent Forge generation observations";
      wantedBy = ["multi-user.target"];
      environment = {
        FORGE_PEERS = builtins.toJSON peers;
        FORGE_READER = atlas.tailscale;
      };
      serviceConfig = {
        ExecStart = "${pkgs.python3}/bin/python3 ${../../../services/home-dashboard/fleet.py}";
        DynamicUser = true;
        Group = "nginx";
        RuntimeDirectory = "forge-reports";
        StateDirectory = "forge-reports";
        RuntimeDirectoryMode = "0750";
        StateDirectoryMode = "0700";
        UMask = "0077";
        Restart = "on-failure";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        RestrictAddressFamilies = ["AF_UNIX"];
      };
    };
  };

  flake.modules.nixos.atlas-local = {pkgs, ...}: {
    systemd.services.home-dashboard.environment.FORGE_HOSTS = builtins.toJSON inventory;
    # A missing report or release ref must never block the service-status export.
    systemd.services.home-dashboard-status = {
      path = [pkgs.curl pkgs.gitMinimal pkgs.coreutils pkgs.jq];
      postStart = ''
        cd /var/lib/home-dashboard-status
        if ${curl} ${endpoint}/status -o reports.tmp && jq -e 'type == "object"' reports.tmp >/dev/null; then
          mv reports.tmp reports.json
        fi
        if [ ! -e release.attempt ] || (( $(date +%s) - $(stat -c %Y release.attempt) >= 300 )); then
          touch release.attempt
          if GIT_TERMINAL_PROMPT=0 timeout 8 git ls-remote --exit-code --refs https://github.com/LisaScheers/Forge.git refs/heads/forge-release > release.tmp; then
            mv release.tmp release
          elif [ "$?" = 2 ]; then
            rm -f release
          fi
        fi
      '';
    };
  };
}
