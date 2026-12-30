{config, ...}: let
  errorPage = config.nginxErrorPage;
in {
  flake.modules.nixos.nook-local = {
    lib,
    pkgs,
    ...
  }: let
    primaryDomain = "ha.bylisa.dev";
    localDomain = "ha.local.bylisa.dev";
    proxyErrorPage = errorPage {inherit pkgs;};
  in {
    services.home-assistant = {
      enable = true;
      package = pkgs.home-assistant.override {
        packageOverrides = pyFinal: pyPrev: {
          # python-homewizard-energy 10.4.1 pins multidict<7 (nixpkgs has 7.2.1)
          # and its test dep aresponses pulls pytest-asyncio_0 (incompatible with pytest 9.2).
          # Self-retires once nixpkgs updates python-homewizard-energy past 10.4.1.
          python-homewizard-energy =
            if pyPrev.python-homewizard-energy.version == "10.4.1"
            then
              (pyPrev.python-homewizard-energy.override {
                pytestCheckHook = pyFinal.pytest9_1CheckHook;
              }).overridePythonAttrs (old: {
                pythonRelaxDeps = (old.pythonRelaxDeps or []) ++ ["multidict"];
              })
            else pyPrev.python-homewizard-energy;
        };
      };
      configDir = "/var/lib/hass";
      extraComponents = [
        # Components required to complete the onboarding
        "analytics"
        "google_translate"
        "met"
        "radio_browser"
        "shopping_list"
        # Config-entry integrations need their dependencies in the Nix closure;
        # Home Assistant runs with --skip-pip and cannot install them itself.
        "google_generative_ai_conversation"
        "ibeacon"
        "minecraft_server"
        "unifi"
        # Nest thermostat through Google's Smart Device Management API.
        "nest"
        # Powers the bedroom Google TV on and off; Cast cannot.
        "androidtv_remote"
        # Devices/services discovered on Lisa's home networks (2026-10-17).
        "apple_tv"
        "cast"
        "homekit_controller"
        "homewizard"
        "thread"
        # Recommended for fast zlib compression
        # https://www.home-assistant.io/integrations/isal
        "isal"
      ];

      config = {
        default_config = {};
        # The bedroom Nest Hub already advertises a Thread border router.
        thread = {};
        homeassistant = {
          name = "Home Assistant";
          #51.203108, 4.769569
          latitude = "51.203108";
          longitude = "4.769569";
          unit_system = "metric";
          time_zone = "Europe/Brussels";
          temperature_unit = "C";
          external_url = "https://${primaryDomain}";
          internal_url = "https://${localDomain}";
        };
        http = {
          server_port = 8123;
          use_x_forwarded_for = true;
          trusted_proxies = [
            "127.0.0.1"
            "::1"
          ];
        };
      };
    };

    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
    };
    hardware.enableRedistributableFirmware = true;

    services.udev.extraRules = ''
      SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="8087", ATTR{idProduct}=="0029", SYMLINK+="home-assistant/intel-bluetooth"
      SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="2357", ATTR{idProduct}=="0604", ATTR{serial}=="E848B8C82000", SYMLINK+="home-assistant/tp-link-ub500"
    '';

    networking.firewall.allowedTCPPorts = [
      80
      443
    ];

    # Both names follow Nook's public address (dns.nix runs the updater); the
    # ACME account and DNS challenge come from nginx/acme.nix.
    services.cloudflare-dyndns.domains = [primaryDomain localDomain];
    security.acme.certs.${primaryDomain} = {
      extraDomainNames = [localDomain];
      extraLegoFlags = [
        "--dns.propagation.wait"
        "30s"
      ];
      group = "nginx";
      reloadServices = ["nginx.service"];
    };

    services.nginx = {
      enable = true;
      recommendedProxySettings = true;
      recommendedTlsSettings = true;
      virtualHosts.${primaryDomain} = lib.mkMerge [
        proxyErrorPage
        {
          serverAliases = [localDomain];
          forceSSL = true;
          useACMEHost = primaryDomain;
          locations."/" = {
            proxyPass = "http://127.0.0.1:8123";
            proxyWebsockets = true;
          };
        }
      ];
    };
  };
}
